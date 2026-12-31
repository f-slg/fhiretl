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
  # SQLite resolves unqualified names in temp before main. A temporary
  # object must never stand in for a table managed in the main database.
  shadow <- .safe(DBI::dbGetQuery(con, paste(
    "SELECT 1 FROM sqlite_temp_master WHERE type IN ('table', 'view')",
    "AND name COLLATE NOCASE IN (?, ?, ?) LIMIT 1"),
    params = list(table, .state_table, .stage_table)),
    "input", "Could not inspect temporary SQLite objects.")
  if (nrow(shadow)) {
    .abort_etl("input", "A temporary SQLite object shadows a managed or reserved name.")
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

.session_zone <- function() {
  # Sys.timezone() remembers its first answer, so TZ goes first.
  zone <- Sys.getenv("TZ")
  if (nzchar(zone)) return(zone)
  zone <- Sys.timezone()
  if (is.null(zone) || is.na(zone)) format(Sys.time(), "%z") else zone
}

.identities <- function(paths) {
  .safe(vapply(paths, function(p) digest::digest(file = p, algo = "sha256"),
               character(1), USE.NAMES = FALSE),
        "input", "Could not hash a local input file.")
}

# Explicitly scoped joins require the server-aware batch API. The package
# version alone cannot distinguish development branches with different APIs.
.reference_scope <- function(server, evaluator) {
  if (is.null(server)) return(NULL)
  if (!"servidor" %in% names(formals(evaluator))) {
    .abort_etl("input", "The installed fhirviews cannot scope references. Install a version with server support.")
  }
  if (!is.character(server) || !length(server) || anyNA(server) ||
      any(!grepl("^https?://[^/?#@[:space:][:cntrl:]]+(/[^?#[:space:][:cntrl:]]*)?$",
                 server, ignore.case = TRUE)) || any(grepl("\\", server, fixed = TRUE))) {
    .abort_etl("input", "Supply one or more HTTP(S) base URLs for the same FHIR server.")
  }
  # Match fhirviews normalization without exposing addresses in the checkpoint.
  bases <- sub("/+$", "", enc2utf8(unname(server)))
  bases <- sub("^([^:]+://[^/]+)", "\\L\\1", bases, perl = TRUE)
  sort(unique(bases), method = "radix")
}

# Contract is independent of later batch composition. Only flat scalar
# primitives are persisted. The evaluator owns FHIR semantics.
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
  txt <- x$manifest_json[[1L]]
  if (!is.character(txt) || is.na(txt) || !startsWith(trimws(txt), "{")) {
    .abort_etl("checkpoint", "Checkpoint must contain literal JSON object text.")
  }
  m <- jsonlite::parse_json(txt, simplifyVector = TRUE)
  if (!is.list(m) || !identical(m$run_id, x$run_id[[1L]]) ||
      !identical(m$table, table) || !is.numeric(m$rows) ||
      length(m$rows) != 1L || is.na(m$rows) || !is.finite(m$rows) ||
      m$rows < 0 || m$rows != floor(m$rows) ||
      !is.character(m$columns) || !length(m$columns) || anyNA(m$columns) ||
      anyDuplicated(tolower(m$columns)) || !is.character(m$fhir_types) ||
      length(m$fhir_types) != length(m$columns) || anyNA(m$fhir_types)) {
    .abort_etl("checkpoint", "Checkpoint contents are incompatible.")
  }
  m
}

# Development builds of fhirviews can share a version number. Record the
# commit when the installation has it; released builds have none.
.fhirviews_revision <- function() {
  desc <- utils::packageDescription("fhirviews")
  sha <- desc[["RemoteSha"]]
  if (is.null(sha)) sha <- desc[["GithubSHA1"]]
  if (!is.character(sha) || length(sha) != 1L ||
      is.na(sha) || !grepl("^[0-9a-fA-F]{40}$", sha)) return(NULL)
  tolower(sha)
}

.row_count <- function(con, name) {
  DBI::dbGetQuery(con, paste0("SELECT COUNT(*) AS n FROM ", .quote(con, name)))$n[[1L]]
}

