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
patient_id <- paste0("demo-p-", marker)
obs_id <- paste0("demo-o-", marker)
system <- "https://example.invalid/ids"
patient <- fhirbuild::build_source(data.frame(id = patient_id, ident = patient_id),
  fhirbuild::build_mapping("Patient", fields = c(id = "id", "identifier[0].value" = "ident"),
    constants = list("identifier[0].system" = system)))
observation <- fhirbuild::build_source(data.frame(id = obs_id, patient = patient_id, weight = "91.50"),
  fhirbuild::build_mapping("Observation", fields = c(id = "id", "subject.reference" = "patient",
    "valueQuantity.value" = "weight"),
    constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
      "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"),
    references = c("subject.reference" = "Patient")))
graph <- fhirbuild::build_graph(list(patient = patient, observation = observation))
input <- tempfile(fileext = ".ndjson")
output <- tempfile(fileext = ".ndjson")
fhirbuild::build_write(graph, input)
resources <- fhirviews::fhir_resources(input)
stopifnot(length(resources) == 2L)
# Explicit one transaction PUT, delegated to the pinned upstream client.
# Recheck container immediately before writes, no retry loop here.
inspect()
result <- fhirviews::fhir_upload(con, resources, type = "transaction", method = "PUT", progress = FALSE)
stopifnot(length(result$ok) == 2L, all(result$ok))
p <- fhirviews::fhir_read(con, "Patient", patient_id)
obs <- fhirviews::fhir_read(con, "Observation", obs_id)
stopifnot(identical(p$id, patient_id), identical(p$identifier[[1L]]$value, patient_id),
          identical(p$identifier[[1L]]$system, system),
          identical(obs$id, obs_id), identical(obs$subject$reference, paste0("Patient/", patient_id)),
          identical(obs$status, "final"), obs$valueQuantity$value == 91.5,
          identical(obs$valueQuantity$unit, "kg"))
# Exact decimal serialization from actual server response, not binary64.
raw <- attr(fhirviews::fhir_read(con, "Observation", obs_id, as_resources = TRUE), "fuente")
stopifnot(is.character(raw), length(raw) == 1L, grepl("91.50", raw, fixed = TRUE))
writeLines(gsub("[\r\n]", "", raw), output, useBytes = TRUE)
# Actual local fhiretl analytics extraction/replay from server-origin bytes.
dbc <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
tryCatch({
  view <- list(resourceType = "ViewDefinition", resource = "Observation", status = "active",
    select = list(list(column = list(
      list(name = "id", path = "id", type = "id"),
      list(name = "subject", path = "subject.reference", type = "string"),
      list(name = "value", path = "value.ofType(Quantity).value", type = "decimal")))))
  loaded <- etl_run(output, view, dbc, "synthetic")
  rows <- DBI::dbReadTable(dbc, "synthetic")
  stopifnot(loaded$manifest$rows == 1L, identical(rows$id, obs_id),
            identical(rows$subject, paste0("Patient/", patient_id)), rows$value == 91.5,
            identical(etl_run(output, view, dbc, "synthetic")$status, "unchanged"))
}, finally = DBI::dbDisconnect(dbc))
# Nonconforming base Patient administrative gender: local validation only,
# never persist the invalid example.
bad <- fhirviews::fhir_validate(con, list(resourceType = "Patient", gender = "mujer"))
stopifnot(attr(bad, "status") %in% c(400L, 422L),
          any(bad[["severity"]] %in% c("error", "fatal")), !isTRUE(attr(bad, "valid")))
cat("Invalid base Patient: HTTP", attr(bad, "status"), "fatal/error OperationOutcome confirmed\n")
unlink(c(input, output))
cat("HAPI FHIR synthetic transaction: Patient/Observation IDs and reference, exact 91.50 server decimal, SQLite analytics replay, invalid base Patient validation: PASS\n")
