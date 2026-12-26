\name{etl_preview_mongo}
\alias{etl_preview_mongo}
\title{Bounded MongoDB document preview for FHIR R4}
\usage{
etl_preview_mongo(collection, columns, mapping, query = "{}",
  batch_size = 1000L, max_rows = 10000L, dry_run = TRUE,
  previous = NULL, include_bundle = FALSE, target_fhir_version = "R4",
  byte_limits = .preview_byte_defaults(), expected_engine_shas = NULL)
}
\arguments{
\item{collection}{Caller-owned mongolite collection with read-only permissions.}
\item{columns}{Named character vector of required top-level fields and kinds:
text, oid, decimal or date.}
\item{mapping}{Explicit fhirbuild mapping.}
\item{query}{Trusted JSON find filter, not an aggregation or command.}
\item{batch_size}{Maximum documents requested in each cursor read.}
\item{max_rows}{Fatal bound on source document count.}
\item{dry_run}{TRUE returns a plan without source query.}
\item{previous}{Optional previous snapshot manifest.}
\item{include_bundle}{Include sensitive offline collection JSON if TRUE.}
\item{byte_limits}{Named numeric vector of positive byte limits: field, document, batch and total. Measured after driver fetch, before accumulating sources.}
\item{expected_engine_shas}{Optional named exact Git SHAs for fhirbuild and/or fhirviews; checked before execution.}
\item{target_fhir_version}{R4 or 4.0.1 only.}
}
\value{A redacted plan or offline construction preview.}
\description{Uses a projected, bounded mongolite JSON cursor sorted by _id.
Preserves supported BSON wrappers as explicit text and shares fhirbuild graph
verification with the relational preview. No database or FHIR writes.}
\details{Missing or null required fields, arrays, nested documents, numeric
values without an exact supported wrapper, unsupported timestamp encodings and
nonfinite or exponent Decimal128 are rejected. BSON Date accepts ISO UTC text;
ObjectId accepts a 24-digit hexadecimal wrapper. No implicit conversion of
BSON Int64 or Double (relaxed JSON may erase their distinction). This is a
bounded snapshot preview, not replication or a consistency guarantee under
concurrent source changes. Protect manifests and optional payload.}
