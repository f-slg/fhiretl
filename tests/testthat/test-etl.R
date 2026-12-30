fixture <- function(name) system.file("extdata", name, package = "fhiretl")
test_connection <- function() {
  skip_if_not_installed("RSQLite")
  DBI::dbConnect(RSQLite::SQLite(), ":memory:")
}
local_test_file <- function(lines) {
  path <- tempfile(fileext = ".ndjson")
  writeLines(lines, path, useBytes = TRUE)
  path
}
one_patient <- '{"resourceType":"Patient","id":"test-p","active":true}'

test_that("typed multi-batch snapshot and repeat are committed once", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  expect_null(etl_checkpoint(con, "patients"))
  x <- etl_run(f, v, con, "patients", batch_size = 1)
  expect_identical(x$status, "committed")
  expect_equal(x$manifest$rows, 3)
  expect_equal(x$manifest$resources, 3)
  expect_equal(x$manifest$blocks, 3)
  expect_match(x$manifest$run_id, "^[a-f0-9]{64}$")
  expect_length(x$manifest$source_sha256, 1)
  expect_match(x$manifest$source_sha256, "^[a-f0-9]{64}$")
  p <- DBI::dbReadTable(con, "patients")
  expect_equal(p$gender[1:2], c("female", "male"))
  expect_equal(p$birth_date[1:2], c("1981", "1990-07"))
  expect_true(is.na(p$birth_date[3]))
  expect_equal(p$active, c(1L, 0L, 1L))
  again <- etl_run(f, v, con, "patients", batch_size = 1)
  expect_identical(again$status, "unchanged")
  expect_identical(again$manifest$run_id, x$manifest$run_id)
  expect_equal(DBI::dbReadTable(con, "patients"), p)
  expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
})

test_that("failed load rolls back and can be retried", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  bad <- local_test_file(c(one_patient, "this is not JSON"))
  on.exit(unlink(bad), add = TRUE)
  v <- fixture("patients-view.json")
  expect_error(etl_run(bad, v, con, "patients", batch_size = 1),
               class = "fhiretl_error")
  expect_false("patients" %in% DBI::dbListTables(con))
  expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
  expect_null(etl_checkpoint(con, "patients"))
  writeLines(one_patient, bad)
  expect_identical(etl_run(bad, v, con, "patients")$status, "committed")
  expect_equal(nrow(DBI::dbReadTable(con, "patients")), 1)
})

test_that("replacement requires permission and failed replacement preserves old snapshot", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  v <- fixture("patients-view.json")
  old <- etl_run(fixture("patients.ndjson"), v, con, "patients")
  original <- DBI::dbReadTable(con, "patients")
  new <- local_test_file(c(one_patient, "{oops"))
  on.exit(unlink(new), add = TRUE)
  expect_error(etl_run(new, v, con, "patients"), class = "fhiretl_error")
  expect_error(etl_run(new, v, con, "patients", batch_size = 1, replace = TRUE),
               class = "fhiretl_error")
  expect_identical(etl_checkpoint(con, "patients")$run_id, old$manifest$run_id)
  expect_identical(DBI::dbReadTable(con, "patients"), original)
  writeLines(one_patient, new)
  result <- etl_run(new, v, con, "patients", replace = TRUE)
  expect_identical(result$status, "committed")
  expect_false(identical(result$manifest$run_id, old$manifest$run_id))
  expect_equal(nrow(DBI::dbReadTable(con, "patients")), 1)
})

test_that("unmanaged or externally inconsistent destination is protected", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  DBI::dbWriteTable(con, "patients", data.frame(x = 42L))
  f <- fixture("patients.ndjson"); v <- fixture("patients-view.json")
  expect_error(etl_run(f, v, con, "patients", replace = TRUE),
               "without a fhiretl checkpoint")
  expect_equal(DBI::dbReadTable(con, "patients")$x, 42L)
  DBI::dbRemoveTable(con, "patients")
  etl_run(f, v, con, "patients")
  DBI::dbExecute(con, "DELETE FROM patients")
  expect_error(etl_run(f, v, con, "patients"), "does not match")
})

test_that("empty inputs still publish typed schema", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  blank <- local_test_file(character())
  on.exit(unlink(blank), add = TRUE)
  x <- etl_run(blank, fixture("patients-view.json"), con, "patients")
  expect_equal(x$manifest$rows, 0)
  expect_equal(x$manifest$resources, 0)
  expect_named(DBI::dbReadTable(con, "patients"), c("id", "active", "gender", "birth_date"))
  expect_equal(nrow(DBI::dbReadTable(con, "patients")), 0)
})

test_that("strict contract and identifiers fail closed", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  expect_error(etl_run(f, fixture("patients-view.json"), con, "patients;DROP"),
               class = "fhiretl_error")
  v <- fhirviews::vista_crear("Patient", c(gender = "gender"))
  expect_error(etl_run(f, v, con, "patients"), "scalar FHIR primitive")
  v2 <- list(resourceType = "ViewDefinition", status = "active", resource = "Patient",
             select = list(list(column = list(list(
               name = "names", path = "name.given", type = "string", collection = TRUE)))))
  expect_error(etl_run(f, v2, con, "patients"), class = "fhiretl_error")
})

