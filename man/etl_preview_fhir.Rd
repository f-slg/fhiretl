\name{etl_preview_fhir}
\alias{etl_preview_fhir}
\title{Offline FHIR construction preview from a bounded DBI query}
\usage{
etl_preview_fhir(con, query, mapping, params = list(),
  batch_size = 1000L, max_rows = 10000L, dry_run = TRUE,
  previous = NULL, include_bundle = FALSE, target_fhir_version = "R4",
  byte_limits = .preview_byte_defaults(), expected_engine_shas = NULL,
  strategy = "dbi-bind")
}
\arguments{
\item{con}{Open DBI connection using read-only permissions.}
\item{query}{Trusted single SELECT with deterministic ordering; use placeholders.}
\item{mapping}{Explicit mapping returned by \code{fhirbuild::build_mapping()}.}
\item{params}{Driver-bound scalar parameter list.}
\item{batch_size}{Maximum rows requested in a fetch.}
\item{max_rows}{Fatal bound on the number of source rows.}
\item{dry_run}{If TRUE, no query is submitted. FALSE constructs an offline preview.}
\item{previous}{Optional preceding preview manifest for whole-snapshot reconciliation.}
\item{include_bundle}{If TRUE, include the raw collection JSON; default FALSE.}
\item{byte_limits}{Named numeric vector of positive byte limits: field, document, batch and total. Measured after driver fetch, before accumulating sources.}
\item{expected_engine_shas}{Optional named exact Git SHAs for fhirbuild and/or fhirviews; checked before execution.}
\item{strategy}{Default \code{dbi-bind}; explicit experimental \code{h2-rjdbc} supports only the exact tested embedded H2 memory connection, scalar text parameters and explicit SQL character projections. The experimental \code{firebird-rjdbc-local-fixture} requires fixed synthetic fixture-only metadata, exact loaded driver bytes, explicit engine SHA pins and maximum two rows. The source binding metadata must match the preceding manifest.}
\item{target_fhir_version}{R4 or 4.0.1 only. Other releases are rejected before querying.}
}
\value{Redacted source plan or offline preview with manifest and comparison status.}
\description{Reads bounded typed batches and delegates R4 construction and
global graph checks to the optional fhirbuild package. Never submits a FHIR request.}
\details{One unique resource per row is required. The bounded preview retains
all constructed sources in memory to check cross-batch identities and
literal references globally. This is not a streaming export or a clinical validator.
The caller must enforce source consistency, read-only permissions, a stable
ORDER BY and explicit mapping of exact decimals as text. Comparison is not a
remote checkpoint or a server reconciliation. Manifest digests and optional
bundle content are sensitive and must be protected. No automatic writes.}
