# Persistent synthetic metadata ledger — process interruption experiment

Observed [CI run 52019023744](https://github.com/f-slg/fhiretl/actions/runs/52019023744), job 160838738963, exact tested runtime `003f58a96c3d4452f09c57dfb933c89c4f5d4704`, separate branch from the [in-memory ledger](https://github.com/f-slg/fhiretl/blob/experiment/synthetic-incremental-ledger/docs/SYNTHETIC-INCREMENTAL-LEDGER.md) runtime `578397be5cc9244f49a06e347573ab5b06a74740`. First run green. Exact ordinary fhirviews 0.6.0 source `364106e780db7719f5d8e84be09b21ceddd60be9`. Source package builds/installs and all tests inside verified isolated OS namespace (loopback only, no routes). No stable/main/Firebird changes, release or CRAN submission.

## Scope and ownership

A persistent **metadata-only local synthetic fixture** is opt-in through three separate APIs, keeping original caller-owned in-memory functions and full-snapshot `etl_run()` intact:

- `etl_incremental_file_create(directory)` creates a **new** Linux private directory with exact form /tmp/fhiretl-synthetic-ledger-TOKEN (8–40 ASCII alphanumeric characters) and fixed ledger.sqlite. Requires explicit FHIRETL_PERSISTENT_SYNTHETIC=1. Directory must not exist; no arbitrary caller-selected path, URL, traversal, symbolic links, pre-existing destination overwrite or attached database API. Files must be regular/private and bounded (64 MiB each).
- `etl_incremental_file_checkpoint(directory)` reopens the existing file read/write **without creation**, verifies ownership magic SQLite application_id 1179208753, user_version 1, exactly four expected metadata tables and internal indexes, DELETE journal mode, SQLite quick_check, shared schema/content checkpoint. A missing, tampered or unowned file refuses; no repair or overwrite.
- `etl_incremental_file_events(...)` plans or commits the same explicit event contract. Commit requires exact pre-state checkpoint. Ownership and content guards repeated inside transaction; writes event/head/quarantine/checkpoint together. FULL synchronous mode, zero busy timeout, trusted_schema off, loadable extensions disabled; existing hot rollback journal may be recovered by SQLite on open. Dry-run does not publish ledger events but SQLite recovery can happen.

The private directory is the trust boundary, not protection against malicious same-UID operations, adversarial filesystem/mount or external processes with access. Path checks alone do not prove physical local storage. Do not use real data. No multiwriter, ordinary production database, power-loss/hardware durability, distributed ACID or CDC guarantee.

Exact in-memory ledger revision contract preserved: explicit evt- event ID, demo- source scope and Patient resource ID, canonical supplied sequence text, v- opaque version, previous version (empty only initial), minimal Patient literal JSON with matching id/meta.versionId and logical active; record/delete explicit. Delete unsupported and quarantined; absent event never represents deletion. No automatic clinical matching or invented revisions. Raw payload/identifiers and credentials are not stored, only hashes and fixed metadata reason codes; these hashes can still be sensitive. Up to 100 events/call, 16 KiB payload, 1 MiB received batch, 1,000 rows per ledger table.

## Example — only a private temporary synthetic test

```r
Sys.setenv(FHIRETL_PERSISTENT_SYNTHETIC = "1")
# Choose a NEW unique test directory, which must not already exist.
directory <- "/tmp/fhiretl-synthetic-ledger-demo123456"
etl_incremental_file_create(directory)
events <- data.frame(event_id="evt-1", resource_id="demo-p1",
  sequence="1", version="v-1", previous_version="", operation="record",
  payload='{"resourceType":"Patient","id":"demo-p1","meta":{"versionId":"v-1"},"active":true}',
  stringsAsFactors=FALSE)
p <- etl_incremental_file_events(directory, events, "demo-source")
etl_incremental_file_events(directory, events, "demo-source", dry_run=FALSE,
                            expected_checkpoint=p$checkpoint_before)
# Each API invocation opens and closes its own SQLite connection.
etl_incremental_file_checkpoint(directory)
```

If commit acknowledgement is lost, do not blindly retry. Reopen, inspect actual owned checkpoint and replan against that state. A stale checkpoint is refused. If ownership/integrity cannot be established, do not modify or repair; retain evidence for explicit review. Cleanup of this disposable fixture is a separate deliberate test action.

## Observed separate-process resilience

| Test | Actual result |
|---|---|
| New fixture create | 40 explicit events / 20 scoped keys committed once |
| Fresh R process reopen | Exact previous checkpoint; all 40 replayed unchanged |
| Four conflict/stale/gap/delete events | Four hashed quarantine decisions, 40 accepted events / 20 keys preserved, replay unchanged |
| Actual interrupted writer | Child process staged 41st event, its head and checkpoint inside real transaction, confirmed uncommitted state, signaled coordinator; shell sent actual SIGKILL; exit status 137, **before COMMIT** |
| Fresh process after interruption | Exact prior checkpoint and 40-event durable state recovered by SQLite; explicit valid replan committed revision 41 |
| Simulated lost acknowledgement in separate process | Actual commit revision 42 completed and connection closed; child exited status 88 without supplying receipt |
| Fresh process reconciliation | Actual durable checkpoint showed 42 events / 20 keys / 4 quarantine; stale pre-commit plan refused; correct exact replay unchanged; no duplicate |
| Ownership and integrity guards | Wrong magic, altered table schema/checkpoint, symbolic link file and directory, unexpected file, traversal/URL and missing opt-in refused |
| Original APIs | 56 in-memory incremental + 62 strict input-guard expectations, 0 fail/warn/skip, including snapshot committed/unchanged |

The process-kill test is real, not a mocked rollback. Lost acknowledgement is an explicit process-exit simulation after real commit, not network failure. These observations apply to the isolated local SQLite fixture/configuration and do not constitute a generalized durability, service availability, clinical or regulatory claim. No large artifact uploaded; logs contain the observed markers, not raw clinical content.
