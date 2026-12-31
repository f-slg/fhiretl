# Embedded H2 + RJDBC characterization (opt-in CI only, synthetic data).
# The native cursor is a characterization broker; the explicit guarded h2-rjdbc strategy below is the tested adapter.
main <- function() {
  stopifnot(identical(Sys.getenv("FHIRETL_H2_TEST"), "1"))
  jar <- Sys.getenv("H2_JAR")
  expected <- Sys.getenv("H2_EXPECTED_SHA")
  stopifnot(file.exists(jar), grepl("^[0-9a-f]{64}$", expected),
    identical(digest::digest(file = jar, algo = "sha256", serialize = FALSE), expected))
  stopifnot(identical(utils::packageDescription("RJDBC")$Version, "0.2-10"),
    identical(utils::packageDescription("rJava")$Version, "1.0-18"),
    identical(utils::packageDescription("DBI")$Version, "1.4.0"))
  pins <- c(fhirviews = "672ada20e29a878cd34ea05a5efcc4d6674c1f09",
            fhirbuild = "aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3")
  for (p in names(pins)) stopifnot(identical(utils::packageDescription(p)$RemoteSha, pins[[p]]))
  stopifnot(identical(utils::packageDescription("fhircore")$RemoteSha, "05c2a73b8d82678a2fbaabf9ca66baee63d4e351"))
  drv <- RJDBC::JDBC("org.h2.Driver", classPath = jar, identifier.quote = '"')
  con <- DBI::dbConnect(drv, "jdbc:h2:mem:synthetic_fhiretl", "sa", "")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  release <- DBI::dbGetQuery(con, 'SELECT H2VERSION() AS "version"')
  stopifnot(grepl("^2\\.5\\.252", release$version[[1L]]))
  java <- rJava::.jcall("java/lang/System", "S", "getProperty", "java.runtime.version")
  cat("H2 engine:", release$version[[1L]], "RJDBC 0.2-10; rJava 1.0-18; DBI 1.4.0; Java", java, "jar SHA-256", expected, "\n")
  # All fixtures are static synthetic values; never connect to institutional data.
  RJDBC::dbSendUpdate(con, "CREATE TABLE SYNTHETIC (ID VARCHAR(32), QTY DECIMAL(30,10), BIG BIGINT, PAYLOAD VARCHAR(512))")
  RJDBC::dbSendUpdate(con, "INSERT INTO SYNTHETIC VALUES ('demo-p1', 12345678901234567890.1234567890, 9223372036854775807, 'short'), ('demo-p2', -1234567890123456789.0000000001, -9223372036854775808, 'short'), ('demo-p3', 0.1000000000, 1, REPEAT('x', 256))")
  query <- 'SELECT ID AS "id", CAST(QTY AS VARCHAR(128)) AS "quantity_text", CAST(BIG AS VARCHAR(128)) AS "bigint_text", PAYLOAD AS "payload" FROM SYNTHETIC WHERE ID >= ? AND ID <= ? ORDER BY ID'
  params <- list("demo-p1", "demo-p2")
  native_rows <- function(sql, parameters, batch_size = 1L, max_rows = 2L,
                          max_field_bytes = 128L, max_total_bytes = 1024L) {
    stopifnot(batch_size >= 1L, max_rows >= 1L, max_field_bytes >= 1L,
              max_total_bytes >= 1L, is.list(parameters), length(parameters) > 0L,
              all(vapply(parameters, function(x) is.character(x) && length(x) == 1L && !is.na(x), logical(1))))
    # RJDBC binds during dbSendQuery via list=; never interpolate values.
    rs <- DBI::dbSendQuery(con, sql, list = parameters)
    on.exit(DBI::dbClearResult(rs), add = TRUE)
    rows <- list(); total <- 0L; payload_bytes <- 0
    repeat {
      n <- as.integer(min(batch_size, max_rows - total + 1))
      part <- DBI::fetch(rs, n = n, block = 1L, use.label = TRUE)
      stopifnot(is.data.frame(part), nrow(part) <= n)
      if (!nrow(part)) break
      if (total + nrow(part) > max_rows) stop("native row bound exceeded")
      if (!all(vapply(part, is.character, logical(1)))) stop("native text contract violated")
      lens <- unlist(lapply(part, function(x) nchar(x[!is.na(x)], type = "bytes")), use.names = FALSE)
      if (any(lens > max_field_bytes)) stop("native field byte bound exceeded")
      payload_bytes <- payload_bytes + sum(lens)
      if (payload_bytes > max_total_bytes) stop("native total byte bound exceeded")
      rows[[length(rows) + 1L]] <- part
      total <- total + nrow(part)
    }
    if (!length(rows)) return(list(rows = data.frame(), bytes = 0))
    list(rows = do.call(rbind, rows), bytes = payload_bytes)
  }
  result <- native_rows(query, params)
  rows <- result$rows
  stopifnot(nrow(rows) == 2L, identical(rows$id, c("demo-p1","demo-p2")),
            identical(rows$quantity_text, c("12345678901234567890.1234567890","-1234567890123456789.0000000001")),
            identical(rows$bigint_text, c("9223372036854775807","-9223372036854775808")))
  literal <- native_rows('SELECT ID AS "id" FROM SYNTHETIC WHERE ID = ?', list("demo-p1' OR '1'='1"))
  stopifnot(nrow(literal$rows) == 0L)
  fails_with <- function(expr, msg) tryCatch({ force(expr); FALSE },
    error = function(e) grepl(msg, conditionMessage(e), fixed = TRUE))
  stopifnot(fails_with(native_rows(query, params, max_rows = 1L), "native row bound exceeded"),
    fails_with(native_rows(query, list("demo-p3","demo-p3"), max_field_bytes = 32L), "native field byte bound exceeded"),
    fails_with(native_rows(query, params, max_total_bytes = 10L), "native total byte bound exceeded"))
  cat("NATIVE PASS: prepared filter, exact DECIMAL/BIGINT text, literal parameter isolation, two rows,", result$bytes,
      "payload bytes, row/field/total bounds rejected as expected.\n")
  # Probe modern DBI method sequence separately from the RJDBC-native path.
  probe <- function(name, expr) {
    tryCatch({
      v <- force(expr); cat("DBI PROBE", name, "returned", if (is.logical(v)) paste(v, collapse = ",") else class(v)[[1L]], "\n"); list(ok = TRUE, value = v)
    }, error = function(e) {
      cat("DBI PROBE", name, "ERROR", class(e)[[1L]], conditionMessage(e), "\n"); list(ok = FALSE)
    })
  }
  probe("dbIsValid", DBI::dbIsValid(con))
  probe_unbound <- function() {
    rs <- probe("dbSendQuery_without_bind", DBI::dbSendQuery(con, query))
    if (rs$ok) {
      on.exit(try(DBI::dbClearResult(rs$value), silent = TRUE), add = TRUE)
      probe("dbBind_after_send", DBI::dbBind(rs$value, params))
    }
  }
  probe_unbound()
  probe_fetch <- function() {
    rs <- DBI::dbSendQuery(con, query, list = params)
    on.exit(DBI::dbClearResult(rs), add = TRUE)
    probe("dbFetch", DBI::dbFetch(rs, n = 1L))
    probe("dbHasCompleted", DBI::dbHasCompleted(rs))
  }
  probe_fetch()
  # Direct fhiretl path is characterized, not represented as compatible by fiat.
  callbacks <- 0L
  direct <- probe("fhiretl_etl_stream_dbi", fhiretl::etl_stream_dbi(con, query,
    params = params, batch_size = 1L, max_rows = 2L, dry_run = FALSE,
    callback = function(d, i) callbacks <<- callbacks + nrow(d)))
  mapping <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
  direct_preview <- probe("fhiretl_etl_preview_fhir", fhiretl::etl_preview_fhir(
    con, query, mapping, params = params, batch_size = 1L, max_rows = 2L,
    dry_run = FALSE, include_bundle = TRUE, target_fhir_version = "4.0.1",
    expected_engine_shas = pins))
  if (direct$ok && direct_preview$ok) {
    stopifnot(callbacks == 2L, direct$value$rows == 2L,
      identical(direct_preview$value$status, "offline-preview"),
      direct_preview$value$manifest$resources == 2L,
      fails_with(fhiretl::etl_preview_fhir(con, query, mapping, params = params,
        max_rows = 1L, dry_run = FALSE, expected_engine_shas = pins), "row limit"),
      fails_with(fhiretl::etl_preview_fhir(con, query, mapping, params = list("demo-p3","demo-p3"),
        byte_limits = c(field = 32, document = 512, batch = 512, total = 1024),
        dry_run = FALSE, expected_engine_shas = pins), "field byte limit"))
    cat("DIRECT FHIRETL PASS: exact two bounded rows and offline R4 preview.\n")
  } else {
    cat("DIRECT FHIRETL NOT VERIFIED: modern DBI sequence incompatible; delivered stream callbacks:", callbacks, "\n")
  }
  stopifnot(!direct$ok, !direct_preview$ok, callbacks == 0L)
  # Explicit optional prepare-at-send strategy; default DBI path remains unchanged.
  plan <- fhiretl::etl_stream_dbi(con, "SELECT ID FROM NO_SUCH_TABLE WHERE ID = ?",
    params = list("demo-p1"), strategy = "h2-rjdbc")
  stopifnot(identical(plan$status, "dry-run"),
    identical(plan$source_binding$strategy, "h2-rjdbc-prepare-at-send"),
    identical(plan$source_binding$backend, "embedded-H2-memory"),
    plan$parameter_count == 1L,
    !any(grepl("jdbc:h2|demo-p1|NO_SUCH_TABLE", unlist(plan))))
  chunks <- list()
  stream <- fhiretl::etl_stream_dbi(con, query, params = params,
    callback = function(d, i) chunks[[i]] <<- d, batch_size = 1L, max_rows = 2L,
    dry_run = FALSE, strategy = "h2-rjdbc")
  streamed <- do.call(rbind, chunks)
  stopifnot(identical(stream$status, "read"), stream$rows == 2L, stream$batches == 2L,
    identical(streamed$id, rows$id), identical(streamed$quantity_text, rows$quantity_text),
    identical(streamed$bigint_text, rows$bigint_text), identical(stream$source_binding, plan$source_binding))
  literal <- fhiretl::etl_stream_dbi(con, 'SELECT ID AS "id" FROM SYNTHETIC WHERE ID = ?',
    params = list("demo-p1' OR '1'='1"), callback = function(d, i) stop("literal matched"),
    dry_run = FALSE, strategy = "h2-rjdbc")
  stopifnot(literal$rows == 0L)
  stopifnot(fails_with(fhiretl::etl_stream_dbi(con, query, params = params,
    callback = function(d, i) NULL, max_rows = 1L, dry_run = FALSE, strategy = "h2-rjdbc"), "row limit"),
    fails_with(fhiretl::etl_stream_dbi(con, query, params = params,
      callback = function(d, i) stop("synthetic callback failure"), dry_run = FALSE, strategy = "h2-rjdbc"), "consumer failed"),
    fails_with(fhiretl::etl_stream_dbi(con, query, params = list(1), strategy = "h2-rjdbc"), "scalar text"),
    fails_with(fhiretl::etl_stream_dbi(con, query, params = params, strategy = "jdbc"), "explicit"),
    fails_with(fhiretl::etl_stream_dbi(con, 'SELECT CAST(QTY AS DOUBLE PRECISION) AS "quantity" FROM SYNTHETIC WHERE ID = ?',
      params = list("demo-p1"), callback = function(d,i) NULL, dry_run = FALSE, strategy = "h2-rjdbc"),
      "explicit character projections"))
  raw_decimal <- DBI::dbGetQuery(con, 'SELECT QTY AS "quantity" FROM SYNTHETIC WHERE ID = ?', list = list("demo-p1"))
  cat("Raw H2 DECIMAL driver storage:", typeof(raw_decimal$quantity),
      "; exact lexical preservation assertion uses explicit SQL text casts only.\n")
  # Result cleanup after a row cap/callback failure must permit a fresh query.
  recover <- fhiretl::etl_stream_dbi(con, query, params = params,
    callback = function(d, i) NULL, dry_run = FALSE, strategy = "h2-rjdbc")
  stopifnot(recover$rows == 2L)
  p <- fhiretl::etl_preview_fhir(con, query, mapping, params = params,
    batch_size = 1L, max_rows = 2L, dry_run = FALSE, include_bundle = TRUE,
    expected_engine_shas = pins, target_fhir_version = "4.0.1", strategy = "h2-rjdbc")
  repeat_preview <- fhiretl::etl_preview_fhir(con, query, mapping, params = params,
    batch_size = 2L, max_rows = 2L, dry_run = FALSE, previous = p$manifest,
    expected_engine_shas = pins, target_fhir_version = "4.0.1", strategy = "h2-rjdbc")
  stopifnot(identical(p$status, "offline-preview"), p$manifest$source_rows == 2L,
    p$manifest$resources == 2L, p$source_payload_bytes == result$bytes,
    identical(p$manifest$source_binding, stream$source_binding),
    identical(repeat_preview$reconciliation, "identical"))
  parsed <- jsonlite::parse_json(p$bundle_json, simplifyVector = FALSE)
  stopifnot(identical(parsed$type, "collection"), setequal(vapply(parsed$entry, function(x) x$resource$id, character(1)), rows$id))
  stopifnot(fails_with(fhiretl::etl_preview_fhir(con, query, mapping, params = params,
      max_rows = 1L, dry_run = FALSE, expected_engine_shas = pins, strategy = "h2-rjdbc"), "row limit"),
    fails_with(fhiretl::etl_preview_fhir(con, query, mapping, params = list("demo-p3","demo-p3"),
      byte_limits = c(field = 32, document = 512, batch = 512, total = 1024),
      dry_run = FALSE, expected_engine_shas = pins, strategy = "h2-rjdbc"), "field byte limit"),
    fails_with(fhiretl::etl_preview_fhir(con, query, mapping, params = params,
      byte_limits = c(field = 128, document = 128, batch = 128, total = 10),
      dry_run = FALSE, expected_engine_shas = pins, strategy = "h2-rjdbc"), "total byte limit"))
  changed <- p$manifest; changed$source_binding$strategy <- "invalid"
  stopifnot(fails_with(fhiretl::etl_preview_fhir(con, query, mapping, params = params,
    dry_run = FALSE, previous = changed, strategy = "h2-rjdbc"), "source binding strategy"))
  cat("OPTIONAL H2 ADAPTER PASS: prepared stream 2 rows, exact decimal/BIGINT text, literal zero rows, guarded dry-run/pin metadata, row/byte overflow and cleanup, offline 2-patient preview and identical replay.\n")
  # Regression for the default generic SQLite strategy and explicit H2 class guard.
  sqlite <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(sqlite), add = TRUE)
  DBI::dbWriteTable(sqlite, "fixture", data.frame(id = c("demo-p1","demo-p2")))
  q <- "SELECT id FROM fixture WHERE id >= ? ORDER BY id"
  stable <- fhiretl::etl_preview_fhir(sqlite, q, mapping, params = list("demo-p1"),
    dry_run = FALSE, expected_engine_shas = pins)
  stopifnot(stable$manifest$resources == 2L, is.null(stable$manifest$source_binding),
    fails_with(fhiretl::etl_stream_dbi(sqlite, q, params = list("demo-p1"), strategy = "h2-rjdbc"), "tested RJDBC"))
  cat("DEFAULT SQLITE REGRESSION PASS; unrelated DBI class rejected by explicit H2 strategy.\n")
  # Isolated source broker proof only, not an fhiretl adapter API. The bounded
  # materialized rows feed the fhirbuild graph directly with caller mapping.
  graph <- fhirbuild::build_graph(list(h2_synthetic = fhirbuild::build_source(rows, mapping)))
  ids <- fhirbuild::build_manifest(graph)$resources$key
  bundle <- jsonlite::parse_json(fhirbuild::build_bundle_json(graph, "collection",
    base_url = "https://example.invalid/fhir"), simplifyVector = FALSE)
  stopifnot(setequal(ids, c("Patient/demo-p1","Patient/demo-p2")),
    identical(bundle$type, "collection"), length(bundle$entry) == 2L)
  cat("BROKER PROTOTYPE PASS: 2 bounded synthetic H2 rows -> 2 R4 Patient resources in offline collection; not direct fhiretl support or server transfer.\n")
}
main()
