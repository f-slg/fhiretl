# Synthetic scale exercises

The branch-only CI runs `tests/integration/postgres-scale.R 1000 10000` against
a disposable PostgreSQL 16.8 service. Synthetic generated Observation rows have
stable IDs, an explicit decimal text cast, and a prepared bound parameter. It
checks exact source and unique resource counts, lexical decimal scale for every
resource, replay across batch partitions at 1k, duplicate identities across batches
(fail closed, no manifest or server writes), callback cancellation and cursor
cleanup, and rollback/retry after a server-side SQL error. The earlier SQLite
transaction suite remains the destination atomicity gate. These are separate
local preview and source-query tests, not a remote FHIR transaction trial.

Wall-clock time and rows/sec are printed by the script; GNU time reports peak
resident size for the entire process (including the R runtime and dependencies),
not per-resource allocation. No resource JSON, raw identifiers or artifacts are
uploaded. Benchmarks are observations of the runner, not service-level guarantees.

100k rows is an optional local experiment, not part of default CI:
run the pinned upstream packages and installed package against a dedicated
loopback synthetic PostgreSQL service using
`FHIRETL_POSTGRES_TEST=1 Rscript tests/integration/postgres-scale.R 100000`.
The script refuses more than 100k rows or more than three sizes. The preview
retains all bounded source groups in memory; do not assume constant memory or
production-scale readiness. Institutional deployment still requires resource
and profile validation, source least privilege, protected checkpoint and audit
storage, destinations with explicit authorization, retry reconciliation and
independent driver-specific integration. No real or production data.
