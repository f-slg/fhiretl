\name{etl_run}
\alias{etl_run}
\title{Load a complete local FHIR snapshot into SQLite}
\usage{etl_run(files, view, con, table, batch_size = 10000L,
        replace = FALSE, server = NULL)}
\arguments{
  \item{files}{Ordered local paths ending in .ndjson or .ndjson.gz.}
  \item{view}{SQL on FHIR ViewDefinition JSON, file or list. Scalar, explicitly typed primitive columns only.}
  \item{con}{Valid RSQLite connection with no existing transaction.}
  \item{table}{Lowercase destination identifier; reserved names are disallowed.}
  \item{batch_size}{Maximum physical input lines per batch.}
  \item{replace}{Permit replacement of an earlier managed snapshot. An unmanaged table is never overwritten.}
  \item{server}{Optional HTTP(S) base URL, or equivalent aliases for one
    source FHIR server. Requires an engine with server-aware batch evaluation.
    Addresses are used locally to match references.}
}
\value{A list containing status (committed or unchanged) and a provenance manifest.}
\description{Delegates strict batched ViewDefinition evaluation to fhirviews and stages
the rows in a SQLite transaction. Data and the current checkpoint are published
together; any failure rolls back the load. An identical committed input,
view, table, version and batch size returns unchanged. This is snapshot
replacement rather than incremental resource upsert.
}
\details{
The reader accepts UTF-8 NDJSON with LF or CRLF, an optional initial UTF-8
byte order mark and an optional final newline. Each nonblank line must hold
one resource object of a known FHIR R4 type; \code{Bundle}, \code{Binary},
\code{Parameters} and unknown types are rejected. Duplicate object names, raw or escaped NUL, unpaired
surrogates, more than 128 levels of nested objects and arrays, and lines over
16 MiB of decompressed bytes (excluding LF) are rejected. Error fields
\code{file_index} and \code{line} locate rejected records where possible.
An older snapshot requires one explicit replacement after this policy change.

Set \code{server} when projecting reference keys from a known source.
Relative references and references to its aliases retain their local keys.
A reference to a different server gives a missing key and a warning.
Without a scope, the load stops if the engine reports multiple servers.
Older engines cannot detect this ambiguity and reject explicit scopes.
Process one source at a time. The checkpoint records the session timezone,
input policy, engine support, a hash of the scope and the SHA-256 of the
installed fhirviews JavaScript entry point when present. Changing the set of
aliases or that script changes the run identity, even at the same package
version. No request is sent to these addresses.

File content hashes are computed before and after evaluation; input files
should be immutable during the call. Partial FHIR dates remain strings.

On every run the stored rows of a managed table are read again, in blocks, and
compared with the SHA-256 in its checkpoint (\code{content_sha256}). Values,
SQLite types, duplicates and row order count. If the rows were changed after
the load, the run stops, even with \code{replace = TRUE}. To discard such a
table, drop it, delete its row from \code{_fhiretl_state} and load it again. The
hash detects accidental changes, not someone who also edits the checkpoint.

Checkpoints written before this hash existed cannot be verified: the run stops
until \code{replace = TRUE} is used once, which loads the files again.
Replacement drops the indexes and triggers of the old table.
A foreign key pointing at the destination or checkpoint table prevents
replacement, even with enforcement disabled. Temporary objects that shadow the target
or reserved names, changes to declared column types and added generated
columns stop the load. A change of column names must leave previously
compilable main and temporary views compilable. This check does not compare
the meaning of those views. The checkpoint must be readable before commit.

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