# SHA-256 of the stored rows in storage order, read in blocks. Each value keeps
# its SQLite type, so NULL, "" and 1 / '1' differ. Text goes as hex and reals as
# their 8 bytes: SQLite prints reals differently from one version to another.
.content_sha <- function(con, name, sql_types) {
  exprs <- unlist(lapply(names(sql_types), function(column) {
    x <- .quote(con, column)
    c(paste0("CASE typeof(", x, ") WHEN 'null' THEN 'N' WHEN 'integer' THEN 'I' || ", x,
             " WHEN 'real' THEN 'R' WHEN 'text' THEN 'T' || hex(CAST(", x, " AS BLOB))",
             " ELSE 'B' || hex(", x, ") END"),
      # A TEXT column never stores a real.
      if (sql_types[[column]] != "TEXT") {
        paste0("CASE typeof(", x, ") WHEN 'real' THEN ", x, " ELSE 0.0 END")
      })
  }))
  # NOT INDEXED alone does not guarantee order. SQLite can reverse
  # unordered scans. Use an unshadowed alias for the physical row id.
  aliases <- setdiff(c("_rowid_", "rowid", "oid"), tolower(names(sql_types)))
  if (!length(aliases)) .abort_etl("schema", "No unambiguous SQLite row identifier.")
  rows <- DBI::dbSendQuery(con, paste0(
    "SELECT ", paste0(exprs, " AS c", seq_along(exprs), collapse = ", "),
    " FROM ", .quote(con, name), " NOT INDEXED ORDER BY ", aliases[[1L]]))
  on.exit(DBI::dbClearResult(rows))
  sha <- digest::digest(paste(names(sql_types), collapse = "\n"),
                        algo = "sha256", serialize = FALSE)
  repeat {
    # The block size is part of the hash: do not change it.
    block <- DBI::dbFetch(rows, n = 1000L)
    if (!nrow(block)) return(sha)
    for (x in block) {
      bytes <- if (is.double(x)) writeBin(x, raw(), endian = "little") else
        charToRaw(paste(x, collapse = "\n"))
      sha <- digest::digest(c(charToRaw(sha), bytes), algo = "sha256", serialize = FALSE)
    }
  }
}

.assert_active <- function(con, table, m) {
  schema <- DBI::dbGetQuery(con, paste(
    "SELECT name, type, hidden FROM pragma_table_xinfo(?, 'main')",
    "WHERE EXISTS (SELECT 1 FROM main.sqlite_master",
    "WHERE type = 'table' AND name = ? COLLATE NOCASE) ORDER BY cid"),
    params = list(table, table))
  if (any(schema$hidden != 0) || !identical(schema$name, unname(m$columns)) ||
      !identical(toupper(schema$type), unname(.sql_types(m$fhir_types))) ||
      !isTRUE(as.numeric(.row_count(con, table)) == m$rows)) {
    .abort_etl("checkpoint", "Managed table is missing or does not match its checkpoint; refusing automatic repair.")
  }
}

# Replacing a table requires a DROP. With foreign_keys enabled this can
# delete rows in a different table via ON DELETE CASCADE. With it disabled
# it can leave dangling references. The old checkpoint is also deleted
# during replacement, so both names need the same protection.
.assert_replaceable <- function(con, table) {
  dependent <- DBI::dbGetQuery(con, paste(
    "SELECT 1 FROM main.sqlite_master AS s",
    "JOIN pragma_foreign_key_list(s.name, 'main') AS fk",
    "WHERE s.type = 'table' AND fk.\"table\" COLLATE NOCASE IN (?, ?) LIMIT 1"),
    params = list(table, .state_table))
  if (nrow(dependent)) {
    .abort_etl("checkpoint", "Cannot replace a table referenced by a foreign key.")
  }
}

# SQLite can rename a new table under an old view even when the new
# columns no longer satisfy the view. Compile, but never run, each view.
# An unrelated view which was already broken must not block replacement.
.view_compiles <- function(con, name) {
  tryCatch({
    DBI::dbGetQuery(con, paste("EXPLAIN SELECT * FROM", name, "LIMIT 0"))
    TRUE
  }, error = function(e) FALSE)
}

.working_views <- function(con) {
  views <- DBI::dbGetQuery(con, paste(
    "SELECT 'main' AS db, name FROM main.sqlite_master WHERE type = 'view'",
    "UNION ALL SELECT 'temp', name FROM sqlite_temp_master WHERE type = 'view'"))
  if (!nrow(views)) return(character())
  names <- paste0(views$db, ".", .quote(con, views$name))
  names[vapply(names, function(x) .view_compiles(con, x), logical(1))]
}

