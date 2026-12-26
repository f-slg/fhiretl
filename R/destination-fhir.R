# Experimental test-only transaction delivery. No authentication or live target.
# Send the exact caller-reviewed JSON; never roundtrip clinical decimals.
.dest_text <- function(x) is.character(x) && length(x) == 1L && !is.na(x)
.dest_object <- function(x) is.list(x) && !is.null(names(x)) && !anyDuplicated(names(x))
.dest_unique <- function(x) {
  if (!is.list(x)) return(TRUE)
  (is.null(names(x)) || !anyDuplicated(names(x))) &&
    all(vapply(x, .dest_unique, logical(1)))
}
.dest_parse <- function(raw) {
  if (!.dest_text(raw) || nchar(raw, type = "bytes") > 5e6 ||
      !startsWith(trimws(raw), "{"))
    .abort_etl("destination", "JSON must be literal object text of at most 5 MB.")
  x <- .safe(jsonlite::parse_json(raw, simplifyVector = FALSE), "destination", "Invalid JSON.")
  if (!.dest_object(x) || !.dest_unique(x))
    .abort_etl("destination", "JSON object keys must be unique.")
  x
}
.dest_target <- function(base) {
  if (!.dest_text(base) ||
      !grepl("^(https://[A-Za-z0-9.-]+(:[0-9]{1,5})?|http://127\\.0\\.0\\.1:[0-9]{1,5})/[A-Za-z0-9/_-]*[A-Za-z0-9_-]$", base))
    .abort_etl("destination", "Use an HTTPS root without credentials, query, or fragment; HTTP only for explicit loopback tests.")
  base
}
.dest_entries <- function(bundle, base, max_entries) {
  if (!identical(bundle$resourceType, "Bundle") || !identical(bundle$type, "transaction") ||
      !is.list(bundle$entry) || !is.null(names(bundle$entry)) ||
      !length(bundle$entry) || length(bundle$entry) > max_entries)
    .abort_etl("destination", "Require a bounded nonempty R4 transaction Bundle.")
  rows <- lapply(bundle$entry, function(e) {
    r <- e$resource
    q <- e$request
    if (!.dest_object(e) || !.dest_object(r) || !.dest_object(q) ||
        !.dest_text(r$resourceType) || !grepl("^[A-Z][A-Za-z0-9]{1,63}$", r$resourceType) ||
        !r$resourceType %in% readLines(system.file("extdata/r4-resource-types-143.txt", package = "fhiretl"), warn = FALSE) ||
        !.dest_text(r$id) || !grepl("^[A-Za-z0-9.-]{1,64}$", r$id) ||
        !setequal(names(e), c("fullUrl", "resource", "request")) ||
        !identical(q$method, "PUT") || !.dest_text(q$url) ||
        !.dest_text(q$ifMatch) || !grepl('^W/"[A-Za-z0-9.-]{1,64}"$', q$ifMatch) ||
        !setequal(names(q), c("method", "url", "ifMatch")))
      .abort_etl("destination", "Require known R4 resource identity, PUT request and explicit weak If-Match version.")
    key <- paste(r$resourceType, r$id, sep = "/")
    if (!identical(e$fullUrl, paste0(base, "/", key)))
      .abort_etl("destination", "FullUrl must use the reviewed base and logical identity.")
    direct <- identical(q$url, key)
    # Conditional update is limited to one reviewed identifier search criterion.
    # Server-specific matching and zero-match behavior have NOT been certified.
    cond <- startsWith(q$url, paste0(r$resourceType, "?identifier=")) &&
      grepl("^[A-Za-z0-9._~%:-]+%7[Cc][A-Za-z0-9._~%:-]+$", sub("^[^=]+=", "", q$url))
    if (!direct && !cond)
      .abort_etl("destination", "Use identity PUT or explicit percent-encoded identifier conditional PUT.")
    list(key = key, type = r$resourceType, conditional = cond)
  })
  if (anyDuplicated(vapply(rows, "[[", character(1), "key")))
    .abort_etl("destination", "Duplicate resource identity in transaction.")
  rows
}
.dest_capable <- function(x, rows) {
  if (!identical(x$resourceType, "CapabilityStatement") ||
      !identical(x$fhirVersion, "4.0.1")) return(FALSE)
  has <- function(x, code) any(vapply(x, function(y) identical(y$code, code), logical(1)))
  any(vapply(x$rest, function(rest) {
    identical(rest$mode, "server") && has(rest$interaction, "transaction") &&
      all(vapply(rows, function(row) any(vapply(rest$resource, function(r)
        identical(r$type, row$type) && has(r$interaction, "update") &&
          identical(r$versioning, "versioned-update") &&
          (!row$conditional || isTRUE(r$conditionalUpdate)), logical(1))), logical(1)))
  }, logical(1)))
}
.dest_outcome <- function(x) {
  if (is.null(x)) return(c(fatal = 0L, error = 0L, warning = 0L, information = 0L, unknown = 0L))
  if (!.dest_object(x) || !identical(x$resourceType, "OperationOutcome") ||
      !is.list(x$issue) || !length(x$issue))
    return(c(fatal = 0L, error = 0L, warning = 0L, information = 0L, unknown = 1L))
  valid <- c("fatal", "error", "warning", "information")
  severity <- vapply(x$issue, function(i) {
    if (.dest_object(i) && .dest_text(i$severity) && i$severity %in% valid) i$severity else "unknown"
  }, character(1))
  stats::setNames(as.integer(table(factor(severity, levels = c(valid, "unknown")))), c(valid, "unknown"))
}
.dest_http <- function(url, timeout, body = NULL) {
  # Only the exact loopback address is permitted by caller. Prevent redirect
  # and proxy escape. No credential/token arguments, no diagnostics logging.
  tryCatch(suppressWarnings(suppressMessages({
    req <- httr2::request(url)
    req <- httr2::req_headers(req, Accept = "application/fhir+json")
    req <- httr2::req_options(req, followlocation = FALSE, proxy = "")
    req <- httr2::req_timeout(req, timeout)
    req <- httr2::req_error(req, is_error = function(resp) FALSE)
    if (!is.null(body)) req <- httr2::req_body_raw(req, charToRaw(enc2utf8(body)), "application/fhir+json")
    resp <- httr2::req_perform(req)
    raw <- httr2::resp_body_string(resp)
    list(code = httr2::resp_status(resp),
         mock_sentinel = httr2::resp_header(resp, "X-Fhiretl-Synthetic-Mock"), json = if (nchar(raw, type = "bytes") <= 5e6)
      tryCatch(.dest_parse(raw), error = function(e) NULL) else NULL)
  })), error = function(e) NULL)
}

