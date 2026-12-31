# Explicit synthetic integration test, not an exported destination API.
# Informed by fhirviews' data-raw/ciclo-servidor.R and probar-hapi.sh at
# 672ada20e29a878cd34ea05a5efcc4d6674c1f09. No runtime caller-provided URL.
library(fhiretl)
stopifnot(Sys.getenv("GITHUB_ACTIONS") == "true", Sys.getenv("FHIRETL_HAPI_TEST") == "1")
cid <- Sys.getenv("FHIRETL_HAPI_CONTAINER")
marker <- Sys.getenv("FHIRETL_HAPI_MARKER")
base <- Sys.getenv("FHIRETL_HAPI_ENDPOINT")
image <- "docker.io/hapiproject/hapi:v8.12.0-2@sha256:0ff86aac4c7bd13a1ee226444a70263bb46ed1c28ef543c30a44f865b80ca04e"
stopifnot(grepl("^[a-f0-9]{64}$", cid), grepl("^[a-f0-9]{32}$", marker),
          grepl("^http://127\\.0\\.0\\.1:[0-9]+/fhir$", base))
# Verify the live container identity, image, generated label, and loopback
# port binding before any client connection or FHIR write. No host mounts.
inspect <- function() {
  raw <- system2("docker", c("inspect", cid), stdout = TRUE, stderr = FALSE)
  d <- jsonlite::parse_json(paste(raw, collapse = "\n"), simplifyVector = FALSE)[[1L]]
  binding <- d[["NetworkSettings"]][["Ports"]][["8080/tcp"]]
  stopifnot(identical(d[["Id"]], cid), isTRUE(d[["State"]][["Running"]]),
            identical(d[["Config"]][["Image"]], image),
            identical(d[["Config"]][["Labels"]][["fhiretl.synthetic.marker"]], marker),
            length(binding) == 1L, identical(binding[[1L]][["HostIp"]], "127.0.0.1"),
            identical(base, paste0("http://127.0.0.1:", binding[[1L]][["HostPort"]], "/fhir")),
            !any(vapply(d[["Mounts"]], function(m) identical(m[["Type"]], "bind"), logical(1))))
}
inspect()
for (pkg in c("fhirviews", "fhirbuild")) {
  expected <- Sys.getenv(paste0("FHIRETL_EXPECT_", toupper(pkg), "_SHA"))
  got <- utils::packageDescription(pkg)[["RemoteSha"]]
  stopifnot(grepl("^[a-f0-9]{40}$", expected), identical(expected, got))
}
capraw <- system2("curl", c("--noproxy", shQuote("*"), "--fail", "--silent", "--max-time", "5", paste0(base, "/metadata")), stdout = TRUE)
metadata <- jsonlite::parse_json(paste(capraw, collapse = "\n"), simplifyVector = FALSE)
stopifnot(identical(metadata[["resourceType"]], "CapabilityStatement"), identical(metadata[["fhirVersion"]], "4.0.1"),
          any(vapply(metadata[["rest"]], function(r) identical(r[["mode"]], "server") &&
            any(vapply(r[["interaction"]], function(i) identical(i[["code"]], "transaction"), logical(1))), logical(1))))
cat("Pinned HAPI reported software version:", metadata[["software"]][["version"]], "FHIR:", metadata[["fhirVersion"]], "\n")
con <- fhirviews::fhir_connect(base)
# Only inspect this disposable endpoint; no supplied URLs/references.
cap <- fhirviews::fhir_capabilities(con)
stopifnot(nrow(cap) > 10L)

# Fictional eligibility denominator defined at source, not inferred from FHIR
# dose records. Patient identifiers are random per isolated CI container.
patients <- paste0("demo-p", 1:3, "-", marker)
enc_id <- paste0("demo-e-", marker)
obs_id <- paste0("demo-o-", marker)
report_id <- paste0("demo-d-", marker)
vacc_ids <- paste0("demo-v", 1:2, "-", marker)
system <- "https://example.invalid/synthetic-cohort"
start <- "2026-01-15T09:00:00Z"
end <- "2026-01-15T10:00:00Z"
notified <- "2026-01-15T09:30:00Z"
dose_date <- "2026-01-16T08:00:00Z"
source <- function(data, type, fields, constants = list(), references = NULL) {
  args <- list(type, fields = fields, constants = constants)
  if (!is.null(references)) args$references <- references
  fhirbuild::build_source(data, do.call(fhirbuild::build_mapping, args))
}
p <- source(data.frame(id = patients, ident = patients), "Patient",
  c(id = "id", "identifier[0].value" = "ident"),
  list("identifier[0].system" = system))
