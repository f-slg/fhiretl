# Synthetic incremental event ledger — bounded experiment

Observed [CI run 52011104569](https://github.com/f-slg/fhiretl/actions/runs/52011104569), job 160813442353, exact tested runtime `578397be5cc9244f49a06e347573ab5b06a74740`, on separate development branch from `b07a3085ea22d09f749ba41f4b1524056eaba839`. First run passed. 56 focused test expectations and 62 existing strict input guard expectations, all 0 fail/warn/skip. Exact ordinary fhirviews `364106e780db7719f5d8e84be09b21ceddd60be9` installed; package source build/install and tests in verified OS network-isolated namespace, loopback only/no routes. No Firebird integration, stable source change, main merge, release or CRAN submission.

## Contract

This deliberately implements a small **metadata-only synthetic revision ledger**, not a resource store or production CDC engine. Only a dedicated caller-owned **in-memory SQLite connection** with no existing active transaction; no durable crash recovery or proof of real production privileges. Requires explicit source scope prefix demo-, event identity evt-, Patient resource id demo-, opaque version prefix v-, exact canonical positive sequence text, explicit previous_version (empty only initial), operation record/delete and literal JSON payload. Every input column is character, exact order. A record payload is one JSON object, exactly resourceType Patient, id held equal to source resource_id, meta.versionId equal to supplied version, active logical. Duplicate JSON members, invalid fields, nonminimal payloads, malformed identities and version omissions are refused before staging. No generator infers clinical identities, sequence or versions. Existing `etl_run()` NDJSON/gzip/full-snapshot path remains unmodified.

- Up to 100 source events per call, 16 KiB per payload, 1 MiB received payload per delivery, 1,000 rows per reserved metadata table. Bounds are not universal memory or workload guarantees.
- Exact wire payload hash and canonical event metadata determine event fingerprint; event and resource identity hashed with source scope, not patient matching. Raw payload, source ID, resource ID, event ID and credentials are not stored in event/head/quarantine tables. Hashes remain sensitive metadata, not anonymization.
- Initial revision requires sequence 1 and empty predecessor. Subsequent revision requires exact next sequence, exact predecessor version hash and unused version for the same scoped resource. Explicit guarded head update matches prior fingerprint, not arbitrary UPSERT.
- Within a batch, canonical sorting and conflict grouping are deterministic. Ambiguous event/sequence/version identities are all quarantined; no arbitrary winner. Event-id mutation, stale sequence, gap, incorrect predecessor, version reuse generate deterministic reason codes and hashed metadata. Quarantine replay never promotes the exact old event automatically, even when a missing predecessor is later supplied. A new explicit corrected source event identity is necessary. Explicit delete is quarantined unsupported; absence is never deletion. Other non-conflicting events may proceed in the same batch.
- Dry-run read transaction does not create or write ledger tables. Commit requires exact pre-state checkpoint, refuses stale plan and uses one local transaction for accepted immutable event log, guarded revision pointers, quarantine and checkpoint. Integrity checks include exact table schema, count bounds and content hash; unexpected triggers or mismatched checkpoint refuse automatic repair. Existing snapshot table and namespace are separate.
- If commit throws, outcome is unknown. No blind or automatic retries; inspect actual checkpoint on a still-valid dedicated connection with no active transaction before re-planning. If state cannot be established, discard this experimental in-memory ledger. No durable acknowledgement/restart protocol, concurrent writers or new general source connector claimed.

## Minimal use (synthetic only)

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
events <- data.frame(
  event_id = "evt-1", resource_id = "demo-p1", sequence = "1",
  version = "v-1", previous_version = "", operation = "record",
  payload = '{"resourceType":"Patient","id":"demo-p1","meta":{"versionId":"v-1"},"active":true}',
  stringsAsFactors = FALSE
)
plan <- etl_incremental_events(con, events, "demo-source")
stopifnot(plan$status == "dry-run")
result <- etl_incremental_events(con, events, "demo-source", dry_run = FALSE,
                                 expected_checkpoint = plan$checkpoint_before)
etl_incremental_checkpoint(con)
# Deliberately replan exact same event, then publish: unchanged, no new revision.
replay <- etl_incremental_events(con, events, "demo-source")
etl_incremental_events(con, events, "demo-source", dry_run = FALSE,
                       expected_checkpoint = replay$checkpoint_before)$status
DBI::dbDisconnect(con)
```

## Observed adversarial results

| Gate | Result |
|---|---|
| 40 explicit events, 20 distinct keys, two revisions per key | accepted, same digest after reversing delivery |
| Exact 40-event replay including intra-delivery duplicate | unchanged, 40 replayed; no mutation |
| Same event IDs and resource keys under another explicit source | independent scoped identity |
| Conflicting event ID, stale revision, gap, incorrect predecessor, version reuse, explicit delete, overlapping ambiguous revision groups | 11 metadata-only quarantine decisions, no accepted revision or key removal; repeat unchanged, 11 quarantine replays |
| Gap later filled | previous exact quarantined event remains quarantined; distinct explicitly reviewed replacement may advance |
| Failure injected after event/head writes but before checkpoint and commit | prior tables and checkpoint byte/representation-equivalent after rollback |
| Synthetic actual commit then lost acknowledgement | explicit outcome-unknown phase; actual checkpoint shows one committed event; stale retry refused; replan identifies replay |
| Strict boundaries | duplicate JSON, non-Patient, version mismatch, extra field, malformed sequence/version, non-demo scope, row cap, active transaction, file-backed SQLite and external head tampering refused |
| Existing full snapshot API / strict R4 input guard | committed then unchanged; separate 62 assertions pass |

No clinical inference, patient matching, deletion, production CDC, source streaming or durable recovery claim. The next design stage must specify persistent transactional receipt/outcome reconciliation, authorization, data retention/quarantine review, concurrent-writer semantics and exact model/profile controls before extending beyond this synthetic metadata-only experiment.
