test_that("Firebird strategy does not widen generic DBI or accept unrelated connection", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  expect_error(etl_stream_dbi(con,"SELECT 1",list("a"),max_rows=2L,
    strategy="firebird-rjdbc-local-fixture"),"fixture")
  expect_error(etl_stream_dbi(con,"SELECT 1",list("a"),strategy="jdbc"),"explicit")
  plan <- etl_stream_dbi(con,"SELECT 1")
  expect_identical(plan$status,"dry-run")
  expect_null(plan$source_binding)
})
