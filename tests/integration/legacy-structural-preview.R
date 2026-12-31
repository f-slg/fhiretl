# Selected structural ETL cases on exact official legacy/snapshot model bytes.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_STRUCTURAL_TEST") == "1")
pins <- c(fhirviews = "672ada20e29a878cd34ea05a5efcc4d6674c1f09",
          fhirbuild = "aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3")
core_pin <- "05c2a73b8d82678a2fbaabf9ca66baee63d4e351"
for (p in names(pins)) stopifnot(identical(utils::packageDescription(p)[["RemoteSha"]], pins[[p]]))
stopifnot(identical(utils::packageDescription("fhircore")[["RemoteSha"]], core_pin))
versions <- c("1.0.2", "3.0.2", "6.0.0-snapshot1")
model_root <- Sys.getenv("FHIRETL_STRUCTURAL_MODELS")
stopifnot(dir.exists(model_root))
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
tryCatch({
  DBI::dbWriteTable(con, "patients", data.frame(id = c("DEMO-P1", "DEMO-P2"),
    active_text = c("true", "false"), gender = c("female", "unknown"),
    birth = c("2000-02-29", "2001-01-01")))
  DBI::dbWriteTable(con, "observations", data.frame(id = c("DEMO-O1", "DEMO-O2"),
    stage = c("final", "amended"), code_text = c("Synthetic A", "Synthetic B"),
    value_text = c("Synthetic one", "Synthetic two"), comment_text = c("Example A", "Example B"),
    bool_text = c("true", "false"), integer_text = c("7", "8"),
    organizer_text = c("false", "false"), reason_text = c("Synthetic A", "Synthetic B")))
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
              identical(p$manifest$target_fhir_version, version), p$manifest$clinical_validation == "not_attempted")
    pr <- lapply(p$resource_json, jsonlite::parse_json, simplifyVector = FALSE)
    stopifnot(identical(pr[[1]]$id, "DEMO-P1"), isTRUE(pr[[1]]$active),
              identical(pr[[2]]$active, FALSE), identical(pr[[1]]$birthDate, "2000-02-29"))
    stopifnot(call(pq, "Patient", pm, batch_size = 2L, previous = p$manifest)$reconciliation == "identical")
    if (version == "1.0.2") {
      oq <- "SELECT id, stage, code_text, value_text, comment_text FROM observations ORDER BY id"
      om <- c(id = "id", status = "stage", "code.text" = "code_text",
              valueString = "value_text", comments = "comment_text")
    } else if (version == "3.0.2") {
      oq <- "SELECT id, stage, code_text, bool_text, comment_text FROM observations ORDER BY id"
      om <- c(id = "id", status = "stage", "code.text" = "code_text",
              valueBoolean = "bool_text", comment = "comment_text")
    } else {
      oq <- paste("SELECT id, CASE WHEN id = 'DEMO-O2' THEN 'appended' ELSE stage END AS stage,",
        "code_text, integer_text, organizer_text, reason_text FROM observations ORDER BY id")
      om <- c(id = "id", status = "stage", "code.text" = "code_text",
              valueInteger = "integer_text", organizer = "organizer_text", "statusReason.text" = "reason_text")
    }
    a <- call(oq, "Observation", om, batch_size = 1L, max_rows = 2L, include_resources = TRUE)
    rows <- lapply(a$resource_json, jsonlite::parse_json, simplifyVector = FALSE)
    stopifnot(a$manifest$resources == 2L, a$manifest$source_rows == 2L,
              identical(rows[[1]]$code$text, "Synthetic A"))
    if (version == "1.0.2") {
      stopifnot(identical(rows[[1]]$valueString, "Synthetic one"), identical(rows[[2]]$comments, "Example B"))
    } else if (version == "3.0.2") {
      stopifnot(isTRUE(rows[[1]]$valueBoolean), identical(rows[[2]]$valueBoolean, FALSE),
                identical(rows[[2]]$comment, "Example B"))
    } else {
      stopifnot(rows[[1]]$valueInteger == 7L, identical(rows[[1]]$organizer, FALSE),
                identical(rows[[2]]$status, "appended"),
                identical(rows[[1]]$statusReason$text, "Synthetic A"),
                identical(a$manifest$release_stability, "experimental_ballot_snapshot"))
    }
    stopifnot(call(oq, "Observation", om, batch_size = 2L, previous = a$manifest)$reconciliation == "identical")
    over <- tryCatch(call(pq, "Patient", pm, max_rows = 1L), error = identity)
    stopifnot(inherits(over, "fhiretl_error"), grepl("row limit", conditionMessage(over)))
    byte <- tryCatch(call(pq, "Patient", pm,
      byte_limits = c(field = 3, document = 1000, batch = 1000, total = 1000)), error = identity)
    stopifnot(inherits(byte, "fhiretl_error"), byte$phase == "budget")
    wrong <- tryCatch(call(oq, "Observation", c(om, "subject.reference" = "patient_ref")),
                      error = identity)
    stopifnot(inherits(wrong, "fhiretl_error"), grepl("release subset", conditionMessage(wrong)))
    bad_status <- tryCatch(call("SELECT id, 'not-status' AS stage, code_text FROM observations",
      "Observation", c(id = "id", status = "stage", "code.text" = "code_text")), error = identity)
    stopifnot(inherits(bad_status, "fhiretl_error"), grepl("assembly rejected", conditionMessage(bad_status)))
    if (version == "1.0.2") {
      corrected <- tryCatch(call("SELECT id, 'corrected' AS stage, code_text FROM observations",
        "Observation", c(id = "id", status = "stage", "code.text" = "code_text")), error = identity)
      stopifnot(inherits(corrected, "fhiretl_error"))
    }
    cat("VERSIONED STRUCTURAL PREVIEW", version, "model", p$manifest$model_manifest,
        "Patient=2 Observation=2; release-specific field/status, scoped replay, row/byte bounds and rejection: PASS\n")
  }
}, finally = DBI::dbDisconnect(con))
