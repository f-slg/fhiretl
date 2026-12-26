test_that("dry run is redacted and submits no SQL", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  plan <- etl_stream_dbi(con, "SELECT id FROM absent_table WHERE id = ?",
                         params = list("fictional-private-marker"))
  expect_identical(plan$status, "dry-run")
  expect_equal(plan$parameter_count, 1)
  expect_match(plan$query_sha256, "^[a-f0-9]{64}$")
  expect_false(grepl("fictional-private-marker", paste(unlist(plan), collapse = " ")))
  expect_false(grepl("absent_table", paste(unlist(plan), collapse = " ")))
  expect_length(DBI::dbListTables(con), 0)
})

test_that("SQLite binds parameters, streams typed batches, and closes the cursor", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  DBI::dbWriteTable(con, "fictional", data.frame(
    id = 1:4, marker = c("a", "b", "c", "d"),
    exact_decimal = c("12345678901234567890.1234", "9.0010", "3.30", "4.00"),
    nullable = c("known", NA, "known", NA), stringsAsFactors = FALSE))
  seen <- list()
  out <- etl_stream_dbi(
    con, "SELECT id, marker, exact_decimal, nullable FROM fictional WHERE id >= ? ORDER BY id",
    params = list(2L), batch_size = 2L, max_rows = 3L, dry_run = FALSE,
    callback = function(tab, n) { seen[[n]] <<- tab })
  expect_identical(out$status, "read")
  expect_equal(out$rows, 3)
  expect_equal(out$batches, 2L)
  expect_equal(nrow(seen[[1L]]), 2L)
  expect_identical(seen[[1L]]$exact_decimal, c("9.0010", "3.30"))
  expect_true(is.na(seen[[1L]]$nullable[[1L]]))
  expect_equal(seen[[2L]]$id, 4L)
  expect_equal(out$schema$columns, c("id", "marker", "exact_decimal", "nullable"))
  # Cursor cleanup permits the subsequent query.
  expect_equal(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM fictional")$n, 4)
})

test_that("limits, rejected non-SELECT and failed callback are explicit", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  DBI::dbWriteTable(con, "fictional", data.frame(id = 1:3))
  expect_error(etl_stream_dbi(con, "DELETE FROM fictional"), class = "fhiretl_error")
  expect_error(etl_stream_dbi(con, "SELECT 1; DELETE FROM fictional"),
               class = "fhiretl_error")
  expect_error(etl_stream_dbi(con, "SELECT id FROM fictional", dry_run = FALSE),
               "batch callback")
  expect_error(etl_stream_dbi(con, "SELECT id FROM fictional", batch_size = 2L,
                             max_rows = 1L, dry_run = FALSE,
                             callback = function(x, n) NULL), "row limit")
  ex <- tryCatch(etl_stream_dbi(con, "SELECT id FROM fictional", dry_run = FALSE,
                 callback = function(x, n) stop("private-payload-marker")),
                 error = identity)
  expect_s3_class(ex, "fhiretl_error")
  expect_identical(ex$phase, "callback")
  expect_false(grepl("private-payload-marker", conditionMessage(ex), fixed = TRUE))
  expect_equal(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM fictional")$n, 3)
})
