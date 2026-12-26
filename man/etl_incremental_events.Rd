\name{etl_incremental_events}
\alias{etl_incremental_events}
\alias{etl_incremental_checkpoint}
\title{Experimental Bounded Synthetic Incremental Event Ledger}
\usage{
etl_incremental_events(con, events, source_scope, dry_run = TRUE,
  expected_checkpoint = NULL, max_events = 100L)

etl_incremental_checkpoint(con)
}
\arguments{
\item{con}{Dedicated caller-owned in-memory RSQLite connection with no active transaction.}
\item{events}{Exact character data.frame columns in order: event_id,
resource_id, sequence, version, previous_version, operation, payload.}
\item{source_scope}{Explicit synthetic source scope with demo- prefix.}
\item{dry_run}{TRUE inspects and plans without modifying ledger tables.
FALSE explicitly commits only against the supplied checkpoint.}
\item{expected_checkpoint}{Exact SHA-256 from a prior plan or checkpoint.
Mandatory for actual publication. Re-plan if the checkpoint has changed.}
\item{max_events}{Maximum input rows, up to 100.}
}
\description{Separate experimental metadata-only ledger for synthetic R4
Patient revision events. Not general CDC, a resource store, clinical identity
matching, or the existing full snapshot analytics API.}
\details{Use explicit evt- event identities, demo- resource IDs, canonical
positive decimal sequence strings and v- version identifiers. Initial record
requires sequence 1 and empty previous_version; each next accepted revision
requires exact sequence successor and explicit previous_version matching the
head. Payload must be literal JSON with exactly resourceType Patient, id,
meta.versionId matching the supplied version, and logical active. No real
records. Delete is recognized explicitly but quarantined as unsupported;
absence is never deletion.

Exact canonical event metadata and literal payload SHA-256 establish replay
identity, scoped by source. Only hashes, sequence strings and fixed reason
codes are stored; no payload. Conflicting event identities, ambiguous
sequences/versions, stale revisions, gaps, reused versions and unsupported
deletes are quarantined without updating the affected key. An exact quarantined
event does not promote itself on retry. Explicit new reviewed source event
identity is required for correction. No event ordering is inferred beyond
the supplied sequence/previous version contract.

A read-only plan uses a local transaction and does not initialize ledger tables.
Publication atomically commits event ledger, current metadata heads, quarantine
and checkpoint; a prior checkpoint must match. Commit error has an explicit
unknown outcome phase; no automatic retry. On still-valid connection inspect
the actual checkpoint before deciding whether to re-plan. If unavailable or
unverified discard this synthetic ledger; no durable crash recovery is promised.
Cap 1000 rows per ledger table, 16 KiB per payload, 1 MiB per input batch.
No general concurrency, external writer, cryptographic authenticity, clinical
conformance or production guarantees. Source event hashes can themselves be
sensitive.}
\value{A redacted plan or committed/unchanged result with checkpoint hashes,
event/replay/quarantine counts and hashed quarantine decisions. The checkpoint
function returns integrity-checked ledger counts and current hash.}
