test_that("structural preview plan is explicit and preserves existing R4 gate", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  pins <- c(fhirviews = paste(rep("a", 40), collapse = ""),
            fhirbuild = paste(rep("b", 40), collapse = ""))
  core <- paste(rep("c", 40), collapse = "")
  args <- list(con = con, query = "SELECT id FROM absent", resource = "Patient",
    fields = c(id = "id"), target_fhir_version = "5.0.0",
    model_directory = "nonexistent-model", source_scope = "demo-site-a",
    expected_engine_shas = pins, expected_core_sha = core)
  plan <- do.call(etl_preview_structural, args)
  expect_identical(plan$status, "dry-run")
  expect_identical(plan$target_fhir_version, "5.0.0")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(target_fhir_version = "0.0.82"))),
               "exact supported")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(resource = "Encounter"))),
               "Patient and Observation")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(fields = c(id = "id", name = "n")))),
               "release subset")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(source_scope = "hospital"))),
               "synthetic")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(target_fhir_version = "6.0.0"))),
               "exact supported")
  expect_error(etl_preview_fhir(con, "SELECT id FROM absent", NULL, target_fhir_version = "R5"),
               "Only FHIR R4")
})

test_that("release capability dry-run fails closed and preserves candidate mode", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  versions <- c(fhirviews = "0.5.1", fhirbuild = "0.2.0", fhircore = "0.1.0")
  pin <- paste0("sha256:", strrep("a", 64))
  args <- list(con = con, query = "SELECT id FROM absent", resource = "Patient",
    fields = c(id = "id"), target_fhir_version = "5.0.0",
    model_directory = "absent", source_scope = "demo-site-a",
    engine_mode = "release", expected_versions = versions, expected_model_manifest = pin)
  plan <- do.call(etl_preview_structural, args)
  expect_identical(plan$status, "dry-run")
  expect_identical(plan$expected_versions, versions)
  expect_identical(plan$expected_model_manifest, pin)
  corrected <- versions
  corrected[["fhirviews"]] <- "0.6.0"
  expect_identical(do.call(etl_preview_structural, modifyList(args, list(expected_versions = corrected)))$expected_versions, corrected)
  expect_identical(do.call(etl_preview_structural, modifyList(args, list(expected_versions = rev(corrected))))$expected_versions, corrected)
  for (unreviewed in c("0.6.0.9000", "0.6.1", "0.5.0")) {
    wrong <- corrected; wrong[["fhirviews"]] <- unreviewed
    expect_error(do.call(etl_preview_structural, modifyList(args, list(expected_versions = wrong))), "exact supported")
  }
  wrong <- corrected; wrong[["fhircore"]] <- "0.1.1"
  expect_error(do.call(etl_preview_structural, modifyList(args, list(expected_versions = wrong))), "exact supported")
  wrong <- corrected; wrong[["fhirbuild"]] <- "0.2.1"
  expect_error(do.call(etl_preview_structural, modifyList(args, list(expected_versions = wrong))), "exact supported")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(expected_versions = c(fhirviews = "0.5.2")))), "exact supported")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(expected_model_manifest = "bad"))), "exact model manifest")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(expected_engine_shas = c(fhirviews = strrep("a", 40))))), "Do not mix")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(engine_mode = "candidate"))), "require release mode")
  expect_error(do.call(etl_preview_structural, modifyList(args, list(engine_mode = "other"))), "candidate or release")
})

test_that("identities outside the synthetic convention are explained", {
  check <- fhiretl:::.structural_demo_ids
  expect_true(check(list(id = "DEMO-1")))
  expect_true(check(list(id = "DEMO-1", subject = list(reference = "Patient/DEMO-2"))))
  for (bad in list(list(id = "p1"), list(id = "demo-1"), list(id = "DEMO-"),
                   list(id = "DEMO-1", subject = list(reference = "Patient/p2")))) {
    expect_error(check(bad), "Synthetic ids must be DEMO-", class = "fhiretl_error")
  }
})
