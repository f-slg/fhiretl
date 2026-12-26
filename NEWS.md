# fhiretl 0.2.0.9001 (development file source candidate)

- Add experimental guarded local CSV/Parquet offline R4 preview, separately recorded as two file source evidence routes.

# fhiretl 0.2.0 (proposed packaging preflight, not a release)

- Reject raw NUL, malformed UTF-8 and duplicate decoded JSON member names before checkpointing, including plain/gzip sources. Bound decompressed physical line size and nesting; retain ordinary R4 catalogue guard.

- Add explicit structural release capability and model-byte fingerprint gate without Git metadata; default candidate SHA gate unchanged.
- Declare proposed minimum upstream releases as optional dependencies; no bundled driver binaries or automatic source installation.

# fhiretl 0.2.0.9000 (unified development candidate)

- Consolidate the previously verified H2 configuration, all-R4 ordinary resource coverage, guarded special payload handling, and exact model-specific structural sample previews for DSTU2/STU3/R4B/R5/R6 snapshot. DSTU1 is refused.
- Preserve the R4 pipeline; check the exact staged source tarball and mixed R4 regression separately from prior external database and model laboratories.

# fhiretl 0.1.0.9000 (consolidated development candidate)

- Preserve local typed SQL on FHIR R4 snapshot staging, atomic publication and
  143-resource common-element projection/replay tests.
- Check managed SQLite content with typed multiset digest, including same-shape
  mutation detection; legacy checkpoints without digest fail closed.
- Explicitly disclose approximate SQLite REAL decimal semantics.
- Add bounded DBI streaming and offline fhirbuild graph previews with source
  counts, exact-byte collection/identity digests and replay reconciliation.
- Verify synthetic source configurations separately: SQLite, PostgreSQL,
  DuckDB, MariaDB and MySQL Community. MongoDB uses strict projected Extended
  JSON document preview, not implicit nested flattening or numeric coercion.
- Add payload byte limits after fetch and before graph accumulation; optional
  engine SHA pins and supported API gate before source reads.
- Add narrow version-preconditioned R4 transaction review with synthetic
  loopback-only execution, capability checks, exact keys/literal JSON,
  no POST retry, redacted response reconciliation.
- Include independent digest-pinned disposable HAPI roundtrip and surveillance
  lab scripts; no live exported transport or clinical validation claim.
- Consolidated CI combines previously tested source and mock configurations.
- Include offline evidence registry (32 routes; 8 DB-preview configurations,
  1 local file-analytics route, 23 planned). ClickHouse static official ODBC
  SELECT evidence only; no prepared binding claim. H2 explicit pinned
  embedded strategy only, no generic JDBC support.
- Candidate dependency regression pins fhircore and consolidated fhirbuild.
  Bulk Data/incremental replication, production destinations, institutional
  scoped identity, security and full profile validation remain pending.

# fhiretl 0.0.0.9000 (development)

- Introduce a local NDJSON-to-SQLite snapshot pipeline, using strict
  SQL on FHIR ViewDefinition evaluation from fhirviews.
- Stage rows and publish the managed destination and its manifest within
  one transaction; identical current snapshots return unchanged.
- Refuse unmanaged destinations and require explicit replacement permission.
- Record ordered source SHA-256s, view identity, version, counts and commit time.
- Include synthetic fixtures, failure/retry tests and CI matrix configuration.
- Bulk Data, incremental sync, quarantine routing and other destinations are planned.

- Add a compatibility branch CI lane pinned to fhirviews PR #49 candidate
  672ada20e29a878cd34ea05a5efcc4d6674c1f09; keep CRAN dependency compatibility.
- Add a 143-type common-element projection/persistence smoke gate based on a
  frozen registry, mixed-resource reference/Quantity/filter test, and exact
  Git SHA provenance when available. No resource-level profile validation or
  complete element coverage is claimed.

- Introduce experimental etl_stream_dbi() with a no-SQL dry-run default,
  driver-bound scalar parameters, bounded DBI fetch and redacted failures.
  Add a SQLite synthetic test and a driver-specific FHIR destination ADR;
  other connectors and outbound FHIR delivery remain planned.

- Documented detailed source quickstarts, evidence boundaries and staged CRAN preflight; no submission.
