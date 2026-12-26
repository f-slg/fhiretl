# Bounded, offline composition; graph verification is global to this preview.
# No FHIR client or write endpoint is accepted.
.preview_sha <- function(x) digest::digest(enc2utf8(x), algo = "sha256", serialize = FALSE)

.preview_engine <- function(pkg) {
  d <- utils::packageDescription(pkg)
  sha <- d$RemoteSha
  if (is.null(sha)) sha <- d$GithubSHA1
  list(version = as.character(utils::packageVersion(pkg)),
       sha = if (is.null(sha)) NA_character_ else as.character(sha))
}

#' Produce an offline FHIR construction preview from a bounded DBI query
#' @export
etl_preview_fhir <- function(con, query, mapping, params = list(),
                             batch_size = 1000L, max_rows = 10000L,
                             dry_run = TRUE, previous = NULL,
                             include_bundle = FALSE, target_fhir_version = "R4",
                             byte_limits = .preview_byte_defaults(), expected_engine_shas = NULL,
                             strategy = "dbi-bind") {
  strategy <- .db_source_strategy(strategy)
  if (!is.character(target_fhir_version) || length(target_fhir_version) != 1L ||
      is.na(target_fhir_version) || !target_fhir_version %in% c("R4", "4.0.1"))
    .abort_etl("preview", "Only FHIR R4 (4.0.1) construction is supported.")
  target_fhir_version <- "4.0.1"
  if (!is.logical(include_bundle) || length(include_bundle) != 1L ||
      is.na(include_bundle)) .abort_etl("preview", "include_bundle must be TRUE or FALSE.")
  plan <- etl_stream_dbi(con, query, params, batch_size = batch_size,
                        max_rows = max_rows, dry_run = TRUE, strategy = strategy)
  if (!is.logical(dry_run) || length(dry_run) != 1L || is.na(dry_run))
    .abort_etl("preview", "dry_run must be TRUE or FALSE.")
  limits <- .preview_limits(byte_limits)
  expected <- .preview_expected_shas(expected_engine_shas)
  plan$byte_limits <- limits
  if (strategy == "firebird-rjdbc-local-fixture" &&
      !setequal(names(expected), c("fhirviews","fhirbuild")))
    .abort_etl("preview","Firebird fixture preview requires explicit exact engine SHA pins.")
  plan$expected_engine_shas <- expected
  plan$target_fhir_version <- target_fhir_version
  if (dry_run) return(plan)
  if (is.list(previous) && !identical(previous[["source_binding", exact = TRUE]], plan[["source_binding", exact = TRUE]]))
    .abort_etl("preview", "Previous manifest source binding strategy does not match.")
  .preview_handshake(expected)
  # Capture only bounded typed batches, then verify the entire graph.
  # The source query must have deterministic ordering and a consistent snapshot.
  sources <- list()
  bytes <- 0
  stream <- etl_stream_dbi(con, query, params, batch_size = batch_size,
                           max_rows = max_rows, dry_run = FALSE, strategy = strategy,
                           callback = function(data, n) {
    bytes <<- .preview_add_bytes(.preview_rows_bytes(data, limits), bytes, limits)
    sources[[paste0("batch", n)]] <<- withCallingHandlers(
      fhirbuild::build_source(data, mapping),
      warning = function(w) .abort_etl("preview", "Construction emitted a warning."))
  })
  if (!identical(stream[["source_binding", exact = TRUE]], plan[["source_binding", exact = TRUE]]))
    .abort_etl("preview", "Source binding metadata changed between planning and execution.")
  result <- .finish_preview(sources, stream, previous, include_bundle, target_fhir_version)
  if (strategy %in% c("h2-rjdbc","firebird-rjdbc-local-fixture"))
    result$manifest$source_binding <- stream[["source_binding", exact = TRUE]]
  result$source_payload_bytes <- bytes
  result
}

# Shared graph and reconciliation for relational and document sources.
.finish_preview <- function(sources, stream, previous, include_bundle, target_fhir_version) {
  built <- .safe(withCallingHandlers({
    if (stream$rows == 0) {
      '{"resourceType":"Bundle","type":"collection","entry":[]}'
    } else {
      graph <- fhirbuild::build_graph(sources)
      fhirbuild::build_bundle_json(graph, "collection",
        base_url = "https://example.invalid/fhir")
    }
  }, warning = function(w) .abort_etl("preview", "Construction emitted a warning.")),
  "preview", "Construction or graph validation failed.")
  # The original serialization preserves decimal scale; parsing is only used
  # for reconciliation over logical identities, not to reconstruct JSON.
  parsed <- .safe(jsonlite::parse_json(built, simplifyVector = FALSE), "preview",
                  "Could not interpret the constructed collection.")
  keys <- vapply(parsed$entry, function(x) {
    r <- x$resource
    if (!is.character(r$id) || length(r$id) != 1L || is.na(r$id) ||
        !is.character(r$resourceType) || length(r$resourceType) != 1L ||
        is.na(r$resourceType)) .abort_etl("preview", "Invalid resource identity.")
    paste0(r$resourceType, "/", r$id)
  }, character(1))
  if (length(keys) != stream$rows || anyDuplicated(keys))
    .abort_etl("preview", "Source rows and unique resource identities must reconcile.")
  identity_sha <- .preview_sha(paste(sort(keys, method = "radix"), collapse = "\n"))
  engine <- list(fhirviews = .preview_engine("fhirviews"), fhirbuild = .preview_engine("fhirbuild"))
  manifest <- list(contract = "fhiretl-r4-preview-v2", target_fhir_version = target_fhir_version,
                   source_rows = stream$rows,
                   resources = length(keys), identity_sha256 = identity_sha,
                   collection_sha256 = .preview_sha(built), engines = engine)
  if (!is.null(previous)) {
    if (!is.list(previous) || !identical(previous$contract, manifest$contract) ||
        !all(vapply(c("identity_sha256", "collection_sha256"), function(k) {
          h <- previous[[k]]
          is.character(h) && length(h) == 1L && !is.na(h) &&
            grepl("^[a-f0-9]{64}$", h)
        }, logical(1)))) .abort_etl("preview", "Previous manifest has an unsupported contract.")
  }
  comparison <- if (is.null(previous)) "first" else
    if (!identical(previous$identity_sha256, identity_sha)) "identities-changed" else
    if (!identical(previous$collection_sha256, manifest$collection_sha256)) "collection-changed" else
    if (!identical(previous$engines, engine)) "engine-changed" else "identical"
  # Neither row hashes nor source identifiers are printed. Even aggregate
  # content digests are sensitive metadata; callers must protect manifests.
  out <- list(status = "offline-preview", reconciliation = comparison,
              manifest = manifest, batches = stream$batches)
  if (include_bundle) out$bundle_json <- built
  out
}
