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
  expect_equal(fhiretl:::.preflight(f), 1)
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

test_that("ambiguous NDJSON cannot replace committed data", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  before <- etl_run(f, v, con, "patients")
  rows <- DBI::dbReadTable(con, "patients")
  bad <- tempfile(fileext = ".ndjson")
  on.exit(unlink(bad), add = TRUE)
  cases <- list(
    '{"resourceType":"Patient","id":"private-first","id":"second"}',
    '{"resourceType":"Patient","id":"private-first","\\u0069d":"second"}',
    '{"resourceType":"Patient","name":[{"family":"private-first","family":"b"}]}',
    '{"resourceType":"Patient","id":"private-first\\u0000second"}',
    '{"resourceType":"Patient","id":"private-first\\\\\\u0000second"}',
    '{"resourceType":"Patient","id":"private-first\\ud800"}',
    '{"resourceType":"Patient","id":"private-first\\uDe00"}',
    '{"resourceType":"Patient","id":"private-first\\ud800\\u0041"}',
    '{"resourceType":"Patient","id":"private-first"} // comment',
    c(charToRaw(one_patient), as.raw(0L)),
    c(charToRaw('{"resourceType":"Patient","id":"x'), as.raw(255L), charToRaw('"}'))
  )
  for (x in cases) {
    bytes <- if (is.raw(x)) x else charToRaw(x)
    writeBin(c(charToRaw(paste0(one_patient, "\r\n\n")), bytes), bad)
    e <- tryCatch(etl_run(c(f, bad), v, con, "patients", batch_size = 1L,
                          replace = TRUE), error = identity)
    expect_s3_class(e, "fhiretl_error")
    expect_identical(e$phase, "input")
    expect_equal(e$file_index, 2)
    expect_equal(e$line, 3)
    expect_false(grepl("private-first", conditionMessage(e), fixed = TRUE))
    expect_identical(DBI::dbReadTable(con, "patients"), rows)
    expect_identical(etl_checkpoint(con, "patients")$run_id, before$manifest$run_id)
    expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
  }
})

test_that("byte scanning handles split UTF-8, BOM, CRLF, gzip and an unterminated last line", {
  plain <- tempfile(fileext = ".ndjson")
  zipped <- paste0(plain, ".gz")
  on.exit(unlink(c(plain, zipped)))
  patient <- enc2utf8('{"resourceType":"Patient","name":[{"family":"\u5c71\u7530\\\\u0000\\ud83d\\uDE00"}]}')
  x <- c(as.raw(c(239, 187, 191)), charToRaw(paste0(patient, "\r\n", one_patient)))
  writeBin(x, plain)
  gz <- gzfile(zipped, "wb")
  writeBin(x, gz)
  close(gz)
  for (f in c(plain, zipped)) {
    seen <- character()
    collect <- function(txt, line) seen[line] <<- txt
    fhiretl:::.scan_ndjson(f, collect, 1L, chunk_bytes = 1L)
    expect_identical(seen, c(paste0(patient, "\r"), one_patient))
    expect_equal(fhiretl:::.preflight(f), 2)
    expect_error(fhiretl:::.scan_ndjson(f, collect, 1L, max_line_bytes = 9L,
                                        chunk_bytes = 3L), "byte limit")
  }
  gz <- gzfile(zipped, "wb")
  writeBin(c(charToRaw(one_patient), as.raw(0L)), gz)
  close(gz)
  expect_error(fhiretl:::.preflight(zipped), "Raw NUL")
  nested <- paste0('{"resourceType":"Patient","x":', strrep("[", 128),
                   "1", strrep("]", 128), "}")
  writeLines(nested, plain)
  expect_error(fhiretl:::.preflight(plain), class = "fhiretl_error")
})

