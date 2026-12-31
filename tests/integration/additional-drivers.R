library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_ADDITIONAL_DRIVER_TEST") == "1")
# Data are generated solely for disposable, local test databases.
m <- fhirbuild::build_mapping("Observation",
  fields = c(id = "id", "valueQuantity.value" = "weight"),
  constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
                   "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
check <- function(con, name, query, exact_query) {
  DBI::dbExecute(con, "CREATE TABLE fictional (id VARCHAR(20), weight DECIMAL(8,2), big BIGINT)")
  DBI::dbExecute(con, "INSERT INTO fictional VALUES ('demo-o1', 72.00, 9007199254740993), ('demo-o2', 73.20, 9007199254740994)")
  # Driver-specific read-only operation is controlled by isolated DB/transaction.
  seen <- list()
  s <- etl_stream_dbi(con, exact_query, params = list("demo-o1"), batch_size = 1L,
                       max_rows = 2L, dry_run = FALSE,
                       callback = function(data, n) seen[[n]] <<- data)
  stopifnot(s$rows == 2L, s$batches == 2L,
            identical(seen[[1L]]$big, "9007199254740993"),
            identical(seen[[2L]]$big, "9007199254740994"))
  a <- etl_preview_fhir(con, query, m, params = list("demo-o1"), batch_size = 1L,
                        max_rows = 2L, dry_run = FALSE, include_bundle = TRUE)
  stopifnot(a$manifest$resources == 2, a$manifest$target_fhir_version == "4.0.1",
            grepl("72.00", a$bundle_json, fixed = TRUE), grepl("73.20", a$bundle_json, fixed = TRUE))
  b <- etl_preview_fhir(con, query, m, params = list("demo-o1"), batch_size = 2L,
                        max_rows = 2L, dry_run = FALSE, previous = a$manifest)
  stopifnot(b$reconciliation == "identical")
  cat(name, "prepared parameters, 64-bit integers and decimal text, offline R4 preview, replay: PASS\n")
}
duck <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
tryCatch({
  cat("DuckDB R package:", as.character(packageVersion("duckdb")), "\n")
  check(duck, "DuckDB",
    "SELECT id, CAST(weight AS VARCHAR) AS weight FROM fictional WHERE id >= ? ORDER BY id",
    "SELECT CAST(big AS VARCHAR) AS big FROM fictional WHERE id >= ? ORDER BY id")
}, finally = DBI::dbDisconnect(duck, shutdown = TRUE))
ma <- DBI::dbConnect(RMariaDB::MariaDB(), host = "127.0.0.1", port = as.integer(Sys.getenv("FHIRETL_MARIADB_PORT", "3306")),
                      user = "fixture", password = "synthetic-only",
                      dbname = "fixture")
tryCatch({
  cat("MariaDB server:", DBI::dbGetQuery(ma, "SELECT VERSION() AS version")$version,
      "RMariaDB R package:", as.character(packageVersion("RMariaDB")), "\n")
  check(ma, "MariaDB",
    "SELECT id, CAST(weight AS CHAR) AS weight FROM fictional WHERE id >= ? ORDER BY id",
    "SELECT CAST(big AS CHAR) AS big FROM fictional WHERE id >= ? ORDER BY id")
}, finally = DBI::dbDisconnect(ma))
