# An intentionally narrow, SQLite-specific adapter. Do not infer that
# transactional DDL, connection locality, or type mapping hold for other DBs.
.state_table <- "_fhiretl_state"
.stage_table <- "_fhiretl_stage"

.abort_etl <- function(phase, message, block = NULL, line = NULL, file_index = NULL) {
  stop(structure(
    list(message = message, call = NULL, phase = phase, block = block, line = line, file_index = file_index),
    class = c("fhiretl_error", "error", "condition")
  ))
}

.safe <- function(expr, phase, message, block = NULL) {
  tryCatch(force(expr), error = function(e) {
    if (inherits(e, "fhiretl_error")) stop(e)
    # Never attach raw DB errors or input-dependent error messages.
    .abort_etl(phase, message, block)
  })
}

.check_target <- function(con, table) {
  if (!inherits(con, "SQLiteConnection") || !DBI::dbIsValid(con)) {
    .abort_etl("input", "Use an open RSQLite connection.")
  }
  if (!is.character(table) || length(table) != 1L || is.na(table) ||
      !grepl("^[a-z][a-z0-9_]{0,62}$", table) ||
      startsWith(table, "sqlite_") || startsWith(table, "fhiretl_")) {
    .abort_etl("input", "Use a non-reserved lowercase table identifier (1-63 characters).")
  }
  invisible(NULL)
}

.quote <- function(con, name) as.character(DBI::dbQuoteIdentifier(con, name))

.table_names <- function(con) tolower(DBI::dbListTables(con))

# SQLite identifiers are case-insensitive: check against existing names
# even when the supplied spelling differs.
.exists <- function(con, name) tolower(name) %in% .table_names(con)

.paths <- function(files) {
  if (!is.character(files) || !length(files) || anyNA(files) ||
      any(!nzchar(files)) ||
      any(!grepl("\\.ndjson(\\.gz)?$", files, ignore.case = TRUE)) ||
      any(!file.exists(files)) || any(dir.exists(files))) {
    .abort_etl("input", "Supply existing local .ndjson or .ndjson.gz files.")
  }
  .safe(normalizePath(files, winslash = "/", mustWork = TRUE),
        "input", "Could not resolve local input files.")
}

.identities <- function(paths) {
  .safe(vapply(paths, function(p) digest::digest(file = p, algo = "sha256"),
               character(1), USE.NAMES = FALSE),
        "input", "Could not hash a local input file.")
}

# Only actual JSON resource objects are passed to the upstream evaluator.
# In particular a JSON string or array of strings must never be interpreted
# as a file name by an upstream input parser. Bundle unpacking is not
# part of this adapter's contract.
.r4_row_types <- function() {
  types <- readLines(system.file("extdata", "r4-resource-types-143.txt", package = "fhiretl"), warn = FALSE)
  if (length(types) != 143L || anyDuplicated(types))
    .abort_etl("schema", "The frozen R4 row resource registry is incompatible.")
  types
}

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

.assert_unique_json_members <- function(node, line, file_index, depth = 0L) {
  if (depth > 128L)
    .abort_etl("input", "NDJSON object nesting limit exceeded.", line = line, file_index = file_index)
  if (is.list(node)) {
    keys <- names(node)
    if (!is.null(keys) && anyDuplicated(keys))
      .abort_etl("input", "Duplicate JSON object member names are not permitted.", line = line, file_index = file_index)
    for (child in node) .assert_unique_json_members(child, line, file_index, depth + 1L)
  }
  invisible(NULL)
}

.preflight <- function(paths, batch_size) {
  count <- 0
  known_types <- .r4_row_types()
  for (i in seq_along(paths)) {
    scan_one <- function(path) {
      .scan_ndjson(path, function(txt, line) {
        if (!nzchar(trimws(txt))) return(invisible(NULL))
        if (!startsWith(trimws(txt), "{"))
          .abort_etl("input", "Each nonblank line must be a literal JSON FHIR resource object (not a Bundle).",
                     line = line, file_index = i)
        resource <- tryCatch(jsonlite::parse_json(txt, simplifyVector = FALSE),
                             error = function(e) NULL)
        .assert_unique_json_members(resource, line, i)
        kind <- if (is.list(resource)) resource[["resourceType", exact = TRUE]] else NULL
        if (!is.character(kind) || length(kind) != 1L || is.na(kind) ||
            !grepl("^[A-Z][A-Za-z0-9]*$", kind))
          .abort_etl("input", "Each nonblank line must be a JSON FHIR resource object (not a Bundle).",
                     line = line, file_index = i)
        if (!kind %in% known_types)
          .abort_etl("input", "Use a known R4 row resource (not a Bundle, Binary, Parameters, abstract or unknown type); explicit special-payload handling required.",
                     line = line, file_index = i)
        count <<- count + 1
      }, file_index = i)
    }
    .safe(withCallingHandlers(scan_one(paths[[i]]), warning = function(w) {
      .abort_etl("input", "Input could not be read without warnings.", file_index = i)
    }), "input", "Could not scan a local NDJSON file.")
  }
  count
}