test_that("rejected data are not copied into public errors", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  bad <- local_test_file(c(one_patient, "private-data-marker-not-json"))
  on.exit(unlink(bad), add = TRUE)
  err <- tryCatch(etl_run(bad, fixture("patients-view.json"), con,
                          "patients", batch_size = 1), error = identity)
  expect_s3_class(err, "fhiretl_error")
  expect_false(grepl("private-data-marker", conditionMessage(err), fixed = TRUE))
  expect_false(grepl(bad, conditionMessage(err), fixed = TRUE))
})

test_that("JSON strings and bundles cannot invoke input expansion", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  v <- fixture("patients-view.json")
  bad <- local_test_file(c(one_patient, '["not-a-resource.ndjson"]'))
  on.exit(unlink(bad), add = TRUE)
  err <- tryCatch(etl_run(bad, v, con, "patients", batch_size = 1), error = identity)
  expect_s3_class(err, "fhiretl_error")
  expect_equal(err$line, 2)
  expect_equal(err$file_index, 1)
  expect_null(etl_checkpoint(con, "patients"))
  writeLines('{"resourceType":"Bundle","type":"collection","entry":[]}', bad)
  expect_error(etl_run(bad, v, con, "patients"), "not a Bundle")
})

test_that("failure after staging rolls back every batch", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  v <- fixture("patients-view.json")
  bad <- local_test_file(c(one_patient,
                          '{"resourceType":"Patient","id":"test-p2","active":"nonboolean"}'))
  on.exit(unlink(bad), add = TRUE)
  expect_error(etl_run(bad, v, con, "patients", batch_size = 1), class = "fhiretl_error")
  expect_false("patients" %in% DBI::dbListTables(con))
  expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
})

test_that("gzip and ordered file identities are supported", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  gzip_path <- tempfile(fileext = ".ndjson.gz")
  on.exit(unlink(gzip_path), add = TRUE)
  gz <- gzfile(gzip_path, "wt")
  writeLines(one_patient, gz)
  close(gz)
  x <- etl_run(c(gzip_path, fixture("patients.ndjson")),
               fixture("patients-view.json"), con, "patients")
  expect_equal(x$manifest$rows, 4)
  expect_length(x$manifest$source_sha256, 2)
})

test_that("files are read as UTF-8 in any locale", {
  f <- local_test_file(enc2utf8('{"resourceType":"Patient","id":"p","name":[{"family":"\u5c71\u7530"}]}'))
  old <- Sys.getlocale("LC_CTYPE")
  on.exit({ suppressWarnings(Sys.setlocale("LC_CTYPE", old)); unlink(f) })
  suppressWarnings(Sys.setlocale("LC_CTYPE", "C"))
  expect_equal(fhiretl:::.preflight(f, 10), 1)
})

test_that("a different time zone is a different run", {
  con <- test_connection()
  old <- Sys.getenv("TZ", unset = NA)
  on.exit({ DBI::dbDisconnect(con); if (is.na(old)) Sys.unsetenv("TZ") else Sys.setenv(TZ = old) })
  v <- fixture("patients-view.json")
  Sys.setenv(TZ = "Asia/Kathmandu")
  a <- etl_run(fixture("patients.ndjson"), v, con, "patients")
  expect_identical(etl_run(fixture("patients.ndjson"), v, con, "patients")$status, "unchanged")
  Sys.setenv(TZ = "America/Los_Angeles")
  b <- etl_run(fixture("patients.ndjson"), v, con, "patients", replace = TRUE)
  expect_identical(b$status, "committed")
  expect_false(identical(a$manifest$run_id, b$manifest$run_id))
})

test_that("rows changed after the load are detected", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson"); v <- fixture("patients-view.json")
  x <- etl_run(f, v, con, "patients")
  expect_match(x$manifest$content_sha256, "^[a-f0-9]{64}$")
  expect_identical(etl_checkpoint(con, "patients")$content_sha256, x$manifest$content_sha256)
  DBI::dbExecute(con, "UPDATE patients SET gender = 'other' WHERE gender = 'male'")
  expect_error(etl_run(f, v, con, "patients"), "content was changed")
  expect_error(etl_run(f, v, con, "patients", replace = TRUE), "content was changed")
  DBI::dbExecute(con, "UPDATE patients SET gender = 'male' WHERE gender = 'other'")
  # An index over every column must not change the reading order.
  DBI::dbExecute(con, "CREATE INDEX i ON patients (gender, birth_date, active, id)")
  expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
  # The documented way out after a change.
  DBI::dbExecute(con, "DROP TABLE patients")
  DBI::dbExecute(con, "DELETE FROM _fhiretl_state WHERE target = 'patients'")
  expect_identical(etl_run(f, v, con, "patients")$status, "committed")
})

