\name{etl_transaction_preview}
\alias{etl_transaction_preview}
\title{Review a bounded R4 transaction with test-only loopback transport}
\usage{
etl_transaction_preview(bundle_json, base_url, execute = FALSE,
  max_entries = 50L, timeout = 10, target_fhir_version = "R4")
}
\arguments{
\item{bundle_json}{Exact reviewed transaction JSON with explicit weak If-Match
versions on identity or conditional PUT entries.}
\item{base_url}{HTTPS root for plans; execution only on literal HTTP 127.0.0.1 with explicit port.}
\item{execute}{FALSE by default; TRUE only for isolated synthetic loopback testing.}
\item{max_entries}{Positive transaction bound, at most 100.}
\item{timeout}{Per-request timeout in seconds, between 1 and 30.}
\item{target_fhir_version}{R4/4.0.1 only.}
}
\value{A redacted plan or test transport report with per-entry reconciliation.}
\description{Checks a narrow R4 transaction contract and, only under explicit
test execution, checks a CapabilityStatement before one POST. No automatic
POST retries, external server access, credential handling or clinical validation.}
\details{Metadata GET allows two attempts. A failed or ambiguous delivery is
reported as uncertain; no automatic retry or remote reconciliation. The
caller must protect digests and confirm any production write semantics outside
this prototype. Inputs are not reserialized, preserving exact decimal text.
Conditional updates use one percent-encoded identifier criterion and require
an explicit If-Match version. Actual matching and atomicity are server specific.}