# Contract is independent of later batch composition. Only flat scalar
# primitives are persisted in v0.0.0.9000. The evaluator owns FHIR semantics.
.contract <- function(view) {
  primitives <- c("base64Binary", "boolean", "canonical", "code", "date",
                  "dateTime", "decimal", "id", "instant", "integer", "markdown",
                  "oid", "positiveInt", "string", "time", "unsignedInt", "uri",
                  "url", "uuid", "xhtml")
  types <- character()
  add <- function(node) {
    for (col in node$column) {
      if (!is.character(col$name) || length(col$name) != 1L ||
          is.na(col$name) || !grepl("^[A-Za-z_][A-Za-z0-9_]*$", col$name) ||
          !is.character(col$type) || length(col$type) != 1L ||
          is.na(col$type) || !col$type %in% primitives ||
          isTRUE(col$collection)) {
        .abort_etl("schema", "Declare a supported scalar FHIR primitive type for each named column.")
      }
      existing <- match(tolower(col$name), tolower(names(types)))
      if (!is.na(existing) &&
          (!identical(names(types)[existing], col$name) ||
           !identical(unname(types[existing]), col$type))) {
        .abort_etl("schema", "View columns conflict under SQLite name or type rules.")
      }
      if (is.na(existing)) types[col$name] <<- col$type
    }
    for (child in node$select) add(child)
    for (child in node$unionAll) add(child)
  }
  add(view)
  if (!length(types)) .abort_etl("schema", "The view has no scalar columns.")
  types
}

# A deterministic SQLite schema, even when the input has zero resources/rows.
.sql_types <- function(types) {
  result <- rep("TEXT", length(types))
  result[types %in% c("boolean", "integer", "positiveInt", "unsignedInt")] <- "INTEGER"
  result[types == "decimal"] <- "REAL"
  stats::setNames(result, names(types))
}

.state_init <- function(con) {
  if (!.exists(con, .state_table)) {
    DBI::dbExecute(con, paste0(
      "CREATE TABLE ", .quote(con, .state_table),
      " (target TEXT PRIMARY KEY NOT NULL, run_id TEXT NOT NULL, ",
      "manifest_json TEXT NOT NULL, format INTEGER NOT NULL CHECK(format = 1))"
    ))
  }
  expected <- c("target", "run_id", "manifest_json", "format")
  if (!identical(DBI::dbListFields(con, .state_table), expected)) {
    .abort_etl("checkpoint", "Reserved checkpoint table has an incompatible schema.")
  }
}

.read_checkpoint <- function(con, table) {
  if (!.exists(con, .state_table)) return(NULL)
  .state_init(con)
  x <- DBI::dbGetQuery(con, paste0(
    "SELECT run_id, manifest_json, format FROM ", .quote(con, .state_table),
    " WHERE target = ?"), params = list(table))
  if (!nrow(x)) return(NULL)
  if (nrow(x) != 1L || !isTRUE(x$format[[1L]] == 1L)) {
    .abort_etl("checkpoint", "Checkpoint has an incompatible format.")
  }
  txt <- x[["manifest_json"]][[1L]]
  if (!is.character(txt) || length(txt) != 1L || is.na(txt) || !startsWith(trimws(txt), "{"))
    .abort_etl("checkpoint", "Checkpoint must contain literal JSON object text.")
  m <- jsonlite::parse_json(txt, simplifyVector = TRUE)
  if (!is.list(m) || !identical(m[["run_id", exact = TRUE]], x$run_id[[1L]]) ||
      !identical(m[["table", exact = TRUE]], table) || !is.numeric(m[["rows", exact = TRUE]]) ||
      length(m[["rows", exact = TRUE]]) != 1L || is.na(m[["rows", exact = TRUE]]) || !is.finite(m[["rows", exact = TRUE]]) ||
      m[["rows", exact = TRUE]] < 0 || !is.character(m[["columns", exact = TRUE]])) {
    .abort_etl("checkpoint", "Checkpoint contents are incompatible.")
  }
  if (!identical(m[["integrity_contract"]], "sqlite-typed-multiset-v1") ||
      !is.character(m[["content_sha256"]]) || length(m[["content_sha256"]]) != 1L ||
      is.na(m[["content_sha256"]]) || !grepl("^[a-f0-9]{64}$", m[["content_sha256"]]) ||
      !is.character(m[["fhir_types"]]) || length(m[["fhir_types"]]) != length(m[["columns"]])) {
    .abort_etl("checkpoint", "Checkpoint lacks a supported typed content digest; rebuild in a new managed table.")
  }
  m
}

