# Community MySQL only, isolated disposable CI service.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_MYSQL_TEST") == "1", Sys.getenv("GITHUB_ACTIONS") == "true")
con <- DBI::dbConnect(RMariaDB::MariaDB(), host = "127.0.0.1", port = 3306L,
                      user = "fixture", password = "synthetic-only", dbname = "fixture")
tryCatch({
  server <- DBI::dbGetQuery(con, "SELECT VERSION() AS version")$version
  stopifnot(startsWith(server, "8.4.5"), !grepl("MariaDB", server, fixed = TRUE))
  DBI::dbExecute(con, "SET time_zone = '+00:00'")
  DBI::dbExecute(con, paste(
    "CREATE TABLE fictional (id VARCHAR(20) PRIMARY KEY, big BIGINT UNSIGNED,",
    "large_decimal DECIMAL(22,2), weight DECIMAL(8,2), event_time TIMESTAMP(3))"))
  DBI::dbExecute(con, paste(
    "INSERT INTO fictional VALUES",
    "('demo-o0', 1, 1.00, 1.00, '2026-01-15 09:00:00.000'),",
    "('demo-o1', 9007199254740993, 9007199254740993.01, 72.00, '2026-01-15 09:30:00.123'),",
    "('demo-o2', 18446744073709551615, 9007199254740995.02, 73.20, '2026-01-15 09:31:00.456')"))
  DBI::dbExecute(con, "START TRANSACTION READ ONLY")
  # Explicit SQL-side casts preserve precision; TIMESTAMP is read in the
  # explicitly configured UTC session and formatted with a fixed millisecond scale.
  query <- paste0(
    "SELECT id, CAST(big AS CHAR) AS big, CAST(large_decimal AS CHAR) AS large_decimal, ",
    "CAST(weight AS CHAR) AS weight, CONCAT(DATE_FORMAT(event_time, '%Y-%m-%dT%H:%i:%s.'), ",
    "LEFT(DATE_FORMAT(event_time, '%f'), 3), 'Z') AS time_utc ",
    "FROM fictional WHERE id >= ? ORDER BY id")
  seen <- list()
  read <- etl_stream_dbi(con, query, params = list("demo-o1"), batch_size = 1L,
    max_rows = 2L, dry_run = FALSE,
    callback = function(x, n) seen[[n]] <<- x)
  stopifnot(read$rows == 2L, read$batches == 2L,
    identical(seen[[1L]]$big, "9007199254740993"),
    identical(seen[[2L]]$big, "18446744073709551615"),
    identical(seen[[1L]]$large_decimal, "9007199254740993.01"),
    identical(seen[[2L]]$large_decimal, "9007199254740995.02"),
    identical(seen[[1L]]$weight, "72.00"),
    identical(seen[[2L]]$weight, "73.20"),
    identical(seen[[1L]]$time_utc, "2026-01-15T09:30:00.123Z"),
    identical(seen[[2L]]$time_utc, "2026-01-15T09:31:00.456Z"))
  m <- fhirbuild::build_mapping("Observation",
     fields = c(id = "id", "valueQuantity.value" = "weight", effectiveDateTime = "time_utc"),
     constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
                      "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
  pins <- c(fhirviews = Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),
            fhirbuild = Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
  a <- etl_preview_fhir(con, query, m, params = list("demo-o1"), batch_size = 1L,
       max_rows = 2L, dry_run = FALSE, expected_engine_shas = pins, include_bundle = TRUE)
  stopifnot(a$manifest$resources == 2L, a$manifest$source_rows == 2L,
            a$manifest$target_fhir_version == "4.0.1", a$batches == 2L,
            grepl("72.00", a$bundle_json, fixed = TRUE),
            grepl("73.20", a$bundle_json, fixed = TRUE),
            grepl("2026-01-15T09:30:00.123Z", a$bundle_json, fixed = TRUE),
            grepl("2026-01-15T09:31:00.456Z", a$bundle_json, fixed = TRUE),
            !grepl("demo-o0", a$bundle_json, fixed = TRUE))
  b <- etl_preview_fhir(con, query, m, params = list("demo-o1"), batch_size = 2L,
       max_rows = 2L, dry_run = FALSE, expected_engine_shas = pins, previous = a$manifest)
  stopifnot(b$reconciliation == "identical")
  over <- tryCatch(etl_preview_fhir(con, query, m, params = list("demo-o1"), max_rows = 1L,
                                     dry_run = FALSE, expected_engine_shas = pins), error = identity)
  stopifnot(inherits(over, "fhiretl_error"), grepl("row limit", conditionMessage(over)))
  stopifnot(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM fictional")$n == 3L)
  DBI::dbExecute(con, "ROLLBACK")
  cat("MySQL Community", server, "RMariaDB", as.character(packageVersion("RMariaDB")),
      "prepared filter 2/3 exact rows, unsigned BIGINT/DECIMAL text, UTC TIMESTAMP milliseconds, bounded R4 preview/replay/overflow cleanup: PASS\n")
}, finally = DBI::dbDisconnect(con))
