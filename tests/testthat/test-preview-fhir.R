test_that("offline SQLite preview is bounded, deterministic and reconciles", {
  skip_if_not_installed("fhirbuild")
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  DBI::dbWriteTable(con, "fictional", data.frame(id = c("demo-p1", "demo-p2")))
  m <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
  q <- "SELECT id FROM fictional WHERE id >= ? ORDER BY id"
  plan <- etl_preview_fhir(con, "SELECT id FROM missing_table", m)
  expect_identical(plan$status, "dry-run")
  a <- etl_preview_fhir(con, q, m, params = list("demo-p1"), batch_size = 1L,
                         dry_run = FALSE)
  expect_identical(a$status, "offline-preview")
  expect_equal(a$manifest$resources, 2)
  expect_equal(a$batches, 2)
  expect_null(a$bundle_json)
  b <- etl_preview_fhir(con, q, m, params = list("demo-p1"), batch_size = 2L,
                         dry_run = FALSE, previous = a$manifest, include_bundle = TRUE)
  expect_identical(b$reconciliation, "identical")
  expect_match(b$bundle_json, "demo-p1")
  c <- etl_preview_fhir(con, q, m, params = list("demo-p2"),
                         dry_run = FALSE, previous = a$manifest)
  expect_identical(c$reconciliation, "identities-changed")
  expect_error(etl_preview_fhir(con, q, m, list("demo-p1"),
                                max_rows = 1L, dry_run = FALSE), "row limit")
  DBI::dbAppendTable(con, "fictional", data.frame(id = "demo-p1"))
  expect_error(etl_preview_fhir(con, q, m, list("demo-p1"), batch_size = 1L,
                               dry_run = FALSE), class = "fhiretl_error")
})
