test_that("DBI preview fails closed for field, row, batch, and total payload budgets", {
  skip_if_not_installed("fhirbuild")
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  DBI::dbWriteTable(con, "fictional", data.frame(id = c("demo-a", "demo-b"),
                                                 marker = c("abcdefghijkl", "abcdefghijkl")))
  q <- "SELECT id, marker FROM fictional ORDER BY id"
  m <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
  bounds <- c(field = 100, document = 100, batch = 100, total = 100)
  expect_error(etl_preview_fhir(con, q, m, dry_run = FALSE,
    byte_limits = replace(bounds, "field", 8)), "field byte")
  expect_error(etl_preview_fhir(con, q, m, dry_run = FALSE,
    byte_limits = replace(bounds, "document", 16)), "row/document byte")
  expect_error(etl_preview_fhir(con, q, m, dry_run = FALSE,
    byte_limits = replace(bounds, "batch", 20)), "batch byte")
  expect_error(etl_preview_fhir(con, q, m, dry_run = FALSE, batch_size = 1L,
    byte_limits = replace(bounds, "total", 20)), "total byte")
  a <- etl_preview_fhir(con, q, m, dry_run = FALSE, byte_limits = bounds)
  expect_equal(a$manifest$resources, 2)
  expect_equal(a$source_payload_bytes, 36)
  expect_equal(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM fictional")$n, 2)
})
test_that("Mongo literal and decoded-field budgets reject oversized data", {
  limits <- c(field = 8, document = 100, batch = 100, total = 100)
  line <- '{"id":"demo","marker":"abcdefghijkl"}'
  d <- fhiretl:::.mongo_frame(line, c(id = "text", marker = "text"))
  expect_error(fhiretl:::.preview_rows_bytes(d, limits), "field byte")
  expect_error(fhiretl:::.preview_mongo_bytes(line, 0, replace(limits, "document", 10)), "document byte")
  expect_error(fhiretl:::.preview_mongo_bytes(rep(line, 2), 0, replace(limits, "batch", 50)), "batch byte")
  expect_error(fhiretl:::.preview_mongo_bytes(line, 90, limits), "total byte")
})
test_that("explicit engine pin mismatch is checked before query execution", {
  skip_if_not_installed("RSQLite")
  skip_if_not_installed("fhirbuild")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  m <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
  expect_error(etl_preview_fhir(con, "SELECT id FROM missing", m, dry_run = FALSE,
    expected_engine_shas = c(fhirbuild = paste(rep("0", 40), collapse = ""))), "engine SHA")
  expect_error(etl_preview_fhir(con, "SELECT id FROM missing", m,
    expected_engine_shas = c(fhirbuild = "0")), "40 hexadecimal")
  expected <- c(fhirviews = Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),
                fhirbuild = Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
  if (all(nzchar(expected))) {
    a <- etl_preview_fhir(con, "SELECT 'demo' AS id", m, dry_run = FALSE,
                           expected_engine_shas = expected)
    expect_equal(a$manifest$resources, 1)
    expect_identical(a$manifest$engines$fhirbuild$sha, unname(expected["fhirbuild"]))
  }
})