e <- source(data.frame(id = enc_id, patient = patients[1]), "Encounter",
  c(id = "id", "subject.reference" = "patient"),
  list(status = "finished", "class.system" = "http://terminology.hl7.org/CodeSystem/v3-ActCode",
       "class.code" = "AMB", "period.start" = start, "period.end" = end),
  c("subject.reference" = "Patient"))
o <- source(data.frame(id = obs_id, patient = patients[1], encounter = enc_id), "Observation",
  c(id = "id", "subject.reference" = "patient", "encounter.reference" = "encounter"),
  list(status = "final", "code.text" = "Synthetic notification observation",
       effectiveDateTime = notified, "valueCodeableConcept.text" = "Synthetic signal"),
  c("subject.reference" = "Patient", "encounter.reference" = "Encounter"))
d <- source(data.frame(id = report_id, patient = patients[1], encounter = enc_id, observation = obs_id),
  "DiagnosticReport", c(id = "id", "subject.reference" = "patient",
    "encounter.reference" = "encounter", "result[0].reference" = "observation"),
  list(status = "final", "code.text" = "Synthetic diagnostic report", effectiveDateTime = notified),
  c("subject.reference" = "Patient", "encounter.reference" = "Encounter",
    "result[0].reference" = "Observation"))
v1 <- source(data.frame(id = vacc_ids[1], patient = patients[1]), "Immunization",
  c(id = "id", "patient.reference" = "patient"),
  list(status = "completed", "vaccineCode.coding[0].system" = "http://hl7.org/fhir/sid/cvx",
       "vaccineCode.coding[0].code" = "141", occurrenceDateTime = dose_date),
  c("patient.reference" = "Patient"))
v2 <- source(data.frame(id = vacc_ids[2], patient = patients[2]), "Immunization",
  c(id = "id", "patient.reference" = "patient"),
  list(status = "not-done", "statusReason.text" = "Synthetic deferred dose",
       "vaccineCode.coding[0].system" = "http://hl7.org/fhir/sid/cvx",
       "vaccineCode.coding[0].code" = "141", occurrenceDateTime = dose_date),
  c("patient.reference" = "Patient"))
graph <- fhirbuild::build_graph(list(patients = p, encounter = e, notification = o,
                                    report = d, completed = v1, deferred = v2))
fixture <- tempfile(fileext = ".ndjson")
output <- tempfile(fileext = ".ndjson")
fhirbuild::build_write(graph, fixture)
resources <- fhirviews::fhir_resources(fixture)
stopifnot(length(resources) == 8L)
inspect()
sent <- fhirviews::fhir_upload(con, resources, type = "transaction", method = "PUT", progress = FALSE)
stopifnot(length(sent$ok) == 8L, all(sent$ok))
types <- c(rep("Patient", 3), "Encounter", "Observation", "DiagnosticReport", rep("Immunization", 2))
ids <- c(patients, enc_id, obs_id, report_id, vacc_ids)
received <- Map(function(type, id) fhirviews::fhir_read(con, type, id), types, ids)
stopifnot(identical(unname(vapply(received, function(r) r[["id"]], character(1))), ids),
          identical(unname(vapply(received, function(r) r[["resourceType"]], character(1))), types))
utc_matches <- function(x, expected) {
  is.character(x) && length(x) == 1L &&
    identical(sub("(Z|\\+00:00)$", "", x), sub("Z$", "", expected)) &&
    grepl("(Z|\\+00:00)$", x)
}
for (i in seq_len(3L)) stopifnot(
  identical(received[[i]][["identifier"]][[1L]][["system"]], system),
  identical(received[[i]][["identifier"]][[1L]][["value"]], patients[i]))
stopifnot(identical(received[[4]][["subject"]][["reference"]], paste0("Patient/", patients[1])),
          utc_matches(received[[4]][["period"]][["start"]], start),
          utc_matches(received[[4]][["period"]][["end"]], end),
          identical(received[[5]][["subject"]][["reference"]], paste0("Patient/", patients[1])),
          identical(received[[5]][["encounter"]][["reference"]], paste0("Encounter/", enc_id)),
          utc_matches(received[[5]][["effectiveDateTime"]], notified),
          identical(received[[6]][["subject"]][["reference"]], paste0("Patient/", patients[1])),
          identical(received[[6]][["encounter"]][["reference"]], paste0("Encounter/", enc_id)),
          identical(received[[6]][["result"]][[1L]][["reference"]], paste0("Observation/", obs_id)),
          utc_matches(received[[6]][["effectiveDateTime"]], notified),
          identical(received[[7]][["patient"]][["reference"]], paste0("Patient/", patients[1])),
          identical(received[[8]][["patient"]][["reference"]], paste0("Patient/", patients[2])),
          identical(received[[7]][["status"]], "completed"),
          identical(received[[8]][["status"]], "not-done"),
          utc_matches(received[[7]][["occurrenceDateTime"]], dose_date),
          utc_matches(received[[8]][["occurrenceDateTime"]], dose_date))
