\name{etl_preview_structural}
\alias{etl_preview_structural}
\title{Bounded Synthetic Version-Specific Structural Preview from DBI}
\usage{
etl_preview_structural(con, query, resource, fields, target_fhir_version,
  model_directory, source_scope, expected_engine_shas = NULL, expected_core_sha = NULL,
  params = list(), batch_size = 100L, max_rows = 100L,
  byte_limits = .preview_byte_defaults(), dry_run = TRUE,
  previous = NULL, include_resources = FALSE,
  engine_mode = "candidate", expected_versions = NULL,
  expected_model_manifest = NULL)
}
\arguments{
\item{con}{Caller-owned read-only DBI connection.}
\item{query}{Trusted single ordered SELECT with driver-specific placeholders.}
\item{resource}{Patient or Observation only.}
\item{fields}{Explicit named vector mapping supported structural fields to
distinct source columns. All projected values must be character.}
\item{target_fhir_version}{Exact DSTU2 1.0.2, STU3 3.0.2, R4B 4.3.0, R5 5.0.0 or experimental R6 6.0.0-snapshot1.}
\item{model_directory}{Authorized local extracted exact model directory.}
\item{source_scope}{Explicit synthetic scope with a demo- prefix.}
\item{expected_engine_shas}{Named exact fhirviews and fhirbuild commit SHAs in candidate mode.}
\item{expected_core_sha}{Exact fhircore commit SHA in candidate mode.}
\item{params}{Driver-bound scalar parameters.}
\item{batch_size}{Positive fetch batch bound.}
\item{max_rows}{Positive bound at most 1000 synthetic rows.}
\item{byte_limits}{Named field, document, batch and total source payload byte limits.}
\item{dry_run}{TRUE returns a no-SQL plan; FALSE enables synthetic offline read.}
\item{previous}{Optional previous manifest for same-model, same-scope replay.}
\item{include_resources}{TRUE includes generated literal resource JSON strings.}
\item{engine_mode}{Candidate mode (default) retains Git SHA gates; release mode uses explicit exact package versions and model manifest pin.}
\item{expected_versions}{Named exact versions fhirviews 0.5.1 or explicitly selected 0.6.0, fhirbuild 0.2.0, fhircore 0.1.0, only in release mode.}
\item{expected_model_manifest}{Caller-pinned literal sha256: manifest fingerprint, mandatory in release mode; no remote lookup.}
}
\value{A redacted plan or structural preview with resource counts, scoped
identity and content digests, model and engine provenance.}
\description{Delegates version-specific structural assembly to exact shared
fhirbuild/fhircore APIs. No R4 generic mapping reuse, semantic version conversion,
server writes, or SQL-on-FHIR support for these releases.}
\details{Resource ids must be \code{DEMO-} followed by 1 to 59 letters, digits,
dots or hyphens, and references must use the same form (\code{Patient/DEMO-1}).
Patient supports id, active, gender and birthDate. Observation supports id, status, code.text and version-specific choice fields:
DSTU2 valueString/comments, STU3 valueString/valueBoolean/comment, R4B and R5
valueString/valueBoolean/valueInteger, R5 additionally subject.reference and
effectiveDateTime, R6 snapshot valueString/valueBoolean/valueInteger/organizer/
statusReason.text. R6 is experimental; DSTU1 and R4 use separate paths. Source boolean text
is explicitly true/false and integer text must fit the exact 32-bit range.
References are not resolved. The demo- scope convention is not anonymization or PHI detection. Do not use real records. Release mode requires ordinary installed engine metadata without candidate Git SHA provenance and pins the model fingerprint in addition to the delegated shared model validation. Exact version is an API contract, not proof of installed package authenticity.
No partial or unsupported resource, profile, terminology, clinical validation
or full resource coverage. Payload bounds are checked after fetch, not a heap
limit. Model bytes must be locally supplied; no download occurs in the API.}
