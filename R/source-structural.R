# Experimental structural preview. No conversion from an R4 mapping,
# no SQL-on-FHIR for these releases, no server or destination.
.structural_fields <- function(version, resource) {
  if (!is.character(version) || length(version) != 1L || is.na(version) ||
      !version %in% c("1.0.2", "3.0.2", "4.3.0", "5.0.0", "6.0.0-snapshot1"))
    .abort_etl("structural", "Structural preview requires an exact supported DSTU2/STU3/R4B/R5/R6 snapshot release.")
  if (!is.character(resource) || length(resource) != 1L || is.na(resource) ||
      !resource %in% c("Patient", "Observation"))
    .abort_etl("structural", "Only synthetic Patient and Observation structural previews are supported.")
  if (resource == "Patient") return(c("id", "active", "gender", "birthDate"))
  base <- c("id", "status", "code.text", "valueString")
  switch(version,
    "1.0.2" = c(base, "comments"),
    "3.0.2" = c(base, "comment", "valueBoolean"),
    "4.3.0" = c(base, "valueBoolean", "valueInteger"),
    "5.0.0" = c(base, "valueBoolean", "valueInteger", "subject.reference", "effectiveDateTime"),
    "6.0.0-snapshot1" = c(base, "valueBoolean", "valueInteger", "organizer", "statusReason.text"))
}

.structural_mapping <- function(fields, version, resource) {
  allowed <- .structural_fields(version, resource)
  if (!is.character(fields) || !length(fields) || anyNA(fields) ||
      is.null(names(fields)) || anyNA(names(fields)) || anyDuplicated(names(fields)) ||
      anyDuplicated(fields) || any(!nzchar(fields)) || !all(names(fields) %in% allowed))
    .abort_etl("structural", "Use an explicit unique field-to-column mapping within the release subset.")
  required <- if (resource == "Patient") "id" else c("id", "status", "code.text")
  if (!all(required %in% names(fields)))
    .abort_etl("structural", "Required synthetic mapping fields are absent.")
  if (sum(names(fields) %in% c("valueString", "valueBoolean", "valueInteger")) > 1L)
    .abort_etl("structural", "Select only one Observation value choice.")
  fields
}

.structural_value <- function(value, path) {
  if (!is.character(value) || length(value) != 1L || is.na(value) || !nzchar(value))
    .abort_etl("structural", "Mapped source values must be nonmissing explicit text.")
  if (path %in% c("active", "valueBoolean", "organizer")) {
    if (!value %in% c("true", "false"))
      .abort_etl("structural", "Boolean fields require exact true or false source text.")
    return(identical(value, "true"))
  }
  if (path == "valueInteger") {
    if (!grepl("^-?(0|[1-9][0-9]*)$", value) || nchar(value) > 11L)
      .abort_etl("structural", "Integer field requires canonical signed integer text.")
    x <- as.numeric(value)
    if (!is.finite(x) || x < -2147483648 || x > 2147483647)
      .abort_etl("structural", "Integer is outside the exact 32-bit range.")
    return(x)
  }
  value
}

# fhirbuild refuses other identities; say so instead of a generic error.
.structural_demo_ids <- function(object) {
  demo <- "DEMO-[A-Za-z0-9.-]{1,59}$"
  reference <- object[["subject"]][["reference"]]
  if (!grepl(paste0("^", demo), object[["id"]]) ||
      (!is.null(reference) && !grepl(paste0("^[A-Z][A-Za-z0-9]*/", demo), reference)))
    .abort_etl("structural", "Synthetic ids must be DEMO- followed by 1-59 letters, digits, dots or hyphens, also in references.")
  invisible(TRUE)
}

.structural_core_pin <- function(sha) {
  if (!is.character(sha) || length(sha) != 1L || is.na(sha) ||
      !grepl("^[0-9a-fA-F]{40}$", sha))
    .abort_etl("structural", "An exact fhircore candidate SHA is required.")
  tolower(sha)
}

# Exact proposed release capabilities. A version identifies a tested API
# contract, not package authenticity, and is not a substitute for model bytes.
.structural_release_versions <- function() {
  c(fhirviews = "0.5.1", fhirbuild = "0.2.0", fhircore = "0.1.0")
}

.structural_release_gate <- function(expected_versions) {
  baseline <- .structural_release_versions()
  corrective <- baseline
  corrective[["fhirviews"]] <- "0.6.0"
  if (!is.character(expected_versions) || anyNA(expected_versions) ||
      anyDuplicated(names(expected_versions)) ||
      !setequal(names(expected_versions), names(baseline)))
    .abort_etl("structural", "Release mode requires the exact supported engine versions.")
  selected <- expected_versions[names(baseline)]
  if (!identical(selected, baseline) && !identical(selected, corrective))
    .abort_etl("structural", "Release mode requires the exact supported engine versions.")
  selected
}