test_that("the content hash separates types, empty values, duplicates and limits", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  types <- c(a = "TEXT", b = "INTEGER", c = "REAL")
  sha <- function(...) {
    DBI::dbExecute(con, "DROP TABLE IF EXISTS t")
    DBI::dbExecute(con, "CREATE TABLE t (a TEXT, b INTEGER, c REAL)")
    for (row in c(...)) DBI::dbExecute(con, paste("INSERT INTO t VALUES", row))
    fhiretl:::.content_sha(con, "t", types)
  }
  rows <- list(
    character(), "(NULL, NULL, NULL)", "('', NULL, NULL)", "('N', NULL, NULL)",
    "('1', NULL, NULL)", "(x'31', NULL, NULL)", "(NULL, 1, NULL)", "(NULL, 'x', NULL)",
    "(NULL, x'31', NULL)", "(NULL, 1.5, NULL)", "(NULL, 2.5, NULL)", "(NULL, NULL, 0)",
    "(NULL, NULL, 0.1)", "(NULL, NULL, 0.10000000000000002)", "(NULL, 9007199254740992, NULL)",
    "(NULL, 9007199254740993, NULL)", "('x' || char(10) || 'y', NULL, NULL)",
    "('x' || char(0) || 'y', NULL, NULL)", "('x' || char(0) || 'z', NULL, NULL)",
    c("('x', NULL, NULL)", "('y', NULL, NULL)"), c("('x', NULL, NULL)", "('x', NULL, NULL)"),
    "('x', NULL, NULL)", c("('a', NULL, NULL)", "(NULL, 1, NULL)"),
    c("('a', 1, NULL)", "(NULL, NULL, NULL)"))
  hashes <- vapply(rows, sha, character(1))
  expect_identical(anyDuplicated(hashes), 0L)
  expect_identical(vapply(rows, sha, character(1)), hashes)
  # Fixed, so that a new version cannot invalidate stored checkpoints unnoticed.
  expect_identical(sha("('\u00e1', 1, 0.1)"),
                   "e173a4900920b6e0e035b66a41af895355e8a5e71f3e76aae28bbd186743321c")
})

test_that("a change beyond the first block of rows changes the hash", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  DBI::dbWriteTable(con, "t", data.frame(a = c(rep(NA, 1500), "x", rep("y", 999))))
  before <- fhiretl:::.content_sha(con, "t", c(a = "TEXT"))
  DBI::dbExecute(con, "UPDATE t SET a = 'z' WHERE rowid = 2500")
  expect_false(identical(fhiretl:::.content_sha(con, "t", c(a = "TEXT")), before))
})

test_that("a checkpoint without a content hash is reloaded only with permission", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson"); v <- fixture("patients-view.json")
  x <- etl_run(f, v, con, "patients")
  DBI::dbExecute(con, "UPDATE _fhiretl_state SET manifest_json = replace(manifest_json, 'content_sha256', 'old')")
  DBI::dbExecute(con, "UPDATE patients SET gender = 'other'")
  expect_identical(etl_checkpoint(con, "patients")$run_id, x$manifest$run_id)
  expect_error(etl_run(f, v, con, "patients"), "no content hash")
  y <- etl_run(f, v, con, "patients", replace = TRUE)
  expect_identical(y$status, "committed")
  expect_identical(y$manifest$content_sha256, x$manifest$content_sha256)
  expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
})

test_that("a table used by an SQL view can be replaced", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  v <- fixture("patients-view.json")
  etl_run(fixture("patients.ndjson"), v, con, "patients")
  DBI::dbExecute(con, "CREATE VIEW ids AS SELECT id FROM patients")
  new <- local_test_file(one_patient)
  on.exit(unlink(new), add = TRUE)
  expect_identical(etl_run(new, v, con, "patients", replace = TRUE)$status, "committed")
  expect_identical(DBI::dbReadTable(con, "ids")$id, "test-p")
  expect_equal(DBI::dbGetQuery(con, "PRAGMA legacy_alter_table")[[1]], 0)
})

test_that("a line or manifest that names a file or URL is not opened", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson"); v <- fixture("patients-view.json")
  etl_run(f, v, con, "patients")
  # A manifest kept in a file would be accepted if the path were followed.
  path <- local_test_file(DBI::dbGetQuery(con, "SELECT manifest_json FROM _fhiretl_state")[[1]])
  # Nothing listens on this port: an attempt to connect gives another message.
  url <- local_test_file("http://127.0.0.1:1/x.json")
  on.exit(unlink(c(path, url)), add = TRUE)
  DBI::dbExecute(con, "UPDATE _fhiretl_state SET manifest_json = ?", params = list(path))
  expect_error(etl_checkpoint(con, "patients"), class = "fhiretl_error")
  expect_error(etl_run(url, v, con, "other"), "must be a JSON FHIR resource")
})

test_that("data after a NUL byte is not dropped in silence", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- tempfile(fileext = ".ndjson")
  on.exit(unlink(f), add = TRUE)
  p <- charToRaw(one_patient)
  for (bytes in list(c(p, as.raw(0), p), c(as.raw(0), p), c(p[1:40], as.raw(0), p[-(1:40)]))) {
    writeBin(c(bytes, as.raw(10)), f)
    expect_error(etl_run(f, fixture("patients-view.json"), con, "patients"),
                 class = "fhiretl_error")
  }
})
