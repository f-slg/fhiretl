# Validate exact decompressed bytes before a text reader can truncate NULs
# or convert invalid UTF-8. The cap bounds a single physical input line, not
# the memory used by the downstream evaluator or the number of lines.
.scan_ndjson <- function(path, callback, file_index, max_line_bytes = 16L * 1024L * 1024L,
                         chunk_bytes = 64L * 1024L) {
  source <- if (grepl("\\.gz$", path, ignore.case = TRUE)) gzfile(path, "rb") else file(path, "rb")
  on.exit(close(source), add = TRUE)
  line <- 1
  parts <- list()
  bytes <- 0
  append_part <- function(part) {
    if (any(part == as.raw(0)))
      .abort_etl("input", "Raw NUL bytes are not permitted in NDJSON.", line = line, file_index = file_index)
    if (bytes + length(part) > max_line_bytes)
      .abort_etl("input", "Decompressed NDJSON line byte limit exceeded.", line = line, file_index = file_index)
    if (length(part)) parts[[length(parts) + 1L]] <<- part
    bytes <<- bytes + length(part)
  }
  flush <- function() {
    raw_line <- if (length(parts)) do.call(c, parts) else raw()
    # A leading UTF-8 BOM belongs to the file, not the first JSON key.
    if (line == 1 && length(raw_line) >= 3L &&
        identical(raw_line[1:3], as.raw(c(239, 187, 191)))) {
      raw_line <- raw_line[-(1:3)]
    }
    txt <- rawToChar(raw_line)
    if (!validUTF8(txt))
      .abort_etl("input", "Invalid UTF-8 input.", line = line, file_index = file_index)
    Encoding(txt) <- "UTF-8"
    callback(txt, line)
    line <<- line + 1
    bytes <<- 0
    parts <<- list()
  }
  repeat {
    chunk <- readBin(source, what = "raw", n = chunk_bytes)
    if (!length(chunk)) break
    lfs <- which(chunk == as.raw(10))
    pos <- 1L
    for (lf in lfs) {
      if (lf > pos) append_part(chunk[seq.int(pos, lf - 1L)])
      flush()
      pos <- lf + 1L
    }
    if (pos <= length(chunk)) append_part(chunk[seq.int(pos, length(chunk))])
  }
  # Preserve a valid final line without a trailing LF; CRLF is JSON whitespace.
  if (bytes > 0) flush()
  invisible(NULL)
}

.assert_unique_json_members <- function(node, line, file_index, depth = 1L) {
  if (!is.list(node)) return(invisible(NULL))
  if (depth > 128L)
    .abort_etl("input", "NDJSON object nesting limit exceeded.", line = line, file_index = file_index)
  keys <- names(node)
  if (!is.null(keys) && anyDuplicated(keys)) {
    .abort_etl("input", "Duplicate JSON object member names are not permitted.",
               line = line, file_index = file_index)
  }
  for (child in node) {
    if (is.list(child)) .assert_unique_json_members(child, line, file_index, depth + 1L)
  }
  invisible(NULL)
}

# Ignore escaped backslashes and paired UTF-16 surrogates. An escaped
# NUL truncates R strings and an unpaired surrogate may be silently changed.
.invalid_escape <- function(txt) {
  if (!grepl("\\u", txt, fixed = TRUE, useBytes = TRUE)) return(FALSE)
  pattern <- paste0(
    "\\\\\\\\(*SKIP)(*FAIL)|",
    "\\\\u[Dd][89AaBb][0-9A-Fa-f]{2}\\\\u[Dd][C-Fc-f][0-9A-Fa-f]{2}(*SKIP)(*FAIL)|",
    "\\\\u(?:0000|[Dd][8-9A-Fa-f][0-9A-Fa-f]{2})")
  grepl(pattern, txt, perl = TRUE, useBytes = TRUE)
}

# Bundle, Binary and Parameters hold other payloads: one row per resource
# would silently misrepresent them.
.r4_row_types <- function() {
  types <- readLines(system.file("extdata", "r4-resource-types-143.txt",
                                 package = "fhiretl"), warn = FALSE)
  if (length(types) != 143L || anyDuplicated(types)) {
    .abort_etl("schema", "The installed R4 resource type list is incomplete.")
  }
  types
}

# Validate each member before the projection engine sees the text. In
# particular, jsonlite and JavaScript can disagree on duplicate member names.
# Keep the same input contract with older fhirviews versions, too.
.preflight <- function(paths) {
  count <- 0
  known_types <- .r4_row_types()
  for (i in seq_along(paths)) {
    inspect <- function(txt, line) {
      if (!nzchar(trimws(txt))) return(invisible(NULL))
      if (.invalid_escape(txt)) {
        .abort_etl("input", "Invalid Unicode escape or escaped NUL in NDJSON.",
                   line = line, file_index = i)
      }
      # parse_json works on literal text, never on a URL or a file name.
      resource <- if (startsWith(trimws(txt), "{") && isTRUE(jsonlite::validate(txt))) {
        tryCatch(jsonlite::parse_json(txt, simplifyVector = FALSE),
                 error = function(e) NULL)
      }
      .assert_unique_json_members(resource, line, i)
      kind <- if (is.list(resource)) resource[["resourceType", exact = TRUE]]
      if (!is.character(kind) || length(kind) != 1L || is.na(kind) ||
          !grepl("^[A-Z][A-Za-z0-9]*\\z", kind, perl = TRUE)) {
        .abort_etl("input", "Each nonblank line must be a JSON FHIR resource object (not a Bundle).",
                   line = line, file_index = i)
      }
      if (!kind %in% known_types) {
        .abort_etl("input", "Use a known R4 row resource (not a Bundle, Binary, Parameters, abstract or unknown type).",
                   line = line, file_index = i)
      }
      count <<- count + 1
    }
    .safe(withCallingHandlers(.scan_ndjson(paths[[i]], inspect, i), warning = function(w) {
      .abort_etl("input", "Input could not be read without warnings.", file_index = i)
    }), "input", "Could not scan a local NDJSON file.")
  }
  count
}
