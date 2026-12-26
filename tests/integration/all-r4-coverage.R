# Dedicated synthetic all-resource ETL scope gate. No external FHIR traffic.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_ALL_R4_TEST") == "1")
pins <- c(fhirviews = "48e607453a0512864ef0a8245976af014c448962",
          fhircore = "a93e04227ff6086804ff158f37e9ba713858b098",
          fhirbuild = "5daf912fe55df48e7f20b7c8cda103540d83495c")
for (p in names(pins)) stopifnot(identical(utils::packageDescription(p)[["RemoteSha"]], pins[[p]]))
catalogue <- utils::read.csv(system.file("extdata", "model-observed.csv", package = "fhircore"),
                             stringsAsFactors = FALSE)
r4 <- catalogue[catalogue$version == "4.0.1", , drop = FALSE]
types <- readLines(system.file("extdata", "r4-resource-types-143.txt", package = "fhiretl"), warn = FALSE)
mapping <- fhirviews::fhir_mapping_resources()
special <- c("Bundle", "Binary", "Parameters")
abstract <- c("Resource", "DomainResource")
stopifnot(nrow(r4) == 148L, !anyDuplicated(r4$resource_type),
    setequal(r4$resource_type[r4$category == "row_resource"], types),
    setequal(mapping$resource, types), setequal(r4$resource_type[r4$category == "special_payload"], special),
    setequal(r4$resource_type[r4$abstract], abstract),
    length(types) == 143L)
