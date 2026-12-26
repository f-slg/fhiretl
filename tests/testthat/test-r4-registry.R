# Frozen standard type names from pinned candidate. Generate synthetic common
# resource elements for each type and execute the actual projection, SQLite
# publication and checkpoint path. Not complete FHIR-valid clinical records.
registry_names <- function() {
  loc <- system.file("extdata", "r4-resource-types-143.txt", package = "fhiretl")
  readLines(loc, warn = FALSE, encoding = "UTF-8")
}

registry_view <- function(kind) {
  list(resourceType = "ViewDefinition", status = "active", resource = kind,
       select = list(list(column = list(
         list(name = "id", path = "id", type = "id"),
         list(name = "version_id", path = "meta.versionId", type = "id")
       ))))
}

registry_object <- function(kind, id, version_id) {
  as.character(jsonlite::toJSON(
    list(resourceType = kind, id = id, meta = list(versionId = version_id)),
    auto_unbox = TRUE))
}

test_that("frozen registry is the complete 143-type candidate set", {
  kinds <- registry_names()
  expect_length(kinds, 143L)
  expect_equal(length(unique(kinds)), 143L)
  expect_true(all(grepl("^[A-Z][A-Za-z0-9]*$", kinds)))
  expect_false(any(c("Bundle", "Binary", "Parameters", "Resource", "DomainResource") %in% kinds))
  exports <- getNamespaceExports("fhirviews")
  expected_sha <- Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA", unset = "")
  if (nzchar(expected_sha)) {
    expect_identical(fhiretl:::.fhirviews_revision(), expected_sha)
    expect_true("fhir_mapping_resources" %in% exports)
  }
  # The released 0.5.1 lacks the expanded mapping registry; the frozen names
  # still exercise its generic R4 read path without requiring that API.
  if ("fhir_mapping_resources" %in% exports) {
    registered <- getExportedValue("fhirviews", "fhir_mapping_resources")()
    expect_setequal(as.character(registered$resource), kinds)
  }
})

test_that("every frozen R4 type projects and publishes common elements", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  expected_sha <- Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA", unset = "")
  input <- tempfile(fileext = ".ndjson")
  on.exit(unlink(input), add = TRUE)
  kinds <- registry_names()

  for (i in seq_along(kinds)) {
    kind <- kinds[[i]]
    id <- paste0("synthetic-", i)
    version <- "v1"
    table <- sprintf("r4_%03d", i)
    distractor <- if (kind == "Patient") "Observation" else "Patient"
    # A matching object, a different type, one resource per physical batch.
    writeLines(c(registry_object(kind, id, version),
                 registry_object(distractor, "unselected", "v2")), input)
    view <- registry_view(kind)
    loaded <- etl_run(input, view, con, table, batch_size = 1L)
    checked <- DBI::dbReadTable(con, table)
    expect_identical(loaded$status, "committed", info = kind)
    expect_equal(nrow(checked), 1L, info = kind)
    expect_identical(checked$id, id, info = kind)
    expect_identical(checked$version_id, version, info = kind)
    expect_identical(loaded$manifest$resource, kind, info = kind)
    expect_equal(loaded$manifest$resources, 2, info = kind)
    expect_equal(loaded$manifest$rows, 1, info = kind)
    expect_equal(loaded$manifest$blocks, 2L, info = kind)
    expect_identical(etl_checkpoint(con, table)$run_id,
                     loaded$manifest$run_id, info = kind)
    if (nzchar(expected_sha)) {
      expect_identical(loaded$manifest$fhirviews_git_sha, expected_sha, info = kind)
    }
    repeat_load <- etl_run(input, view, con, table, batch_size = 1L)
    expect_identical(repeat_load$status, "unchanged", info = kind)
    expect_identical(repeat_load$manifest$run_id,
                     loaded$manifest$run_id, info = kind)
  }
  expect_false("_fhiretl_stage" %in% DBI::dbListTables(con))
})

test_that("mixed typed resource-specific views reconcile actual FHIRPath outputs", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  source <- tempfile(fileext = ".ndjson")
  on.exit(unlink(source), add = TRUE)

  inputs <- list(
    list(resourceType = "Patient", id = "p1", active = TRUE),
    list(resourceType = "Encounter", id = "e1", status = "finished",
         subject = list(reference = "Patient/p1")),
    list(resourceType = "Observation", id = "o1", status = "final",
         subject = list(reference = "Patient/p1"),
         code = list(text = "Synthetic quantity"),
         valueQuantity = list(value = 7.5, unit = "mg")),
    list(resourceType = "Observation", id = "o2", status = "preliminary",
         code = list(text = "Synthetic preliminary"),
         valueQuantity = list(value = 99.9, unit = "mg")),
    list(resourceType = "MedicationRequest", id = "m1", status = "active",
         intent = "order", subject = list(reference = "Patient/p1")),
    list(resourceType = "DiagnosticReport", id = "d1", status = "final",
         code = list(text = "Synthetic report"), subject = list(reference = "Patient/p1"))
  )
  writeLines(vapply(inputs, function(x) as.character(jsonlite::toJSON(
    x, auto_unbox = TRUE)), character(1)), source)
  view <- list(resourceType = "ViewDefinition", status = "active",
               resource = "Observation",
               where = list(list(path = "status = 'final'")),
               select = list(list(column = list(
                 list(name = "id", path = "id", type = "id"),
                 list(name = "subject", path = "subject.reference", type = "string"),
                 list(name = "value", path = "value.ofType(Quantity).value", type = "decimal"),
                 list(name = "unit", path = "value.ofType(Quantity).unit", type = "string")
               ))))
  result <- etl_run(source, view, con, "observations", batch_size = 2L)
  rows <- DBI::dbReadTable(con, "observations")
  expect_equal(result$manifest$resources, length(inputs))
  expect_equal(nrow(rows), 1L)
  expect_identical(rows$id, "o1")
  expect_identical(rows$subject, "Patient/p1")
  expect_equal(rows$value, 7.5)
  expect_identical(rows$unit, "mg")
})