test_that("server scope is explicit and is never ignored by older engines", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  v <- list(resourceType = "ViewDefinition", status = "active", resource = "Observation",
            select = list(list(column = list(list(
              name = "patient", path = "subject.getReferenceKey(Patient)", type = "id")))))
  a <- "https://a.example.invalid/fhir"
  b <- "https://b.example.invalid/fhir"
  refs <- c("Patient/p", paste0(a, "/Patient/p"), paste0(b, "/Patient/p"))
  f <- local_test_file(sprintf('{"resourceType":"Observation","subject":{"reference":"%s"}}', refs))
  on.exit(unlink(f), add = TRUE)
  for (bad in list("", NA_character_, "ftp://host", "https://user@host", "https://host/?x")) {
    expect_error(etl_run(f, v, con, "obs", server = bad), class = "fhiretl_error")
  }
  expect_error(fhiretl:::.reference_scope(a, function() NULL), "cannot scope")
  if (!"servidor" %in% names(formals(fhirviews::vista_ejecutar_lotes))) {
    expect_error(etl_run(f, v, con, "obs", server = a), "cannot scope")
    expect_null(etl_checkpoint(con, "obs"))
  } else {
    expect_error(etl_run(f, v, con, "obs", batch_size = 1L), "multiple servers")
    expect_null(etl_checkpoint(con, "obs"))
    expect_warning(x <- etl_run(f, v, con, "obs", server = a), "no local key")
    expect_equal(DBI::dbReadTable(con, "obs")$patient, c("p", "p", NA_character_))
    expect_match(x$manifest$reference_server_sha256, "^[a-f0-9]{64}$")
    expect_false(grepl("example.invalid", jsonlite::toJSON(x$manifest), fixed = TRUE))
    again <- etl_run(f, v, con, "obs", server = c("HTTPS://A.EXAMPLE.INVALID/fhir/", a))
    expect_identical(again$status, "unchanged")
    expect_error(etl_run(f, v, con, "obs", server = b), "different managed snapshot")
    expect_warning(y <- etl_run(f, v, con, "obs", server = b, replace = TRUE), "no local key")
    expect_false(identical(x$manifest$run_id, y$manifest$run_id))
    expect_equal(DBI::dbReadTable(con, "obs")$patient, c("p", NA_character_, "p"))
    etl_run(f, v, con, "obs", server = c(a, b), replace = TRUE)
    expect_equal(DBI::dbReadTable(con, "obs")$patient, rep("p", 3))
    expect_identical(etl_run(f, v, con, "obs", server = c(b, a))$status, "unchanged")
  }
})

test_that("replacement cannot cascade into another table or orphan its rows", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  old <- etl_run(f, v, con, "patients")
  DBI::dbExecute(con, "CREATE UNIQUE INDEX patient_index ON patients(id)")
  DBI::dbExecute(con, paste("CREATE TABLE samples (id TEXT REFERENCES",
                            "PATIENTS(id) ON DELETE CASCADE)"))
  DBI::dbExecute(con, "INSERT INTO samples SELECT id FROM patients")
  samples <- DBI::dbReadTable(con, "samples")
  for (flag in c(1L, 0L)) {
    DBI::dbExecute(con, paste("PRAGMA foreign_keys =", flag))
    expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
    expect_error(etl_run(f, v, con, "patients", batch_size = 1L, replace = TRUE),
                 "foreign key")
    expect_identical(DBI::dbReadTable(con, "samples"), samples)
    expect_identical(etl_checkpoint(con, "patients")$run_id, old$manifest$run_id)
    expect_equal(DBI::dbGetQuery(con, "PRAGMA foreign_keys")[[1L]], flag)
    expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
  }
})

test_that("identical field names and zero rows cannot hide a changed SQLite schema", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  empty <- local_test_file(character())
  on.exit(unlink(empty), add = TRUE)
  v <- fixture("patients-view.json")
  etl_run(empty, v, con, "patients")
  DBI::dbExecute(con, "DROP TABLE patients")
  DBI::dbExecute(con, "CREATE TABLE patients (id BLOB, active REAL, gender INTEGER, birth_date INTEGER)")
  expect_error(etl_run(empty, v, con, "patients"), "does not match")
  expect_error(etl_run(empty, v, con, "patients", replace = TRUE), "does not match")
})

test_that("a temporary table cannot shadow the destination or its checkpoint", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  x <- etl_run(f, v, con, "patients")
  for (name in c("PATIENTS", "_fhiretl_state", "_fhiretl_stage")) {
    DBI::dbExecute(con, paste("CREATE TEMP TABLE", name, "(x INTEGER)"))
    expect_error(etl_run(f, v, con, "patients", replace = TRUE), "temporary")
    expect_error(etl_checkpoint(con, "patients"), "temporary")
    DBI::dbExecute(con, paste("DROP TABLE temp.", name, sep = ""))
    expect_identical(etl_checkpoint(con, "patients")$run_id, x$manifest$run_id)
  }
})

