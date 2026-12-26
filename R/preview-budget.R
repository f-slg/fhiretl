# Payload budgets are measured after the driver returns a batch, before
# retaining it or building the global graph. They are not heap/driver limits.
.preview_limits <- function(limits) {
  keys <- c("field", "document", "batch", "total")
  if (!is.numeric(limits) || !identical(sort(names(limits)), sort(keys)) ||
      anyNA(limits) || any(!is.finite(limits)) ||
      any(limits < 1 | limits != floor(limits) | limits > .Machine$integer.max))
    .abort_etl("budget", "Provide positive integer byte limits for field, document, batch and total.")
  limits[keys]
}
.preview_byte_defaults <- function() c(field = 1048576, document = 2097152,
                                      batch = 8388608, total = 67108864)

.preview_text_bytes <- function(x) {
  b <- nchar(enc2utf8(x), type = "bytes", allowNA = TRUE)
  b[is.na(b)] <- 1
  as.double(b)
}

# DBI metric: UTF-8 bytes of strings, fixed storage bytes for primitive
# numeric/logical/raw atoms, one byte for a missing string. Do not transform
# data or serialize large copies; reject arbitrary nested/list/matrix fields.
.preview_rows_bytes <- function(tab, limits) {
  sizes <- numeric(nrow(tab))
  for (column in tab) {
    if (is.factor(column) || !is.null(dim(column)) || is.list(column))
      .abort_etl("budget", "Only scalar primitive source columns can be budgeted.")
    bytes <- switch(typeof(column),
      character = .preview_text_bytes(column),
      integer = rep(4, length(column)), logical = rep(4, length(column)),
      double = rep(8, length(column)), raw = rep(1, length(column)),
      .abort_etl("budget", "Unsupported source column storage for byte budgeting."))
    if (any(bytes > limits[["field"]]))
      .abort_etl("budget", "Source field byte limit exceeded.")
    sizes <- sizes + bytes
  }
  if (any(sizes > limits[["document"]]))
    .abort_etl("budget", "Source row/document byte limit exceeded.")
  sum(sizes)
}

.preview_add_bytes <- function(batch_bytes, previous, limits) {
  if (batch_bytes > limits[["batch"]])
    .abort_etl("budget", "Source batch byte limit exceeded.")
  total <- previous + batch_bytes
  if (total > limits[["total"]])
    .abort_etl("budget", "Source total byte limit exceeded.")
  total
}

.preview_mongo_bytes <- function(lines, previous, limits) {
  bytes <- .preview_text_bytes(lines)
  if (any(bytes > limits[["document"]]))
    .abort_etl("budget", "MongoDB Extended JSON document byte limit exceeded.")
  .preview_add_bytes(sum(bytes), previous, limits)
}

.preview_expected_shas <- function(shas) {
  if (is.null(shas)) return(NULL)
  if (!is.character(shas) || !length(shas) || is.null(names(shas)) ||
      anyNA(shas) || anyDuplicated(names(shas)) ||
      !all(names(shas) %in% c("fhirviews", "fhirbuild")) ||
      !all(grepl("^[0-9a-fA-F]{40}$", shas)))
    .abort_etl("preview", "Expected engine SHAs must name fhirviews/fhirbuild with 40 hexadecimal digits.")
  stats::setNames(tolower(shas), names(shas))
}

.preview_handshake <- function(expected) {
  if (!requireNamespace("fhirbuild", quietly = TRUE))
    .abort_etl("preview", "Install a supported fhirbuild development candidate.")
  required <- c("build_source", "build_graph", "build_bundle_json")
  if (!all(required %in% getNamespaceExports("fhirbuild")) ||
      !all(vapply(required, function(n) is.function(getExportedValue("fhirbuild", n)), logical(1))))
    .abort_etl("preview", "Installed fhirbuild lacks the required construction API.")
  if (length(expected)) for (pkg in names(expected)) {
    actual <- .preview_engine(pkg)$sha
    if (!is.character(actual) || length(actual) != 1L || is.na(actual) ||
        !identical(tolower(actual), expected[[pkg]]))
      .abort_etl("preview", "Installed engine SHA does not match the explicit pin.")
  }
  invisible(NULL)
}