.assert_content <- function(con, table, m) {
  types <- .sql_types(stats::setNames(m$fhir_types, m$columns))
  if (!identical(.content_sha(con, table, types), m$content_sha256)) {
    .abort_etl("checkpoint", "Managed table content was changed after it was loaded; refusing to continue.")
  }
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

#' Load a complete local FHIR snapshot
#' @param files Ordered paths to local NDJSON or gzip NDJSON files.
#' @param view Portable SQL on FHIR ViewDefinition; each column must specify a primitive type.
#' @param con Open RSQLite connection not already in a transaction.
#' @param table Lowercase managed destination table.
#' @param batch_size Maximum physical input lines read per batch.
#' @param replace Logical; permit atomic replacement of a different, fhiretl-managed snapshot.
#' @param server Optional HTTP(S) base URL or aliases of one source server.
#' @return List with status (committed or unchanged) and manifest.
#' @export
etl_run <- function(files, view, con, table, batch_size = 10000L,
                    replace = FALSE, server = NULL) {
  .check_target(con, table)
  if (!is.numeric(batch_size) || length(batch_size) != 1L ||
      is.na(batch_size) || !is.finite(batch_size) || batch_size < 1 ||
      batch_size != floor(batch_size) || batch_size > .Machine$integer.max) {
    .abort_etl("input", "batch_size must be a positive integer.")
  }
  if (!is.logical(replace) || length(replace) != 1L || is.na(replace)) {
    .abort_etl("input", "replace must be TRUE or FALSE.")
  }
  evaluator <- fhirviews::vista_ejecutar_lotes
  scope <- .reference_scope(server, evaluator)
  scope_sha <- if (!is.null(scope)) {
    digest::digest(paste(scope, collapse = "\n"), algo = "sha256", serialize = FALSE)
  }
  paths <- .paths(files)
  hashes <- .identities(paths)
  v <- .safe(fhirviews::vista_leer(view), "schema", "Invalid ViewDefinition.")
  if (!is.character(v[["resource"]]) || length(v[["resource"]]) != 1L ||
      !v[["resource"]] %in% .r4_row_types()) {
    .abort_etl("schema", "The view must name a known R4 row resource type.")
  }
  column_types <- .contract(v)
  view_json <- .safe(as.character(fhirviews::vista_json(v, bonito = FALSE)),
                     "schema", "Could not serialize ViewDefinition.")
  view_sha <- digest::digest(enc2utf8(view_json), algo = "sha256", serialize = FALSE)
  engine <- as.character(utils::packageVersion("fhirviews"))
  # Different development commits may share a version and formals but
  # implement different key resolution in the JavaScript evaluator.
  js <- system.file("js", "fhirviews.js", package = "fhirviews")
  js_sha <- if (nzchar(js)) {
    .safe(digest::digest(file = js, algo = "sha256"), "input",
          "Could not identify the installed reference evaluator.")
  }
  version <- as.character(utils::packageVersion("fhiretl"))
  adapter <- as.character(utils::packageVersion("RSQLite"))
  zone <- .session_zone()
  # Never reuse a snapshot accepted by the old, permissive input reader.
  input_policy <- "ndjson-v3"
  revision <- .fhirviews_revision()
  identity <- jsonlite::toJSON(list(
    input_policy = input_policy, reference_server_sha256 = scope_sha,
    server_aware = "servidor" %in% names(formals(evaluator)),
    format = 1L, files = as.list(hashes), view_sha256 = view_sha,
    resource = v$resource, table = table, fhirviews = engine,
    evaluator_js_sha256 = js_sha, fhirviews_git_sha = revision, fhiretl = version, sqlite_adapter = adapter,
    batch_size = as.integer(batch_size),
    # Dates without a zone are compared in the zone of the session.
    timezone = zone), auto_unbox = TRUE, null = "null")
  run_id <- digest::digest(enc2utf8(as.character(identity)),
                           algo = "sha256", serialize = FALSE)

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
    if (!is.null(previous$content_sha256)) {
      .safe(.assert_content(con, table, previous), "checkpoint",
            "Could not verify the content of the active managed table.")
    } else if (!replace) {
      .abort_etl("checkpoint", "This checkpoint has no content hash, so the table cannot be verified; set replace = TRUE to load it again.")
    }
    if (identical(previous$run_id, run_id) && !is.null(previous$content_sha256)) {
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
    .safe(.assert_replaceable(con, table), "checkpoint",
          "Could not verify foreign key dependencies.")
  } else if (.exists(con, table)) {
    .abort_etl("checkpoint", "Destination exists without a fhiretl checkpoint; refusing to overwrite.")
  }
  if (.exists(con, .stage_table)) {
    .abort_etl("staging", "Reserved staging table already exists; refusing to overwrite.")
  }
  input_count <- .preflight(paths)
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
  args <- list(paths, v, consume, tamano_lote = batch_size, estricto = TRUE)
  if (!is.null(scope)) args$servidor <- scope
  external <- FALSE
  totals <- tryCatch(
    withCallingHandlers(do.call(evaluator, args),
      fhirviews_aviso_servidores = function(w) {
        if (is.null(scope)) {
          .abort_etl("transform", "References span multiple servers. Set server to the source base URL before joining keys.")
        }
        external <<- TRUE
        invokeRestart("muffleWarning")
      }),
    error = function(e) {
      if (inherits(e, "fhiretl_error")) stop(e)
      block <- if (inherits(e, "fhirviews_error_lotes")) e$bloque else NULL
      .abort_etl("transform", "Input or strict ViewDefinition evaluation failed; load rolled back.", block)
    }
  )
  if (external) {
    warning("References to other servers have no local key.", call. = FALSE)
  }
  if (!isTRUE(as.numeric(totals$recursos) == input_count) ||
      !isTRUE(as.numeric(totals$filas) == rows_written) ||
      !isTRUE(as.numeric(.row_count(con, .stage_table)) == rows_written)) {
    .abort_etl("reconcile", "Input and staging row counts do not reconcile.")
  }
  if (!identical(hashes, .identities(paths))) {
    .abort_etl("input", "An input file changed during loading; load rolled back.")
  }

  content_sha <- .safe(.content_sha(con, .stage_table, .sql_types(column_types)),
                       "reconcile", "Could not hash the staged rows.")

  manifest <- list(format = 1L, run_id = run_id, table = table,
                   input_policy = input_policy, timezone = zone,
                   server_aware = "servidor" %in% names(formals(evaluator)),
                   reference_server_sha256 = scope_sha,
                   resource = v$resource, source_sha256 = unname(hashes),
                   view_sha256 = view_sha, columns = names(column_types),
                   fhir_types = unname(column_types),
                   batch_size = as.integer(batch_size),
                   resources = as.numeric(totals$recursos),
                   rows = as.numeric(rows_written),
                   content_sha256 = content_sha,
                   decimal_storage = "SQLite REAL (binary64; not exact)",
                   blocks = as.integer(num_blocks),
                   fhirviews_version = engine, evaluator_js_sha256 = js_sha,
                   fhirviews_git_sha = revision,
                   fhiretl_version = version,
                   sqlite_adapter_version = adapter,
                   committed_at_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  legacy <- .safe(DBI::dbGetQuery(con, "PRAGMA legacy_alter_table")[[1L]],
                  "publish", "Could not read a connection setting.")
  on.exit(try(DBI::dbExecute(con, paste("PRAGMA legacy_alter_table =", legacy)),
              silent = TRUE), add = TRUE)
  # Publish data and checkpoint atomically. SQLite DDL is transactional.
  .safe({
    views <- if (!is.null(previous) &&
                 !identical(previous$columns, manifest$columns)) .working_views(con)
    # Otherwise RENAME fails while a user's SQL view names the dropped table.
    DBI::dbExecute(con, "PRAGMA legacy_alter_table = ON")
    if (!is.null(previous)) DBI::dbRemoveTable(con, table)
    DBI::dbExecute(con, paste("ALTER TABLE", .quote(con, .stage_table),
                              "RENAME TO", .quote(con, table)))
    for (name in views) {
      if (!.view_compiles(con, name)) {
        .abort_etl("publish", "Replacement would invalidate an existing SQL view.")
      }
    }
    DBI::dbExecute(con, paste0("DELETE FROM ", .quote(con, .state_table),
                              " WHERE target = ?"), params = list(table))
    encoded <- as.character(jsonlite::toJSON(manifest, auto_unbox = TRUE,
                                             null = "null", digits = NA))
    DBI::dbExecute(con, paste0("INSERT INTO ", .quote(con, .state_table),
                              " (target, run_id, manifest_json, format) VALUES (?, ?, ?, 1)"),
                   params = list(table, run_id, encoded))
    # A trigger can silently ignore an insert or discard its result.
    stored <- DBI::dbGetQuery(con, paste0("SELECT manifest_json FROM ", .quote(con, .state_table),
                              " WHERE target = ? AND run_id = ? AND format = 1"),
                              params = list(table, run_id))
    if (!identical(stored$manifest_json, encoded)) {
      .abort_etl("publish", "Checkpoint was not stored as expected.")
    }
    .assert_active(con, table, manifest)
    DBI::dbCommit(con)
  }, "publish", "Could not publish data and checkpoint; load rolled back.")
  committed <- TRUE
  list(status = "committed", manifest = manifest)
}