.row_count <- function(con, name) {
  DBI::dbGetQuery(con, paste0("SELECT COUNT(*) AS n FROM ", .quote(con, name)))$n[[1L]]
}

.content_digest <- function(con, table, columns, fhir_types) {
  declared <- DBI::dbGetQuery(con, paste0("PRAGMA table_info(", .quote(con, table), ")"))
  expected_types <- unname(.sql_types(stats::setNames(fhir_types, columns)))
  if (!identical(declared[["name"]], columns) ||
      !identical(toupper(declared[["type"]]), expected_types))
    .abort_etl("checkpoint", "Managed table declaration does not match its checkpoint.")
  # SQLite storage type prefix and canonical byte/text/numeric encoding.
  # Sort the row representation, retaining duplicates, to make the digest
  # a multiset identity rather than relying on accidental physical row order.
  term <- vapply(columns, function(name) {
    col <- .quote(con, name)
    paste0("CASE typeof(", col, ") WHEN 'null' THEN 'N' ",
      "WHEN 'integer' THEN 'I:' || printf('%lld', ", col, ") ",
      "WHEN 'real' THEN 'R:' || printf('%!.26g', ", col, ") ",
      "WHEN 'text' THEN 'T:' || hex(CAST(", col, " AS BLOB)) ",
      "WHEN 'blob' THEN 'B:' || hex(", col, ") END")
  }, character(1))
  query <- paste0("SELECT ", paste(term, collapse = " || '|' || "),
                  " AS row_repr FROM ", .quote(con, table),
                  " ORDER BY row_repr COLLATE BINARY")
  seed <- digest::digest(as.character(jsonlite::toJSON(
    list(contract = "sqlite-typed-multiset-v1", columns = as.list(columns),
         types = as.list(expected_types)), auto_unbox = TRUE)), algo = "sha256", serialize = FALSE)
  res <- DBI::dbSendQuery(con, query)
  on.exit(try(DBI::dbClearResult(res), silent = TRUE), add = TRUE)
  repeat {
    batch <- DBI::dbFetch(res, n = 1000L)[["row_repr"]]
    if (!length(batch)) break
    if (anyNA(batch)) .abort_etl("checkpoint", "Could not encode typed destination rows.")
    seed <- digest::digest(paste(seed, paste(batch, collapse = "\n"), sep = "\n"),
                          algo = "sha256", serialize = FALSE)
  }
  seed
}

.assert_active <- function(con, table, m) {
  if (!.exists(con, table) ||
      !identical(DBI::dbListFields(con, table), unname(m[["columns"]])) ||
      !isTRUE(as.numeric(.row_count(con, table)) == m[["rows"]])) {
    .abort_etl("checkpoint", "Managed table is missing or does not match its checkpoint; refusing automatic repair.")
  }
  actual <- .content_digest(con, table, unname(m[["columns"]]), unname(m[["fhir_types"]]))
  if (!identical(actual, m[["content_sha256"]]))
    .abort_etl("checkpoint", "Managed table content does not match its checkpoint; refusing automatic repair.")
}

#' Read the committed manifest for a managed table
#' @param con Open RSQLite connection.
#' @param table Managed lowercase table name.
#' @return List, or NULL if the table has no committed fhiretl checkpoint.
#' @export
etl_checkpoint <- function(con, table) {
  .check_target(con, table)
  .safe(.read_checkpoint(con, table), "checkpoint", "Could not read checkpoint metadata.")
}