#' Review a conditional FHIR R4 transaction; execute only on disposable loopback
#' @export
etl_transaction_preview <- function(bundle_json, base_url, execute = FALSE,
                                    max_entries = 50L, timeout = 10,
                                    target_fhir_version = "R4") {
  if (!.dest_text(target_fhir_version) || !target_fhir_version %in% c("R4", "4.0.1"))
    .abort_etl("destination", "Only FHIR R4 (4.0.1) is supported.")
  if (!is.logical(execute) || length(execute) != 1L || is.na(execute) ||
      !.db_limit(max_entries) || max_entries > 100L || !is.numeric(timeout) ||
      length(timeout) != 1L || is.na(timeout) || !is.finite(timeout) || timeout < 1 || timeout > 30)
    .abort_etl("destination", "Invalid explicit execution flag or transaction bounds.")
  base <- .dest_target(base_url)
  bundle <- .dest_parse(bundle_json)
  rows <- .dest_entries(bundle, base, max_entries)
  plan <- list(status = "dry-run", fhir_version = "4.0.1", entries = length(rows),
               conditional_entries = sum(vapply(rows, "[[", logical(1), "conditional")),
               request_sha256 = .preview_sha(bundle_json), destination_sha256 = .preview_sha(base),
               post_attempts = 0L, metadata_attempts = 0L)
  if (!execute) return(plan)
  # Hard gate: never contact a remote or real FHIR destination in this prototype.
  if (!startsWith(base, "http://127.0.0.1:"))
    .abort_etl("destination", "Execution is restricted to a disposable HTTP loopback test service.")
  if (!identical(Sys.getenv("FHIRETL_MOCK_DESTINATION"), "1"))
    .abort_etl("destination", "Set the isolated mock fixture flag before test execution.")
  # Synthetic-only fence for independently verified mock writes. No names,
  # identifiers, clinical attributes, arbitrary condition values or other
  # resources can reach even a local/tunneled service.
  for (e in bundle$entry) {
    r <- e$resource
    q <- e$request
    synthetic_cond <- paste0("Patient?identifier=https%3A%2F%2Fexample.invalid%2Fids%7C", r$id)
    if (!identical(r$resourceType, "Patient") || !grepl("^demo(-[a-z0-9-]+)?$", r$id) ||
        !setequal(names(r), c("resourceType", "id")) ||
        !identical(q$ifMatch, 'W/"1"') ||
        !q$url %in% c(paste0("Patient/", r$id), synthetic_cond))
      .abort_etl("destination", "Only minimal synthetic demo Patient entries may be executed.")
  }
  if (!requireNamespace("httr2", quietly = TRUE))
    .abort_etl("destination", "Install httr2 for the loopback transport.")
  for (attempt in 1:2) {
    plan$metadata_attempts <- attempt
    meta <- .dest_http(paste0(base, "/metadata"), timeout)
    if (!is.null(meta) && !meta$code %in% c(429L, 500L, 502L, 503L, 504L)) break
    if (attempt == 1L) Sys.sleep(0.2)
  }
  if (is.null(meta) || meta$code != 200L ||
      !identical(meta$mock_sentinel, "fhiretl-mock-v1") ||
      !isTRUE(tryCatch(.dest_capable(meta$json, rows), error = function(e) FALSE))) {
    plan$status <- "capability-blocked"
    return(plan)
  }
  # Never automatically retry POST: connection failure or a 5xx may follow commit.
  plan$post_attempts <- 1L
  result <- .dest_http(base, timeout, bundle_json)
  if (is.null(result)) {
    plan$status <- "uncertain-reconcile"
    return(plan)
  }
  plan$http_status <- result$code
  x <- result$json
  if (!is.null(x) && identical(x$resourceType, "OperationOutcome")) {
    plan$outcome_counts <- .dest_outcome(x)
    plan$status <- if (result$code %in% c(400L, 401L, 403L, 404L, 409L, 412L, 422L))
      "rejected-review" else "uncertain-reconcile"
    return(plan)
  }
  if (result$code != 200L || is.null(x) || !identical(x$resourceType, "Bundle") ||
      !identical(x$type, "transaction-response") || length(x$entry) != length(rows)) {
    plan$status <- "uncertain-reconcile"
    return(plan)
  }
  # FHIR transaction-response is in request-entry order. Require matching
  # logical resource location; never follow locations or expose diagnostics.
  report <- tryCatch(lapply(seq_along(rows), function(i) {
    e <- x$entry[[i]]$response
    if (!.dest_text(e$status) || !grepl("^[1-5][0-9]{2}($| )", e$status))
      stop("invalid status")
    loc <- e$location
    key <- rows[[i]]$key
    allowed_location <- .dest_text(loc) && any(vapply(c(key, paste0(base, "/", key)),
      function(k) identical(loc, k) || (startsWith(loc, paste0(k, "/_history/")) &&
        grepl("^[A-Za-z0-9.-]{1,64}$", substring(loc, nchar(k) + 11L))), logical(1)))
    list(entry = i, status_code = as.integer(substr(e$status, 1, 3)),
         identity_matches = allowed_location, outcome_counts = .dest_outcome(e$outcome))
  }), error = function(e) NULL)
  if (is.null(report)) {
    plan$status <- "uncertain-reconcile"
    return(plan)
  }
  plan$entries_response <- report
  ok <- vapply(report, function(r) r$status_code %in% c(200L, 201L) &&
    r$identity_matches && sum(r$outcome_counts[c("fatal", "error", "unknown")]) == 0L, logical(1))
  plan$status <- if (all(ok)) "mock-reconciled" else "uncertain-reconcile"
  plan
}