.structural_model_pin <- function(pin) {
  if (!is.character(pin) || length(pin) != 1L || is.na(pin) ||
      !grepl("^sha256:[a-f0-9]{64}$", pin))
    .abort_etl("structural", "Release mode requires an explicit exact model manifest SHA-256.")
  pin
}

#' Offline synthetic version-specific structural preview from DBI
#' @export
etl_preview_structural <- function(con, query, resource, fields, target_fhir_version,
                                   model_directory, source_scope, expected_engine_shas = NULL,
                                   expected_core_sha = NULL, params = list(), batch_size = 100L,
                                   max_rows = 100L, byte_limits = .preview_byte_defaults(),
                                   dry_run = TRUE, previous = NULL, include_resources = FALSE,
                                   engine_mode = "candidate", expected_versions = NULL,
                                   expected_model_manifest = NULL) {
  fields <- .structural_mapping(fields, target_fhir_version, resource)
  if (!is.character(engine_mode) || length(engine_mode) != 1L || is.na(engine_mode) ||
      !engine_mode %in% c("candidate", "release"))
    .abort_etl("structural", "Select candidate or release engine mode explicitly.")
  if (engine_mode == "candidate") {
    if (!is.null(expected_versions) || !is.null(expected_model_manifest))
      .abort_etl("structural", "Release version/model arguments require release mode.")
    expected <- .preview_expected_shas(expected_engine_shas)
    if (!setequal(names(expected), c("fhirviews", "fhirbuild")))
      .abort_etl("structural", "Explicit exact fhirviews and fhirbuild SHA pins are required.")
    core_pin <- .structural_core_pin(expected_core_sha)
  } else {
    if (!is.null(expected_engine_shas) || !is.null(expected_core_sha))
      .abort_etl("structural", "Do not mix release versions and candidate SHA pins.")
    expected <- NULL
    core_pin <- NULL
    expected_versions <- .structural_release_gate(expected_versions)
    expected_model_manifest <- .structural_model_pin(expected_model_manifest)
  }
  if (!is.character(source_scope) || length(source_scope) != 1L || is.na(source_scope) ||
      !grepl("^demo-[A-Za-z0-9_.-]{1,59}$", source_scope))
    .abort_etl("structural", "Require an explicit synthetic demo source scope.")
  if (!is.character(model_directory) || length(model_directory) != 1L || is.na(model_directory) ||
      !nzchar(model_directory))
    .abort_etl("structural", "Supply a local pinned model directory.")
  if (!.db_limit(max_rows) || max_rows > 1000L)
    .abort_etl("structural", "Limited synthetic structural preview accepts at most 1000 rows.")
  if (!is.logical(dry_run) || length(dry_run) != 1L || is.na(dry_run) ||
      !is.logical(include_resources) || length(include_resources) != 1L || is.na(include_resources))
    .abort_etl("structural", "Invalid preview mode.")
  limits <- .preview_limits(byte_limits)
  plan <- etl_stream_dbi(con, query, params, batch_size = batch_size,
                         max_rows = max_rows, dry_run = TRUE)
  plan$target_fhir_version <- target_fhir_version
  plan$release_stability <- if (target_fhir_version == "6.0.0-snapshot1") "experimental_ballot_snapshot" else "published_base"
  plan$source_scope_sha256 <- .preview_sha(source_scope)
  plan$mapping_sha256 <- .preview_sha(as.character(jsonlite::toJSON(as.list(fields), auto_unbox = TRUE)))
  plan$expected_engine_shas <- expected
  plan$expected_core_sha <- core_pin
  plan$byte_limits <- limits
  plan$engine_mode <- engine_mode
  if (engine_mode == "release") {
    plan$expected_versions <- expected_versions
    plan$expected_model_manifest <- expected_model_manifest
  }
  if (dry_run) return(plan)
  .preview_handshake(expected)
  if (engine_mode == "release") for (pkg in names(expected_versions)) {
    if (!requireNamespace(pkg, quietly = TRUE) ||
        !identical(as.character(utils::packageVersion(pkg)), expected_versions[[pkg]]))
      .abort_etl("structural", "Installed engine does not match the exact release version.")
    # Ordinary version contract is separate from candidate SHA provenance.
    if (!identical(.preview_engine(pkg)$sha, NA_character_))
      .abort_etl("structural", "Release mode requires ordinary installed engine metadata, not candidate SHA provenance.")
  }
  if (!requireNamespace("fhircore", quietly = TRUE) ||
      (engine_mode == "candidate" && !identical(.preview_engine("fhircore")$sha, core_pin)) ||
      !all(c("build_core_model", "build_structural") %in% getNamespaceExports("fhirbuild")) ||
      !dir.exists(model_directory))
    .abort_etl("structural", "Pinned shared structural APIs and local model are required.")
  model <- .safe(if (engine_mode == "release")
                   fhirbuild::build_core_model(model_directory, target_fhir_version,
                     candidate_sha = NULL, expected_manifest = expected_model_manifest)
                 else fhirbuild::build_core_model(model_directory, target_fhir_version, core_pin),
                 "structural", "Could not open exact shared model bytes.")
  model_id <- model[["manifest_fingerprint"]]
  if (!is.character(model_id) || length(model_id) != 1L || is.na(model_id))
    .abort_etl("structural", "Shared model identity is unavailable.")
  if (engine_mode == "release" && !identical(model_id, expected_model_manifest))
    .abort_etl("structural", "Opened model manifest does not match explicit release pin.")
  if (!is.null(previous)) {
    if (!is.list(previous) || !identical(previous[["contract"]], "fhiretl-structural-preview-v1") ||
        !identical(previous[["target_fhir_version"]], target_fhir_version) ||
        !identical(previous[["model_manifest"]], model_id) ||
        !identical(previous[["source_scope_sha256"]], plan$source_scope_sha256) ||
        !identical(previous[["mapping_sha256"]], plan$mapping_sha256))
      .abort_etl("structural", "Previous manifest differs in release, model, scope or mapping.")
  }
  output <- character()
  identities <- character()
  inputs <- character()
  bytes <- 0
  stream <- etl_stream_dbi(con, query, params, batch_size = batch_size,
    max_rows = max_rows, dry_run = FALSE, callback = function(tab, n) {
      bytes <<- .preview_add_bytes(.preview_rows_bytes(tab, limits), bytes, limits)
      if (!setequal(names(tab), unname(fields)) || anyDuplicated(names(tab)) ||
          !all(vapply(tab, is.character, logical(1))))
        .abort_etl("structural", "Project exactly the mapped source columns as explicit text.")
      for (i in seq_len(nrow(tab))) {
        row <- stats::setNames(lapply(unname(fields), function(col) tab[[col]][[i]]), names(fields))
        object <- list(resourceType = resource)
        for (path in names(row)) {
          value <- .structural_value(row[[path]], path)
          if (path == "code.text") object[["code"]] <- list(text = value)
          else if (path == "subject.reference") object[["subject"]] <- list(reference = value)
          else if (path == "statusReason.text") object[["statusReason"]] <- list(text = value)
          else object[[path]] <- value
        }
        .structural_demo_ids(object)
        # Keep structural checking delegated to the shared exact model/API.
        assembled <- .safe(fhirbuild::build_structural(model, object, strict = TRUE),
                           "structural", "Shared structural assembly rejected mapped row.")
        if (!isTRUE(assembled[["accepted"]]) ||
            !identical(assembled[["version"]], target_fhir_version) ||
            !identical(assembled[["model_manifest"]], model_id))
          .abort_etl("structural", "Shared structural result failed reconciliation.")
        identities <<- c(identities, paste(source_scope, target_fhir_version,
                     resource, object[["id"]], sep = "|"))
        # Canonical text-projection serialization, not hash of original DB wire bytes.
        inputs <<- c(inputs, as.character(jsonlite::toJSON(row, auto_unbox = TRUE)))
        output <<- c(output, as.character(jsonlite::toJSON(assembled[["resource"]],
                                 auto_unbox = TRUE, digits = NA)))
      }
    })
  if (length(output) != stream$rows || anyDuplicated(identities))
    .abort_etl("structural", "Synthetic scoped resource identities must reconcile one-to-one.")
  manifest <- list(contract = "fhiretl-structural-preview-v1",
    target_fhir_version = target_fhir_version, release_stability = plan$release_stability,
    resource_type = resource,
    model_manifest = model_id, source_scope_sha256 = plan$source_scope_sha256,
    mapping_sha256 = plan$mapping_sha256, query_sha256 = plan$query_sha256,
    source_rows = stream$rows, resources = length(output),
    source_projection_sha256 = .preview_sha(paste(inputs, collapse = "\n")),
    identity_sha256 = .preview_sha(paste(sort(identities, method = "radix"), collapse = "\n")),
    content_sha256 = .preview_sha(paste(output, collapse = "\n")),
    engines = list(fhirviews = .preview_engine("fhirviews"),
                   fhirbuild = .preview_engine("fhirbuild"), fhircore = .preview_engine("fhircore")),
    structural_scope = "explicit synthetic Patient/Observation subset",
    clinical_validation = "not_attempted")
  comparison <- if (is.null(previous)) "first" else
    if (!identical(previous[["identity_sha256"]], manifest$identity_sha256)) "identities-changed" else
    if (!identical(previous[["content_sha256"]], manifest$content_sha256) ||
        !identical(previous[["source_projection_sha256"]], manifest$source_projection_sha256)) "content-changed" else
    if (!identical(previous[["engines"]], manifest$engines)) "engine-changed" else "identical"
  result <- list(status = "offline-structural-preview", reconciliation = comparison,
                 manifest = manifest, source_payload_bytes = bytes, batches = stream$batches)
  if (include_resources) result$resource_json <- output
  result
}
