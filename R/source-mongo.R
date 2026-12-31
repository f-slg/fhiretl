# Strict projection of extended JSON values, without numeric simplification.
.mongo_scalar <- function(value, kind) {
  scalar_text <- function(x) is.character(x) && length(x) == 1L && !is.na(x)
  unwrap <- function(x, key) {
    if (!is.list(x) || !identical(names(x), key) || !scalar_text(x[[key]]))
      .abort_etl("mongo", "Expected an explicit BSON Extended JSON wrapper.")
    x[[key]]
  }
  if (is.null(value)) .abort_etl("mongo", "Missing or null required projected field.")
  if (kind == "text") {
    if (!scalar_text(value)) .abort_etl("mongo", "Expected BSON text; no coercion.")
    return(value)
  }
  if (kind == "oid") {
    x <- unwrap(value, "$oid")
    if (!grepl("^[0-9a-f]{24}$", x)) .abort_etl("mongo", "Invalid BSON ObjectId.")
    return(x)
  }
  if (kind == "decimal") {
    x <- unwrap(value, "$numberDecimal")
    if (!grepl("^-?[0-9]+(\\.[0-9]+)?$", x))
      .abort_etl("mongo", "Expected finite non-exponential Decimal128 text.")
    return(x)
  }
  if (kind == "date") {
    x <- unwrap(value, "$date")
    if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]{1,3})?Z$", x))
      .abort_etl("mongo", "Expected an explicit ISO UTC BSON date.")
    return(x)
  }
  .abort_etl("mongo", "Unsupported BSON projection kind.")
}

.mongo_frame <- function(lines, columns) {
  rows <- lapply(lines, function(line) {
    if (!is.character(line) || length(line) != 1L || is.na(line) || !startsWith(trimws(line), "{"))
      .abort_etl("mongo", "Expected literal Extended JSON object text.")
    object <- .safe(jsonlite::parse_json(line, simplifyVector = FALSE),
                    "mongo", "Invalid Extended JSON document.")
    if (!is.list(object) || is.null(names(object)) || anyDuplicated(names(object)))
      .abort_etl("mongo", "Expected an Extended JSON object with unique field names.")
    vapply(names(columns), function(key) .mongo_scalar(object[[key]], columns[[key]]),
           character(1), USE.NAMES = FALSE)
  })
  as.data.frame(stats::setNames(lapply(seq_along(columns), function(i) {
    vapply(rows, function(x) x[[i]], character(1))
  }), names(columns)), stringsAsFactors = FALSE, check.names = FALSE)
}

#' Produce bounded offline FHIR R4 from MongoDB documents
#' @export
etl_preview_mongo <- function(collection, columns, mapping, query = "{}",
                               batch_size = 1000L, max_rows = 10000L,
                               dry_run = TRUE, previous = NULL,
                               include_bundle = FALSE, target_fhir_version = "R4",
                               byte_limits = .preview_byte_defaults(), expected_engine_shas = NULL) {
  if (!is.character(target_fhir_version) || length(target_fhir_version) != 1L ||
      is.na(target_fhir_version) || !target_fhir_version %in% c("R4", "4.0.1"))
    .abort_etl("preview", "Only FHIR R4 (4.0.1) construction is supported.")
  if (!inherits(collection, "mongo")) .abort_etl("mongo", "Use a mongolite collection.")
  if (!is.character(columns) || !length(columns) || anyNA(columns) ||
      is.null(names(columns)) || anyNA(names(columns)) || anyDuplicated(names(columns)) ||
      !all(grepl("^[A-Za-z_][A-Za-z0-9_]*$", names(columns))) ||
      !all(columns %in% c("text", "oid", "decimal", "date")))
    .abort_etl("mongo", "Declare named top-level text, oid, decimal or date fields.")
  if (!is.character(query) || length(query) != 1L || is.na(query) ||
      !startsWith(trimws(query), "{") || !jsonlite::validate(query))
    .abort_etl("mongo", "Provide a trusted JSON filter object.")
  # Only reviewed find filters are accepted; no raw commands/aggregation.
  if (!.db_limit(batch_size) || !.db_limit(max_rows) || max_rows >= .Machine$integer.max)
    .abort_etl("mongo", "Invalid positive batch or row limit.")
  for (flag in list(dry_run, include_bundle)) {
    if (!is.logical(flag) || length(flag) != 1L || is.na(flag))
      .abort_etl("mongo", "Flags must be TRUE or FALSE.")
  }
  projection <- stats::setNames(as.list(rep(1L, length(columns))), names(columns))
  if (!"_id" %in% names(columns)) projection[["_id"]] <- 0L
  fields <- jsonlite::toJSON(projection, auto_unbox = TRUE)
  plan <- list(status = "dry-run", target_fhir_version = "4.0.1",
               driver = "mongolite", query_sha256 = .preview_sha(query),
               projected_count = length(columns), batch_size = batch_size, max_rows = max_rows)
  limits <- .preview_limits(byte_limits)
  expected <- .preview_expected_shas(expected_engine_shas)
  plan$byte_limits <- limits
  plan$expected_engine_shas <- expected
  if (dry_run) return(plan)
  if (!requireNamespace("mongolite", quietly = TRUE))
    .abort_etl("mongo", "Install mongolite for document extraction.")
  .preview_handshake(expected)
  iter <- .safe(suppressMessages(collection$iterate(query = query, fields = fields,
                  sort = '{"_id":1}', limit = as.integer(max_rows + 1))),
                "mongo", "Could not open the reviewed document cursor.")
  # mongolite exposes no explicit close method: release the iterator and
  # invoke GC on exit (including failure). Collection stays caller-owned.
  on.exit({rm(iter); invisible(gc())}, add = TRUE)
  sources <- list()
  rows <- 0
  bytes <- 0
  batch <- 0L
  repeat {
    n <- as.integer(min(batch_size, as.double(max_rows) - rows + 1))
    lines <- .safe(iter$json(n), "mongo", "Could not read projected documents.")
    if (!length(lines)) break
    if (rows + length(lines) > max_rows)
      .abort_etl("mongo", "Source row limit exceeded; the preview is incomplete.")
    bytes <- .preview_mongo_bytes(lines, bytes, limits)
    data <- .mongo_frame(lines, columns)
    # Bound decoded projected field UTF-8 sizes as well as raw JSON bytes.
    .preview_rows_bytes(data, limits)
    batch <- batch + 1L
    sources[[paste0("batch", batch)]] <- .safe(withCallingHandlers(
      fhirbuild::build_source(data, mapping),
      warning = function(w) .abort_etl("mongo", "Construction emitted a warning.")),
      "mongo", "Could not construct projected documents.")
    rows <- rows + length(lines)
  }
  result <- .finish_preview(sources, list(rows = rows, batches = batch),
                            previous, include_bundle, "4.0.1")
  result$source_payload_bytes <- bytes
  result
}