# Deliberately minimal common-element objects, NOT fully constructed resources:
# mandatory domain-specific fields may be absent; clinical validation not run.
# A Patient contained Organization stays local; do not promote it to top level.
fixtures <- lapply(types, function(type) {
  x <- list(resourceType = type, id = paste0("demo-", tolower(type)),
            meta = list(versionId = "v1", tag = list(list(code = "synthetic"))))
  if (type == "Patient") {
    x$contained <- list(list(resourceType = "Organization", id = "local-org"))
    x$managingOrganization <- list(reference = "#local-org")
  }
  if (type == "Observation") x$subject <- list(reference = "Patient/demo-patient")
  x
})
texts <- vapply(fixtures, function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE)), character(1))
input <- tempfile(fileext = ".ndjson")
writeLines(texts, input, useBytes = TRUE)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
on_exit <- function() {DBI::dbDisconnect(con); unlink(input)}
coverage <- list()
view <- function(type) {
  cols <- list(list(name = "id", path = "id", type = "id"),
               list(name = "version_id", path = "meta.versionId", type = "id"))
  if (type == "Patient") cols <- c(cols, list(list(name = "reference", path = "managingOrganization.reference", type = "string")))
  if (type == "Observation") cols <- c(cols, list(list(name = "reference", path = "subject.reference", type = "string")))
  list(resourceType = "ViewDefinition", resource = type, status = "active",
       select = list(list(column = cols)))
}
# Explicitly report the omitted field; the loss contract is bounded to the
# declared projection, not a claim about omitted clinical semantics.
loss <- fhircore::core_loss_report("meta.tag", "not_projected", "unmapped")
stopifnot(inherits(tryCatch(fhircore::core_assert_no_reported_loss(loss), error = identity), "error"))
tryCatch({
  for (i in seq_along(types)) {
    type <- types[i]
    # Declaration only: constructor field and profile validation is separate.
    m <- fhirbuild::build_mapping(type, fields = c(id = "id"))
    stopifnot(!is.null(m))
    table <- sprintf("mixed_%03d", i)
    a <- etl_run(input, view(type), con, table, batch_size = 37L)
    rows <- DBI::dbReadTable(con, table)
    id <- fhircore::core_identity(fixtures[[i]])
    stopifnot(nrow(rows) == 1L, a$manifest$resources == 143L,
              a$manifest$rows == 1L, identical(rows$id, id$id),
              identical(rows$version_id, "v1"), a$status == "committed",
              grepl("^[a-f0-9]{64}$", a$manifest$content_sha256))
    ref_kind <- "not_exercised"
    if (type == "Patient") {
      stopifnot(identical(rows$reference, "#local-org"))
      ref_kind <- fhircore::core_reference(rows$reference)$kind
      stopifnot(identical(ref_kind, "contained"))
    }
    if (type == "Observation") {
      stopifnot(identical(rows$reference, "Patient/demo-patient"))
      ref_kind <- fhircore::core_reference(rows$reference)$kind
      stopifnot(identical(ref_kind, "relative"))
    }
    again <- etl_run(input, view(type), con, table, batch_size = 37L)
    stopifnot(again$status == "unchanged",
              identical(again$manifest$content_sha256, a$manifest$content_sha256))
    coverage[[length(coverage) + 1L]] <- data.frame(
      resource = type, category = "row_resource",
      upstream_level = mapping$level[match(type, mapping$resource)],
      mapping_declaration = "PASS", generic_etl = "PASS", explicit_payload_path = "not_applicable",
      fixture_top_level_count = 1L, projection_rows = nrow(rows), replay = "PASS",
      wire_sha256 = sub("^sha256:", "", fhircore::core_wire_fingerprint(texts[i])),
      typed_digest = a$manifest$content_sha256, reference_kind = ref_kind,
      loss_scope = "meta.tag:unmapped", clinical_validation = "not_attempted",
      stringsAsFactors = FALSE)
  }
  # There must be 143 top-level row resources, not 144 by promoting a contained Organization.
  stopifnot(sum(vapply(coverage, function(x) x$projection_rows, integer(1))) == 143L)
  # Special payloads: explicit API/read-write and opaque wire fingerprint.
  # Generic row ETL refuses them even if a view could project a field.
  p <- list(resourceType = "Patient", id = "demo-explicit")
  bundle <- fhirviews::fhir_bundle(list(p), type = "collection")
  stopifnot(length(bundle) == 1L, identical(bundle[[1]]$resourceType, "Bundle"),
            length(bundle[[1]]$entry) == 1L)
  special_text <- c(Bundle = as.character(jsonlite::toJSON(bundle[[1]], auto_unbox = TRUE)),
    Binary = '{"resourceType":"Binary","id":"demo-binary","contentType":"text/plain","data":"U1lOVEhFVElD"}',
    Parameters = '{"resourceType":"Parameters","id":"demo-parameters","parameter":[{"name":"synthetic","valueString":"demo"}]}')
  for (type in names(special_text)) {
    line <- unname(special_text[type])
    badfile <- tempfile(fileext = ".ndjson")
    writeLines(line, badfile)
    rejected <- tryCatch(etl_run(badfile, view("Patient"), con, "blocked"), error = identity)
    stopifnot(inherits(rejected, "fhiretl_error"), is.null(etl_checkpoint(con, "blocked")))
    unsupported <- tryCatch(fhirbuild::build_mapping(type, fields = c(id = "id")), error = identity)
    stopifnot(inherits(unsupported, "error"))
    if (type == "Bundle") {
      # Caller explicitly chooses one entry; the generic loader never unwraps.
      writeLines(as.character(jsonlite::toJSON(bundle[[1]]$entry[[1]]$resource, auto_unbox = TRUE)), badfile)
      extracted <- etl_run(badfile, view("Patient"), con, "explicit_patient")
      stopifnot(extracted$manifest$rows == 1L)
    } else {
      rs <- fhirviews::fhir_resources(line)
      stopifnot(length(rs) == 1L, identical(rs[[1]]$resourceType, type))
      unlink(badfile)
      fhirviews::fhir_write(rs, badfile)
      stopifnot(identical(readLines(badfile), line))
    }
    unlink(badfile)
    coverage[[length(coverage) + 1L]] <- data.frame(
      resource = type, category = "special_payload", upstream_level = "special",
      mapping_declaration = "REJECTED", generic_etl = "REJECTED", explicit_payload_path = "PASS",
      fixture_top_level_count = 1L, projection_rows = 0L, replay = "not_applicable",
      wire_sha256 = sub("^sha256:", "", fhircore::core_wire_fingerprint(line)),
      typed_digest = "", reference_kind = "not_exercised",
      loss_scope = "opaque_not_mapped", clinical_validation = "not_attempted",
      stringsAsFactors = FALSE)
  }
  for (type in c(abstract, "UnknownSyntheticResource")) {
    invalid <- tempfile(fileext = ".ndjson")
    writeLines(sprintf('{"resourceType":"%s","id":"demo"}', type), invalid)
    denied <- tryCatch(etl_run(invalid, view("Patient"), con, "blocked"), error = identity)
    stopifnot(inherits(denied, "fhiretl_error"), is.null(etl_checkpoint(con, "blocked")))
    m <- tryCatch(fhirbuild::build_mapping(type, fields = c(id = "id")), error = identity)
    stopifnot(inherits(m, "error"))
    unlink(invalid)
  }
  report <- do.call(rbind, coverage)
  stopifnot(nrow(report) == 146L, !anyDuplicated(report$resource),
            sum(report$generic_etl == "PASS") == 143L,
            sum(report$generic_etl == "REJECTED") == 3L)
  csv <- file.path(Sys.getenv("RUNNER_TEMP", tempdir()), "fhiretl-r4-coverage.csv")
  utils::write.csv(report, csv, row.names = FALSE, quote = TRUE)
  cat("ALL-R4 ETL gate: 143 typed projections/replays, 3 special payload explicit paths/refusals, 2 abstract and unknown refusal. Clinical validation not attempted: PASS\n")
  cat("FHIRETL_COVERAGE_CSV_BEGIN\n")
  cat(paste(readLines(csv), collapse = "\n"), "\n", sep = "")
  cat("FHIRETL_COVERAGE_CSV_END\n")
}, finally = on_exit())