test_that("physical row order and the JavaScript evaluator are part of reproducibility", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  old <- etl_run(f, v, con, "patients")
  js <- system.file("js", "fhirviews.js", package = "fhirviews")
  if (nzchar(js)) {
    expect_identical(old$manifest$evaluator_js_sha256,
                     digest::digest(file = js, algo = "sha256"))
  }
  DBI::dbExecute(con, "PRAGMA reverse_unordered_selects = ON")
  expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
  DBI::dbExecute(con, "CREATE TABLE t (_rowid_ TEXT, rowid TEXT)")
  DBI::dbExecute(con, "INSERT INTO t VALUES ('b','a'), ('a','b')")
  types <- c("_rowid_" = "TEXT", rowid = "TEXT")
  reversed <- fhiretl:::.content_sha(con, "t", types)
  DBI::dbExecute(con, "PRAGMA reverse_unordered_selects = OFF")
  expect_identical(fhiretl:::.content_sha(con, "t", types), reversed)
})

test_that("a generated column is not invisible to schema checks", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  ver <- DBI::dbGetQuery(con, "SELECT sqlite_version()")[[1L]]
  skip_if(utils::compareVersion(ver, "3.31.0") < 0L)
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  etl_run(f, v, con, "patients")
  DBI::dbExecute(con, "ALTER TABLE patients ADD COLUMN extra TEXT GENERATED ALWAYS AS (id) VIRTUAL")
  expect_error(etl_run(f, v, con, "patients"), "does not match")
  expect_error(etl_run(f, v, con, "patients", replace = TRUE), "does not match")
  expect_equal(ncol(DBI::dbReadTable(con, "patients")), 5L)
})

test_that("a schema change cannot silently break a dependent SQL view", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  old <- etl_run(f, v, con, "patients")
  DBI::dbExecute(con, 'CREATE VIEW "old view" AS SELECT gender FROM patients')
  DBI::dbExecute(con, "CREATE TEMP VIEW current_gender AS SELECT gender FROM patients")
  DBI::dbExecute(con, "CREATE VIEW unrelated AS SELECT * FROM absent")
  DBI::dbExecute(con, "CREATE VIEW ids AS SELECT id FROM patients")
  before <- DBI::dbReadTable(con, "old view")
  small <- jsonlite::parse_json(paste(readLines(v), collapse = "\n"), simplifyVector = FALSE)
  small$select[[1L]]$column <- small$select[[1L]]$column[1L]
  expect_error(etl_run(f, small, con, "patients", replace = TRUE), "invalidate")
  expect_identical(DBI::dbReadTable(con, "old view"), before)
  DBI::dbExecute(con, 'DROP VIEW "old view"')
  expect_error(etl_run(f, small, con, "patients", replace = TRUE), "invalidate")
  expect_identical(DBI::dbReadTable(con, "current_gender"), before)
  expect_identical(etl_checkpoint(con, "patients")$run_id, old$manifest$run_id)
  expect_equal(DBI::dbGetQuery(con, "PRAGMA legacy_alter_table")[[1L]], 0L)
  DBI::dbExecute(con, "DROP VIEW current_gender")
  expect_identical(etl_run(f, small, con, "patients", replace = TRUE)$status, "committed")
  expect_equal(nrow(DBI::dbReadTable(con, "ids")), 3L)
  expect_identical(DBI::dbListFields(con, "patients"), "id")
})

test_that("ignoring a checkpoint insert cannot leave untracked committed data", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  etl_run(f, v, con, "patients")
  before <- etl_checkpoint(con, "patients")
  previous <- DBI::dbReadTable(con, "patients")
  DBI::dbExecute(con, paste("CREATE TEMP TRIGGER ignore_checkpoint BEFORE INSERT",
                            "ON main._fhiretl_state BEGIN SELECT RAISE(IGNORE); END"))
  other <- local_test_file(one_patient)
  on.exit(unlink(other), add = TRUE)
  expect_error(etl_run(other, v, con, "patients", replace = TRUE), "not stored")
  expect_identical(etl_checkpoint(con, "patients"), before)
  expect_identical(DBI::dbReadTable(con, "patients"), previous)
  expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
})

