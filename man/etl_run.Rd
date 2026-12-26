\name{etl_run}
\alias{etl_run}
\title{Load a complete local FHIR snapshot into SQLite}
\usage{etl_run(files, view, con, table, batch_size = 10000L, replace = FALSE)}
\arguments{
  \item{files}{Ordered local paths ending in .ndjson or .ndjson.gz.}
  \item{view}{SQL on FHIR ViewDefinition JSON, file or list. Scalar, explicitly typed primitive columns only.}
  \item{con}{Valid RSQLite connection with no existing transaction.}
  \item{table}{Lowercase destination identifier; reserved names are disallowed.}
  \item{batch_size}{Maximum physical input lines per batch.}
  \item{replace}{Permit replacement of an earlier managed snapshot. An unmanaged table is never overwritten.}
}
\value{A list containing status (committed or unchanged) and a provenance manifest.}
\description{Input NDJSON is checked in decompressed raw bytes: strict UTF-8,
no raw NUL, no repeated decoded object member names (including nested objects),
a 16 MiB physical line and nesting-depth limit of 128. CRLF and a final line
without LF are accepted. These are input bounds, not evaluator heap limits.
The snapshot identity binds this input contract; older snapshots may require
explicit atomic replacement. 
Delegates strict batched ViewDefinition evaluation to fhirviews and stages
the rows in a SQLite transaction. Data and the current checkpoint are published
together; any failure rolls back the load. An identical committed input,
view, table, version and batch size returns unchanged. This is snapshot
replacement rather than incremental resource upsert.
}
\details{
File content hashes are computed before and after evaluation; input files
should be immutable during the call. Partial FHIR dates remain strings.
Collections are rejected rather than flattened implicitly. Decimal output
uses SQLite REAL and does not retain arbitrary exact decimal precision.
This is a development implementation, not FHIR profile validation or a
clinical deployment guarantee. No remote write or network operation is performed.
}
\examples{
if (requireNamespace("RSQLite", quietly = TRUE)) {
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  result <- etl_run(
    system.file("extdata", "patients.ndjson", package = "fhiretl"),
    system.file("extdata", "patients-view.json", package = "fhiretl"),
    con, "patients"
  )
  result$status
  etl_checkpoint(con, "patients")
  DBI::dbDisconnect(con)
}
}
