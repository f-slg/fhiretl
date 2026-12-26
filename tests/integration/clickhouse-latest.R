# CI-only fixture against official ClickHouse and ODBC. No production endpoint.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_CLICKHOUSE_TEST") == "1",
          Sys.getenv("GITHUB_ACTIONS") == "true")
driver <- Sys.getenv("FHIRETL_CLICKHOUSE_DRIVER")
stopifnot(file.exists(driver),identical(as.character(packageVersion("odbc")),"1.7.2"))
con <- DBI::dbConnect(odbc::odbc(), Driver = driver,
  Server = "127.0.0.1", Port = "18123", Proto = "http",
  Database = "fixture", UID = "fixture_reader", PWD = "synthetic-reader-only",
  Timeout = "10", DriverLog = "off")
tryCatch({
  server <- DBI::dbGetQuery(con, "SELECT version() AS server_version")[[1L]]
  stopifnot(identical(server, "26.8.76.5"))
  # Immutable CI fixture, static reviewed SELECT, no interpolation or user input.
  # Match Decimal column's declared scale exactly; never pass through Float64.
  query <- paste(
    "SELECT id, toString(big) AS big, toDecimalString(large_decimal, 2) AS large_decimal,",
    "toDecimalString(weight, 2) AS weight, toString(event_date) AS event_date",
    "FROM fixture.fictional WHERE id >= 'demo-o1' ORDER BY id")
  seen <- list()
  read <- etl_stream_dbi(con, query, batch_size = 1L,
    max_rows = 2L, dry_run = FALSE, callback = function(x, n) seen[[n]] <<- x)
  stopifnot(read$rows == 2L, read$batches == 2L,
    identical(seen[[1L]]$id, "demo-o1"), identical(seen[[2L]]$id, "demo-o2"),
    identical(seen[[1L]]$big, "9007199254740993"),
    identical(seen[[2L]]$big, "18446744073709551615"),
    identical(seen[[1L]]$large_decimal, "9007199254740993.01"),
    identical(seen[[2L]]$large_decimal, "9007199254740995.02"),
    identical(seen[[1L]]$weight, "72.00"), identical(seen[[2L]]$weight, "73.20"),
    identical(seen[[1L]]$event_date, "2026-01-15"), identical(seen[[2L]]$event_date, "2026-01-16"))
  m <- fhirbuild::build_mapping("Observation",
    fields = c(id = "id", "valueQuantity.value" = "weight", effectiveDateTime = "event_date"),
    constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
      "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
  pins <- c(fhirviews = Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),
            fhirbuild = Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
  a <- etl_preview_fhir(con, query, m, batch_size = 1L, max_rows = 2L,
    dry_run = FALSE, expected_engine_shas = pins, include_bundle = TRUE)
  stopifnot(a$manifest$resources == 2L, a$manifest$source_rows == 2L,
    a$manifest$target_fhir_version == "4.0.1", a$batches == 2L,
    a$source_payload_bytes > 0,
    grepl('"value":72.00', a$bundle_json, fixed = TRUE),
    grepl('"value":73.20', a$bundle_json, fixed = TRUE),
    grepl("2026-01-15", a$bundle_json, fixed = TRUE),
    grepl("2026-01-16", a$bundle_json, fixed = TRUE),
    !grepl("demo-o0", a$bundle_json, fixed = TRUE))
  resources <- fhirviews::fhir_resources_strict(a$bundle_json,source="text")
  stopifnot(length(resources)==2L,
    setequal(vapply(resources,function(x) x[["id",exact=TRUE]],character(1)),c("demo-o1","demo-o2")))
  v <- list(resourceType="ViewDefinition",name="qa_clickhouse",status="active",
    resource="Observation",select=list(list(column=list(
      list(name="resource_id",path="getResourceKey()",type="id"),
      list(name="obs_status",path="status",type="code")))))
  tab <- fhirviews::view_run(resources,v)
  stopifnot(nrow(tab)==2L,setequal(tab$resource_id,c("demo-o1","demo-o2")),all(tab$obs_status=="final"))
  b <- etl_preview_fhir(con, query, m, batch_size = 2L, max_rows = 2L,
    dry_run = FALSE, expected_engine_shas = pins, previous = a$manifest)
  stopifnot(b$reconciliation == "identical")
  over <- tryCatch(etl_preview_fhir(con, query, m, max_rows = 1L,
       dry_run = FALSE, expected_engine_shas = pins), error = identity)
  stopifnot(inherits(over, "fhiretl_error"), grepl("row limit", conditionMessage(over)))
  budget <- tryCatch(etl_preview_fhir(con, query, m, max_rows = 2L,
       dry_run = FALSE, expected_engine_shas = pins,
       byte_limits = c(field = 5, document = 1024, batch = 1024, total = 4096)),
       error = identity)
  stopifnot(inherits(budget, "fhiretl_error"), identical(budget$phase, "budget"))
  # Independent server privilege check, on this isolated fixture only.
  denied <- tryCatch(DBI::dbExecute(con,
    "INSERT INTO fixture.fictional SELECT 'forbidden', toUInt64(1), toDecimal128('1.00', 2), toDecimal32('1.00', 2), toDate('2026-01-01')"),
    error = identity)
  stopifnot(inherits(denied, "error"))
  stopifnot(as.character(DBI::dbGetQuery(con, "SELECT toString(count()) AS n FROM fixture.fictional")[[1L]]) == "3")
  cat("ClickHouse server:", server, "R odbc:", as.character(packageVersion("odbc")),
    "official ODBC archive 1.7.0 verified in setup. Static SELECT 2/3 exact rows;",
    "UInt64 and Decimal128 lexical source precision, date, R4 serialization;",
    "strict wire/local typed view, replay, row/byte bounds, read-only role, cursor recovery: PASS\n")
}, finally = DBI::dbDisconnect(con))
