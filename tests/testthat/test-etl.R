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

test_that("same-shape mutation is detected inside checkpoint replay", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  f <- fixture("patients.ndjson"); v <- fixture("patients-view.json")
  a <- etl_run(f, v, con, "patients")
  expect_match(a$manifest$content_sha256, "^[a-f0-9]{64}$")
  DBI::dbExecute(con, "UPDATE patients SET gender = 'other' WHERE gender = 'female'")
  expect_error(etl_run(f, v, con, "patients"), "content does not match")
  expect_error(etl_run(f, v, con, "patients", replace = TRUE), "content does not match")
  DBI::dbExecute(con, "UPDATE patients SET gender = 'female' WHERE gender = 'other'")
  expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
  # Physical order changes are not logical changes.
  DBI::dbExecute(con, "CREATE TEMP TABLE copy AS SELECT * FROM patients ORDER BY id DESC")
  DBI::dbExecute(con, "DELETE FROM patients")
  DBI::dbExecute(con, "INSERT INTO patients SELECT * FROM copy")
  expect_identical(etl_run(f, v, con, "patients")$status, "unchanged")
})
test_that("literal NDJSON and checkpoint paths fail closed", {
  con <- test_connection()
  on.exit(DBI::dbDisconnect(con))
  file <- local_test_file(one_patient)
  invalid <- local_test_file(file)
  on.exit(unlink(c(file, invalid)), add = TRUE)
  v <- fixture("patients-view.json")
  expect_error(etl_run(invalid, v, con, "patients"), "literal JSON")
  writeLines("https://example.invalid/resource", invalid)
  expect_error(etl_run(invalid, v, con, "patients"), "literal JSON")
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
