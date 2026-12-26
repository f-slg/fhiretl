library(fhiretl)
# Explicit CI-only loopback connection to disposable synthetic DB.
stopifnot(Sys.getenv("FHIRETL_POSTGRES_TEST") == "1")
con <- DBI::dbConnect(RPostgres::Postgres(), host = "127.0.0.1", port = 5432L,
                      user = "postgres", password = "synthetic-only", dbname = "postgres")
tryCatch({
  DBI::dbExecute(con, "CREATE TEMP TABLE fictional(id text, weight numeric(8,2))")
  DBI::dbExecute(con, "INSERT INTO fictional VALUES ('demo-o1', 72.00), ('demo-o2', 73.20)")
  DBI::dbExecute(con, "BEGIN READ ONLY")
  m <- fhirbuild::build_mapping("Observation",
    fields = c(id = "id", "valueQuantity.value" = "weight"),
    constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
                     "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
  # Explicit NUMERIC -> text preserves decimal scale across the driver.
  q <- "SELECT id, weight::text AS weight FROM fictional WHERE id >= $1 ORDER BY id"
  a <- etl_preview_fhir(con, q, m, params = list("demo-o1"),
                        batch_size = 1L, dry_run = FALSE, include_bundle = TRUE)
  stopifnot(a$manifest$source_rows == 2, a$manifest$resources == 2,
            a$batches == 2, grepl("72.00", a$bundle_json, fixed = TRUE),
            grepl("73.20", a$bundle_json, fixed = TRUE))
  b <- etl_preview_fhir(con, q, m, params = list("demo-o1"),
                        batch_size = 2L, dry_run = FALSE, previous = a$manifest)
  stopifnot(b$reconciliation == "identical")
  DBI::dbExecute(con, "ROLLBACK")
  cat("PostgreSQL synthetic bound query, decimal scale, cross-batch reconciliation: PASS\n")
}, finally = DBI::dbDisconnect(con))
