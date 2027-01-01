test_that("source registry states are explicit and exact", {
  r <- etl_source_registry()
  expected <- c("sqlite", "postgresql", "mariadb", "mysql", "oracle", "sqlserver", "db2", "hana", "firebird", "duckdb", "snowflake", "bigquery", "redshift", "databricks", "spark", "trino", "presto", "clickhouse", "mongodb", "couchdb", "cassandra", "bigtable", "neo4j", "redis", "dynamodb", "elasticsearch", "opensearch", "arrow_ipc", "parquet", "csv", "ndjson", "h2")
  expect_identical(r$source, expected)
  expect_equal(nrow(r), 32L)
  expect_false(anyDuplicated(r$source) > 0L)
  expect_setequal(r$source[r$db_preview_verified],
                  c("sqlite", "postgresql", "mariadb", "mysql", "duckdb", "mongodb", "clickhouse", "h2"))
  expect_identical(r$source[r$file_analytics_verified], "ndjson")
  expect_setequal(r$source[r$file_preview_verified],c("csv","parquet"))
  expect_true(all(r$entrypoint[r$file_preview_verified]=="etl_preview_file"))
  expect_false(any(r$db_preview_verified[r$file_preview_verified]))
  expect_identical(r$evidence_url[r$source == "clickhouse"], "https://github.com/f-slg/fhiretl/actions/runs/51978418791")
  expect_identical(r$status[r$source == "h2"], "verified_db_preview")
  expect_match(r$entrypoint[r$source == "h2"], "strategy=h2-rjdbc", fixed = TRUE)
  expect_identical(r$source[r$db_destination_verified], "sqlite")
  expect_equal(sum(r$status == "planned"), 21L)
  expect_true(all(r$entrypoint[r$status == "planned"] == "none"))
  expect_true(all(r$evidence_url[r$status == "planned"] == ""))
  expect_true(all(grepl("^https://github.com/f-slg/fhiretl/actions/runs/[0-9]+$",
                        r$evidence_url[r$status != "planned"])))
  expect_true(all(startsWith(r$driver_documentation, "https://")))
  expect_true(all(r$category[r$source %in% c("arrow_ipc", "parquet", "csv", "ndjson")] == "file"))
  expect_true(all(r$interface[r$source %in% c("mongodb", "couchdb", "cassandra",
                         "neo4j", "redis", "dynamodb", "bigtable", "elasticsearch",
                         "opensearch")] != "dbi"))
})

test_that("planning distinguishes evidence and blocks untested execution claims", {
  for (source in etl_source_registry()$source) {
    p <- etl_source_plan(source)
    expect_identical(p$source, source)
    expect_false(p$execution_authorized)
    expect_false(p$network_accessed)
    expect_false(p$read_only_verified)
    expect_false(p$server_identity_verified)
    expect_false(p$connection_class_checked)
    if (p$status == "planned")
      expect_error(etl_source_plan(source, require_verified = TRUE), "planned")
    else
      expect_identical(etl_source_plan(source, require_verified = TRUE), p)
  }
  expect_error(etl_source_plan(NA_character_), "exact source ID")
  expect_error(etl_source_plan(c("sqlite", "mysql")), "exact source ID")
  expect_error(etl_source_plan("sqlite", require_verified = NA), "TRUE or FALSE")
  expect_error(etl_source_plan("mysql://private-password"), "^Unknown source ID;")
  expect_error(etl_source_plan("oracle", connection = list(secret = "fictional")),
               "only available")
  expect_error(etl_source_plan("sqlite", connection = list(secret = "fictional")),
               "class differs")
  # MongoDB and SQL routes remain distinct even though both accept plans.
  expect_error(etl_source_plan("sqlite", connection = structure(list(), class = "mongo")),
               "class differs")
  expect_error(etl_source_plan("mongodb", connection = list()), "class differs")
})

test_that("only class inspection is done on an isolated caller-owned connection", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  p <- etl_source_plan("sqlite", con, require_verified = TRUE)
  expect_true(p$connection_class_checked)
  expect_false(p$server_identity_verified)
  expect_false(p$read_only_verified)
  expect_false(p$execution_authorized)
  expect_false("connection" %in% names(p))
  expect_true(DBI::dbIsValid(con))
  expect_length(DBI::dbListTables(con), 0L)
  expect_error(etl_source_plan("postgresql", con), "class differs")
  expect_error(etl_source_plan("ndjson", con), "only available")
  expect_error(etl_source_plan("sqlserver", con), "only available")
})
