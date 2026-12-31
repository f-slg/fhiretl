library(fhiretl)
versions <- c(fhirviews = Sys.getenv("FHIRETL_RELEASE_VIEWS", "0.5.1"), fhirbuild = "0.2.0", fhircore = "0.1.0")
stopifnot(versions[["fhirviews"]] %in% c("0.5.1","0.6.0"))
for (pkg in names(versions)) {
  stopifnot(identical(as.character(packageVersion(pkg)), versions[[pkg]]))
  stopifnot(is.null(utils::packageDescription(pkg)[["RemoteSha"]]),
            is.null(utils::packageDescription(pkg)[["GithubSHA1"]]))
}
model <- Sys.getenv("FHIRETL_RELEASE_R5_DIRECTORY")
pin <- "sha256:f5f9b92e2c9556f82891795bf0d18b870019a4e296ea8b3d456efd440f95b2e1"
stopifnot(dir.exists(model))
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
tryCatch({
  DBI::dbWriteTable(con, "p", data.frame(id = c("DEMO-P1","DEMO-P2"), active_text = c("true","false")))
  args <- list(con = con, query = "SELECT id, active_text FROM p ORDER BY id",
    resource = "Patient", fields = c(id = "id", active = "active_text"),
    target_fhir_version = "5.0.0", model_directory = model, source_scope = "demo-release",
    engine_mode = "release", expected_versions = versions,
    expected_model_manifest = pin, dry_run = FALSE, include_resources = TRUE)
  result <- do.call(etl_preview_structural, args)
  stopifnot(result$manifest$resources == 2, result$manifest$model_manifest == pin,
            result$manifest$clinical_validation == "not_attempted",
            identical(result$manifest$engines$fhircore$sha, NA_character_))
  patients <- lapply(result$resource_json, jsonlite::parse_json, simplifyVector = FALSE)
  stopifnot(identical(patients[[1]]$id,"DEMO-P1"),
            isTRUE(patients[[1]]$active), identical(patients[[2]]$active,FALSE))
  replay <- do.call(etl_preview_structural, c(args, list(previous = result$manifest)))
  stopifnot(replay$reconciliation == "identical")
  wrong <- args
  wrong$expected_model_manifest <- paste0("sha256:", strrep("0",64))
  wrong$query <- "SELECT id, active_text FROM absent"
  fail <- tryCatch(do.call(etl_preview_structural, wrong), error = identity)
  stopifnot(inherits(fail,"fhiretl_error"), grepl("model", conditionMessage(fail), ignore.case=TRUE))
  candidate <- args
  candidate$engine_mode <- "candidate"
  candidate$expected_versions <- NULL
  candidate$expected_model_manifest <- NULL
  candidate$expected_engine_shas <- c(fhirviews = strrep("a",40), fhirbuild = strrep("b",40))
  candidate$expected_core_sha <- strrep("c",40)
  fail <- tryCatch(do.call(etl_preview_structural, candidate), error = identity)
  stopifnot(inherits(fail,"fhiretl_error"), grepl("SHA", conditionMessage(fail)))
  stopifnot(all(vapply(result$manifest$engines,function(e) identical(e$sha,NA_character_),logical(1))))
  old <- args
  old$expected_versions[["fhirviews"]] <- if (versions[["fhirviews"]]=="0.6.0") "0.5.1" else "0.6.0"
  old$query <- "SELECT id, active_text FROM absent"
  fail <- tryCatch(do.call(etl_preview_structural, old), error = identity)
  stopifnot(inherits(fail,"fhiretl_error"), grepl("Installed engine", conditionMessage(fail), fixed=TRUE))
  wrongdev <- args
  wrongdev$expected_versions[["fhirviews"]] <- "0.6.0.9000"
  fail <- tryCatch(do.call(etl_preview_structural, wrongdev), error = identity)
  stopifnot(inherits(fail,"fhiretl_error"), grepl("exact supported", conditionMessage(fail), fixed=TRUE))
  r4 <- etl_preview_fhir(con,"SELECT id FROM p ORDER BY id",fhirbuild::build_mapping("Patient",fields=c(id="id")),max_rows=2L,dry_run=FALSE,include_bundle=TRUE)
  stopifnot(r4$manifest$resources==2L, r4$manifest$target_fhir_version=="4.0.1")
  cat("RELEASE STRUCTURAL R5: 2 synthetic Patients; replay; model mismatch and candidate SHA refusal; no RemoteSha: PASS ",versions[["fhirviews"]],"\n",sep="")
  cat("RELEASE R4 PREVIEW and exact old/new mismatch and unreviewed dev refusal: PASS\n")
}, finally=DBI::dbDisconnect(con))