# Optional exact Git provenance from the installed package DESCRIPTION.
.fhirviews_revision <- function() {
  desc <- utils::packageDescription("fhirviews")
  sha <- desc[["RemoteSha"]]
  if (is.null(sha)) sha <- desc[["GithubSHA1"]]
  if (!is.character(sha) || length(sha) != 1L ||
      is.na(sha) || !grepl("^[0-9a-fA-F]{40}$", sha)) return(NULL)
  tolower(sha)
}

#' Load a complete local FHIR snapshot
#' @param files Ordered paths to local NDJSON or gzip NDJSON files.
#' @param view Portable SQL on FHIR ViewDefinition; each column must specify a primitive type.
#' @param con Open RSQLite connection not already in a transaction.
#' @param table Lowercase managed destination table.
#' @param batch_size Maximum physical input lines read per batch.
#' @param replace Logical; permit atomic replacement of a different, fhiretl-managed snapshot.
#' @return List with status (committed or unchanged) and manifest.
#' @export
etl_run <- function(files, view, con, table, batch_size = 10000L,
                    replace = FALSE) {
  .check_target(con, table)
  if (!is.numeric(batch_size) || length(batch_size) != 1L ||
      is.na(batch_size) || !is.finite(batch_size) || batch_size < 1 ||
      batch_size != floor(batch_size) || batch_size > .Machine$integer.max) {
    .abort_etl("input", "batch_size must be a positive integer.")
  }
  if (!is.logical(replace) || length(replace) != 1L || is.na(replace)) {
    .abort_etl("input", "replace must be TRUE or FALSE.")
  }
  paths <- .paths(files)
  hashes <- .identities(paths)
  v <- .safe(fhirviews::vista_leer(view), "schema", "Invalid ViewDefinition.")
  if (!is.character(v[["resource"]]) || length(v[["resource"]]) != 1L ||
      is.na(v[["resource"]]) || !v[["resource"]] %in% .r4_row_types())
    .abort_etl("schema", "View resource must be a known R4 row resource; special-payload or unknown types require explicit handling.")
  column_types <- .contract(v)
  view_json <- .safe(as.character(fhirviews::vista_json(v, bonito = FALSE)),
                     "schema", "Could not serialize ViewDefinition.")
  view_sha <- digest::digest(enc2utf8(view_json), algo = "sha256", serialize = FALSE)
  engine <- as.character(utils::packageVersion("fhirviews"))
  version <- as.character(utils::packageVersion("fhiretl"))
  adapter <- as.character(utils::packageVersion("RSQLite"))
  # Development installations can share a version number despite different
  # commits. Include recorded exact Git provenance when available; a released
  # build without Git metadata retains its original snapshot identity.
  revision <- .fhirviews_revision()
  identity_fields <- list(
    format = 1L, integrity_contract = "sqlite-typed-multiset-v1",
    input_contract = "ndjson-r4-literal-unique-utf8-v1", files = as.list(hashes), view_sha256 = view_sha,
    resource = v$resource, table = table, fhirviews = engine,
    fhiretl = version, sqlite_adapter = adapter,
    batch_size = as.integer(batch_size))
  if (!is.null(revision)) identity_fields$fhirviews_git_sha <- revision
  identity <- jsonlite::toJSON(identity_fields, auto_unbox = TRUE)
  run_id <- digest::digest(enc2utf8(as.character(identity)),
                           algo = "sha256", serialize = FALSE)

  # Check the immutable source before touching checkpoint state, even on replay.
  input_count <- .preflight(paths, batch_size)
  .safe(DBI::dbBegin(con), "transaction",
        "Could not begin a transaction; ensure the connection has no active transaction.")
  committed <- FALSE
  on.exit(if (!committed) try(DBI::dbRollback(con), silent = TRUE), add = TRUE)

  .safe(.state_init(con), "checkpoint", "Could not initialize checkpoint metadata.")
  previous <- .safe(.read_checkpoint(con, table), "checkpoint",
                    "Could not read checkpoint metadata.")
  if (!is.null(previous)) {
    .safe(.assert_active(con, table, previous), "checkpoint",
          "Could not verify the active managed table.")
    if (identical(previous$run_id, run_id)) {
      if (!identical(hashes, .identities(paths))) {
        .abort_etl("input", "An input file changed while checking its identity; retry with immutable inputs.")
      }
      .safe(DBI::dbCommit(con), "transaction", "Could not commit checkpoint lookup.")
      committed <- TRUE
      return(list(status = "unchanged", manifest = previous))
    }
    if (!replace) {
      .abort_etl("checkpoint", "A different managed snapshot exists; set replace = TRUE to replace it atomically.")
    }
  } else if (.exists(con, table)) {
    .abort_etl("checkpoint", "Destination exists without a fhiretl checkpoint; refusing to overwrite.")
  }
  if (.exists(con, .stage_table)) {
    .abort_etl("staging", "Reserved staging table already exists; refusing to overwrite.")
  }
  .safe(DBI::dbCreateTable(con, .stage_table, fields = .sql_types(column_types)),
        "staging", "Could not create typed staging table.")

  rows_written <- 0
  num_blocks <- 0L
  consume <- function(tab, block) {
    # Require the evaluator to return the exact schema even on empty batches.
    if (!identical(names(tab), names(column_types)) ||
        any(vapply(tab, is.list, logical(1)))) {
      .abort_etl("schema", "Batch columns do not match the scalar contract.", block)
    }
    if (nrow(tab) > 0L) {
      inserted <- .safe(DBI::dbAppendTable(con, .stage_table, tab),
                        "staging", "Could not append a batch; load rolled back.", block)
      if (!isTRUE(as.numeric(inserted) == nrow(tab))) {
        .abort_etl("staging", "Row count mismatch; load rolled back.", block)
      }
    }
    rows_written <<- rows_written + nrow(tab)
    num_blocks <<- block
    invisible(NULL)
  }
  totals <- tryCatch(
    fhirviews::vista_ejecutar_lotes(paths, v, consume,
                                   tamano_lote = batch_size, estricto = TRUE),
    error = function(e) {
      if (inherits(e, "fhiretl_error")) stop(e)
      block <- if (inherits(e, "fhirviews_error_lotes")) e$bloque else NULL
      .abort_etl("transform", "Input or strict ViewDefinition evaluation failed; load rolled back.", block)
    }
  )
  if (!isTRUE(as.numeric(totals$recursos) == input_count) ||
      !isTRUE(as.numeric(totals$filas) == rows_written) ||
      !isTRUE(as.numeric(.row_count(con, .stage_table)) == rows_written)) {
    .abort_etl("reconcile", "Input and staging row counts do not reconcile.")
  }
  if (!identical(hashes, .identities(paths))) {
    .abort_etl("input", "An input file changed during loading; load rolled back.")
  }

  content_sha <- .safe(.content_digest(con, .stage_table, names(column_types), unname(column_types)),
                       "reconcile", "Could not derive the typed staging content digest.")
  manifest <- list(format = 1L, integrity_contract = "sqlite-typed-multiset-v1",
                   input_contract = "ndjson-r4-literal-unique-utf8-v1",
                   content_sha256 = content_sha,
                   decimal_storage = "SQLite REAL (binary64; not exact)",
                   run_id = run_id, table = table,
                   resource = v$resource, source_sha256 = unname(hashes),
                   view_sha256 = view_sha, columns = names(column_types),
                   fhir_types = unname(column_types),
                   batch_size = as.integer(batch_size),
                   resources = as.numeric(totals$recursos),
                   rows = as.numeric(rows_written), blocks = as.integer(num_blocks),
                   fhirviews_version = engine, fhiretl_version = version,
                   sqlite_adapter_version = adapter,
                   committed_at_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  if (!is.null(revision)) manifest$fhirviews_git_sha <- revision
  # Publish data and checkpoint atomically. SQLite DDL is transactional.
  .safe({
    if (!is.null(previous)) DBI::dbRemoveTable(con, table)
    DBI::dbExecute(con, paste("ALTER TABLE", .quote(con, .stage_table),
                              "RENAME TO", .quote(con, table)))
    DBI::dbExecute(con, paste0("DELETE FROM ", .quote(con, .state_table),
                              " WHERE target = ?"), params = list(table))
    DBI::dbExecute(con, paste0("INSERT INTO ", .quote(con, .state_table),
                              " (target, run_id, manifest_json, format) VALUES (?, ?, ?, 1)"),
                   params = list(table, run_id, as.character(jsonlite::toJSON(
                     manifest, auto_unbox = TRUE, null = "null", digits = NA))))
    .assert_active(con, table, manifest)
    DBI::dbCommit(con)
  }, "publish", "Could not publish data and checkpoint; load rolled back.")
  committed <- TRUE
  list(status = "committed", manifest = manifest)
}