raw <- unlist(Map(function(type, id)
  attr(fhirviews::fhir_read(con, type, id, as_resources = TRUE), "fuente"), types, ids), use.names = FALSE)
stopifnot(length(raw) == 8L)
writeLines(gsub("[\r\n]", "", raw), output, useBytes = TRUE)
dbc <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
tryCatch({
  view <- function(type, fields) list(resourceType = "ViewDefinition", resource = type, status = "active",
    select = list(list(column = unname(Map(function(name, path) list(name = name, path = path, type = "string"),
                                   names(fields), unname(fields))))))
  pview <- view("Patient", c(id = "id"))
  oview <- view("Observation", c(id = "id", patient = "subject.reference", encounter = "encounter.reference"))
  eview <- view("Encounter", c(id = "id", patient = "subject.reference"))
  dview <- view("DiagnosticReport", c(id = "id", observation = "result.first().reference"))
  vview <- view("Immunization", c(id = "id", patient = "patient.reference", status = "status"))
  for (pair in list(list(pview, "patient"), list(oview, "notification"), list(eview, "encounter"),
                    list(dview, "report"), list(vview, "vaccination"))) {
    a <- etl_run(output, pair[[1L]], dbc, pair[[2L]])
    stopifnot(a$manifest$resources == 8L,
              identical(etl_run(output, pair[[1L]], dbc, pair[[2L]])$status, "unchanged"))
  }
  cohort <- DBI::dbReadTable(dbc, "patient")
  events <- DBI::dbReadTable(dbc, "notification")
  reports <- DBI::dbReadTable(dbc, "report")
  encounters <- DBI::dbReadTable(dbc, "encounter")
  vaccines <- DBI::dbReadTable(dbc, "vaccination")
  eligible <- paste0("Patient/", cohort$id)
  done <- unique(vaccines$patient[vaccines$status == "completed"])
  not_done <- unique(vaccines$patient[vaccines$status == "not-done"])
  no_record <- setdiff(eligible, unique(vaccines$patient))
  stopifnot(length(unique(eligible)) == 3L, setequal(cohort$id, patients),
    nrow(events) == 1L, nrow(encounters) == 1L, nrow(reports) == 1L,
    identical(events$patient, paste0("Patient/", patients[1])),
    identical(events$encounter, paste0("Encounter/", enc_id)),
    identical(reports$observation, paste0("Observation/", obs_id)),
    length(done) == 1L, length(not_done) == 1L, length(no_record) == 1L,
    nrow(vaccines) == 2L, all(vaccines$patient %in% eligible),
    length(intersect(done, not_done)) == 0L)
  cat("SYNTHETIC surveillance: observations=1 encounters=1 diagnostic_reports=1 notified_people=1; NOT confirmed cases/incidence\n")
  cat("SYNTHETIC vaccination cohort: eligible=3 completed=1 not_done=1 no_record=1; completed/eligible=1/3 (illustrative cohort only)\n")
}, finally = DBI::dbDisconnect(dbc))
# Positive and negative base $validate cases deliberately separate from
# transaction success. HTTP error means server rejection, not valid=FALSE.
validate <- function(resource, label, positive) {
  inspect()
  x <- fhirviews::fhir_validate(con, resource)
  status <- attr(x, "status")
  valid <- attr(x, "valid")
  severe <- any(x[["severity"]] %in% c("fatal", "error"))
  if (positive) {
    status_label <- if (isTRUE(valid) && status >= 200L && status < 300L) "VALID" else
      if (identical(valid, FALSE) && severe && status >= 200L && status < 300L) "INVALID" else "NOT_VALIDATED"
    cat("Base validation", label, "HTTP", status, status_label, "\n")
    stopifnot(identical(status_label, "VALID"))
  } else {
    status_label <- if (identical(valid, FALSE) && severe && status >= 200L && status < 300L) "INVALID" else
      if (status %in% c(400L, 422L) && severe) "REJECTED_HTTP" else "NOT_VALIDATED"
    cat("Base validation", label, "HTTP", status, status_label, "\n")
    stopifnot(status_label %in% c("INVALID", "REJECTED_HTTP"))
  }
}
validate(list(resourceType = "Patient", gender = "female"), "positive Patient", TRUE)
validate(list(resourceType = "Observation", status = "final", code = list(text = "Synthetic")),
         "positive Observation", TRUE)
validate(list(resourceType = "Patient", gender = "mujer"), "negative Patient", FALSE)
validate(list(resourceType = "Observation", status = "not-a-fhir-status", code = list(text = "Synthetic")),
         "negative Observation", FALSE)
unlink(c(fixture, output))
cat("HAPI R4 synthetic surveillance and vaccination cohort graph, 8 resource readbacks, exact references/dates, analytic count and replay: PASS\n")