test_that("checkpoint replacement cannot cascade into an audit table", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson")
  v <- fixture("patients-view.json")
  etl_run(f, v, con, "patients")
  before <- etl_checkpoint(con, "patients")
  DBI::dbExecute(con, paste("CREATE TABLE history (source TEXT REFERENCES",
                            "_FHIRETL_STATE(target) ON DELETE CASCADE)"))
  DBI::dbExecute(con, "INSERT INTO history SELECT 'patients' FROM patients")
  for (flag in 0:1) {
    DBI::dbExecute(con, paste("PRAGMA foreign_keys =", flag))
    expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
    expect_error(etl_run(f, v, con, "patients", batch_size = 1L, replace = TRUE),
                 "foreign key")
    expect_identical(DBI::dbReadTable(con, "history")$source, rep("patients", 3L))
    expect_identical(etl_checkpoint(con, "patients"), before)
  }
})

test_that("same-shape mutation is detected inside checkpoint replay", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson"); v <- fixture("patients-view.json")
  a <- etl_run(f, v, con, "patients")
  expect_match(a$manifest$content_sha256, "^[a-f0-9]{64}$")
  DBI::dbExecute(con, "UPDATE patients SET gender = 'other' WHERE gender = 'female'")
  expect_error(etl_run(f, v, con, "patients"), "content was changed")
  expect_error(etl_run(f, v, con, "patients", replace = TRUE), "content was changed")
  DBI::dbExecute(con, "UPDATE patients SET gender = 'female' WHERE gender = 'other'")
  expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
  # Rows are hashed in storage order, so reordering them is also a change.
  DBI::dbExecute(con, "CREATE TEMP TABLE copy AS SELECT * FROM patients ORDER BY id DESC")
  DBI::dbExecute(con, "DELETE FROM patients")
  DBI::dbExecute(con, "INSERT INTO patients SELECT * FROM copy")
  expect_error(etl_run(f, v, con, "patients"), "content was changed")
})
test_that("literal NDJSON and checkpoint paths fail closed", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  file <- local_test_file(one_patient)
  invalid <- local_test_file(file)
  on.exit(unlink(c(file, invalid)), add = TRUE)
  v <- fixture("patients-view.json")
  expect_error(etl_run(invalid, v, con, "patients"), "must be a JSON FHIR resource object")
  writeLines("https://example.invalid/resource", invalid)
  expect_error(etl_run(invalid, v, con, "patients"), "must be a JSON FHIR resource object")
  etl_run(file, v, con, "patients")
  DBI::dbExecute(con, "UPDATE _fhiretl_state SET manifest_json = ?", params = list(file))
  expect_error(etl_checkpoint(con, "patients"), "literal JSON")
})
test_that("SQLite analytic decimal storage explicitly is not exact", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  v <- list(resourceType = "ViewDefinition", resource = "Observation", status = "active",
            select = list(list(column = list(list(name = "value", path = "value.ofType(Quantity).value",
                                                  type = "decimal")))))
  p <- local_test_file('{"resourceType":"Observation","id":"demo","valueQuantity":{"value":9007199254740993.01}}')
  on.exit(unlink(p), add = TRUE)
  # Upstream view decimal and SQLite REAL are binary64; this analytics path
  # cannot guarantee original lexical precision. Exact source construction
  # is tested separately in the DBI preview.
  a <- etl_run(p, v, con, "observations")
  expect_identical(a$manifest$decimal_storage, "SQLite REAL (binary64; not exact)")
  expect_identical(DBI::dbGetQuery(con, "SELECT typeof(value) AS kind FROM observations")$kind, "real")
  expect_false(identical(DBI::dbGetQuery(con, "SELECT printf('%!.26g', value) AS txt FROM observations")$txt,
                         "9007199254740993.01"))
})

test_that("R4 special, abstract and unknown resource types are not flattened in generic ETL", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  file <- local_test_file(one_patient)
  on.exit(unlink(file), add = TRUE)
  v <- fixture("patients-view.json")
  for (kind in c("Bundle", "Binary", "Parameters", "Resource", "DomainResource", "NotAFhirType")) {
    writeLines(sprintf('{"resourceType":"%s","id":"demo"}', kind), file)
    expect_error(etl_run(file, v, con, "patients"), "known R4 row resource")
    expect_null(etl_checkpoint(con, "patients"))
  }
})
