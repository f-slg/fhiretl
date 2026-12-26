\name{etl_incremental_file_events}
\alias{etl_incremental_file_create}
\alias{etl_incremental_file_checkpoint}
\alias{etl_incremental_file_events}
\title{Experimental Persistent Local Synthetic Ledger Fixture}
\usage{
etl_incremental_file_create(directory)

etl_incremental_file_checkpoint(directory)

etl_incremental_file_events(directory, events, source_scope, dry_run = TRUE,
  expected_checkpoint = NULL, max_events = 100L)
}
\arguments{
\item{directory}{Explicit Linux absolute fixture directory of the form
/tmp/fhiretl-synthetic-ledger-TOKEN, where TOKEN is 8 to 40 ASCII letters or
digits. The directory must not exist for creation. Subsequent operations
reopen the specific owned ledger.sqlite file.}
\item{events}{Exact synthetic event columns accepted by
\code{etl_incremental_events}.}
\item{source_scope}{Explicit demo- synthetic source scope.}
\item{dry_run}{TRUE plans without publishing events. FALSE enables the local
metadata-only transaction.}
\item{expected_checkpoint}{Expected exact checkpoint SHA-256, mandatory for
commit. Inspect actual durable state and re-plan if changed.}
\item{max_events}{Up to 100 explicit bounded synthetic event rows.}
}
\description{Separate experimental persistent SQLite fixture API; the original
in-memory incremental and full snapshot APIs remain unchanged.}
\details{Requires explicit FHIRETL_PERSISTENT_SYNTHETIC=1, Linux, canonical
/tmp, private newly created directory and regular local bounded ledger file.
No arbitrary path, traversal, URL, symbolic or hard link, pre-existing directory
overwrite, attached database, arbitrary SQL or loadable extension API. SQLite
file opened read/write without creation after initialization; validates
application_id ownership magic, user_version, DELETE journal mode, expected
objects, quick_check and shared schema/content checkpoint. Reopen permits
SQLite hot rollback journal recovery; a dry-run performs no ledger publication
but SQLite recovery may occur. FULL synchronous mode and zero busy timeout.
No concurrent writer or malicious same-user protection guarantee, and a
filesystem path is not proof of underlying local storage.

Event contract and metadata-only hashing/quarantine match the in-memory
experiment. No raw Patient payload, raw source identifiers, clinical
matching, automatic deletes, general CDC or production database writes.
Explicit delete remains quarantined; absence is not deletion. All four
metadata tables and checkpoint committed atomically in this bounded fixture.
An interrupted pre-COMMIT writer and lost acknowledgement are distinct:
inspect actual reopened checkpoint, do not retry stale plans. If ownership or
integrity cannot be verified, refuse automatic repair or overwrite. GNU/Linux fixed stat and id metadata checks require directory and file effective UID ownership, regular ledger/hot journal with one hard link, and matching directory and ledger pathname identity before/after open. A hot journal may disappear through SQLite recovery; if present, ownership/link count checked before open. Unknown metadata refuses. These checks are not bound to SQLite's opened descriptor and cannot defeat all same-UID TOCTOU or coordinated tamper. File
size limited to 64 MiB each for ledger and hot journal. Private temporary
fixture only; no power-loss/hardware durability, multiwriter, clinical or
institutional certification claim.}
\value{Create/checkpoint returns integrity-checked ledger counts and current
checkpoint. Events returns redacted plan or committed/unchanged publication
metadata with checkpoint hashes and hashed quarantine reasons.}
