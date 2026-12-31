library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_STRUCTURAL_TEST") == "1")
pins <- c(fhirviews = "672ada20e29a878cd34ea05a5efcc4d6674c1f09",
          fhirbuild = "aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3")
core_pin <- "05c2a73b8d82678a2fbaabf9ca66baee63d4e351"
for (p in names(pins)) stopifnot(identical(utils::packageDescription(p)[["RemoteSha"]], pins[[p]]))
stopifnot(identical(utils::packageDescription("fhircore")[["RemoteSha"]], core_pin))
versions <- c("4.3.0", "5.0.0")
model_root <- Sys.getenv("FHIRETL_STRUCTURAL_MODELS")
stopifnot(dir.exists(model_root))
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
tryCatch({
  DBI::dbWriteTable(con, "patients", data.frame(id = c("DEMO-P1", "DEMO-P2"),
    active_text = c("true", "false"), gender = c("female", "unknown"),
    birth = c("2000-02-29", "2001-01-01")))
  DBI::dbWriteTable(con, "observations", data.frame(id = c("DEMO-O1", "DEMO-O2"),
    status = c("final", "corrected"), code_text = c("Synthetic A", "Synthetic B"),
    integer_text = c("7", "8"), patient_ref = c("Patient/DEMO-P1", "Patient/DEMO-P2")))
  for (version in versions) {
    directory <- file.path(model_root, version)
    call <- function(query, resource, fields, ..., scope = "demo-site-a") {
      etl_preview_structural(con, query, resource, fields, version, directory, scope,
        pins, core_pin, dry_run = FALSE, ...)
    }
    pq <- "SELECT id, active_text, gender, birth FROM patients ORDER BY id"
    pm <- c(id = "id", active = "active_text", gender = "gender", birthDate = "birth")
    p <- call(pq, "Patient", pm, batch_size = 1L, max_rows = 2L, include_resources = TRUE)
    stopifnot(p$manifest$resources == 2L, p$manifest$source_rows == 2L, p$batches == 2L,
              identical(p$manifest$target_fhir_version, version),
              p$manifest$clinical_validation == "not_attempted")
    patients <- lapply(p$resource_json, jsonlite::parse_json, simplifyVector = FALSE)
    stopifnot(identical(patients[[1]]$id, "DEMO-P1"), isTRUE(patients[[1]]$active),
              identical(patients[[2]]$active, FALSE), identical(patients[[1]]$birthDate, "2000-02-29"))
    replay <- call(pq, "Patient", pm, batch_size = 2L, previous = p$manifest)
    stopifnot(replay$reconciliation == "identical")
    oq <- if (version == "5.0.0")
      "SELECT id, status, code_text, integer_text, patient_ref FROM observations ORDER BY id" else
      "SELECT id, status, code_text, integer_text FROM observations ORDER BY id"
    om <- c(id = "id", status = "status", "code.text" = "code_text", valueInteger = "integer_text")
    if (version == "5.0.0") om <- c(om, "subject.reference" = "patient_ref")
    o <- call(oq, "Observation", om, max_rows = 2L, include_resources = TRUE)
    obs <- lapply(o$resource_json, jsonlite::parse_json, simplifyVector = FALSE)
    stopifnot(o$manifest$resources == 2L, o$manifest$source_rows == 2L,
      identical(obs[[1]]$code$text, "Synthetic A"), obs[[1]]$valueInteger == 7L,
      obs[[2]]$valueInteger == 8L, identical(obs[[2]]$status, "corrected"))
    if (version == "5.0.0") stopifnot(identical(obs[[1]]$subject$reference, "Patient/DEMO-P1"))
    else stopifnot(is.null(obs[[1]]$subject))
    over <- tryCatch(call(pq, "Patient", pm, max_rows = 1L), error = identity)
    stopifnot(inherits(over, "fhiretl_error"), grepl("row limit", conditionMessage(over)))
    duplicate <- tryCatch(call("SELECT 'DEMO-X' AS id FROM patients", "Patient", c(id = "id")),
                           error = identity)
    stopifnot(inherits(duplicate, "fhiretl_error"), grepl("one-to-one", conditionMessage(duplicate)))
    invalid <- tryCatch(call("SELECT id, 'TRUE' AS active_text, gender, birth FROM patients ORDER BY id",
                             "Patient", pm), error = identity)
    stopifnot(inherits(invalid, "fhiretl_error"), grepl("true or false", conditionMessage(invalid)))
    wrong_scope <- tryCatch(call(pq, "Patient", pm, scope = "demo-site-b", previous = p$manifest),
                            error = identity)
    stopifnot(inherits(wrong_scope, "fhiretl_error"), grepl("scope", conditionMessage(wrong_scope)))
    invalid_status <- tryCatch(call("SELECT id, 'not-status' AS status, code_text FROM observations",
      "Observation", c(id = "id", status = "status", "code.text" = "code_text")), error = identity)
    stopifnot(inherits(invalid_status, "fhiretl_error"), grepl("assembly rejected", conditionMessage(invalid_status)))
    if (version == "4.3.0") {
      badmap <- tryCatch(call(oq, "Observation", c(om, "subject.reference" = "patient_ref")), error = identity)
      stopifnot(inherits(badmap, "fhiretl_error"), grepl("release subset", conditionMessage(badmap)))
    }
    stopifnot(DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM patients")$n == 2L)
    cat("VERSIONED STRUCTURAL PREVIEW", version, "model manifest", p$manifest$model_manifest,
        "Patient=2 Observation=2; IDs, typed mappings, exact pins, scoped replay, bounds and rejection: PASS\n")
  }
}, finally = DBI::dbDisconnect(con))
