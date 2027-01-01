# fhiretl 0.2.0.9001 (development)

- Add `etl_preview_file()`: an offline R4 preview from one local CSV or Parquet
  file, read through the optional DuckDB 2.0.1 driver with access to that file
  only. Columns are projected explicitly; decimals and large integers keep
  their exact text. The registry lists both routes as `verified_file_preview`.
- CSV reading does not detect anything automatically. With detection, DuckDB
  took rows starting with `#` as comments and dropped them without an error.

# fhiretl 0.2.0 (proposed, unreleased)

- Join the proposed 0.2.0 functions with the later corrections of
  0.0.0.9000 listed below: `server`, content hash in row order, time zone,
  foreign key and view protection, input in any locale.
- Accept only the 143 R4 row resource types in input lines and views.
  `Bundle`, `Binary`, `Parameters` and unknown types stop the load. The input
  policy is now `ndjson-v3`: existing snapshots need `replace = TRUE` once.
- Record the fhirviews commit, when the installation has it, and the decimal
  storage in the manifest. Refuse a checkpoint that is not a JSON object.
- `etl_preview_structural()` says that ids must start with `DEMO-`; before, it
  only reported a generic assembly error.

- Reject raw NUL, malformed UTF-8 and duplicate decoded JSON member names before checkpointing, including plain/gzip sources. Bound decompressed physical line size and nesting.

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

- Prevent snapshot replacement from deleting dependent rows through a SQLite
  foreign key to the destination or checkpoint table. Check declared column
  types even on empty tables and refuse
  temporary objects that shadow managed names. Detect generated columns,
  guard dependent SQL views, verify checkpoint writes and hash rows in
  explicit rowid order even when SQLite reverses unordered scans.
- Identify the installed JavaScript evaluator by SHA-256 when available.
  A development version number alone can cover different reference rules.
- Reject repeated JSON keys, raw or escaped NUL, unpaired surrogates and
  invalid UTF-8 before projection, including in gzip files. The new input
  policy limits each decompressed line to 16 MiB and nesting to 128 levels.
  Existing snapshots need one explicit replacement.
- Add `server` to `etl_run()` to scope reference keys to one source with a
  server-aware fhirviews. Record the scope hash and timezone. Roll back
  ambiguous multi-server joins reported by the engine without a scope.
- Store a SHA-256 of the loaded rows in the checkpoint (`content_sha256`) and
  compare it on every run, so rows edited by hand are no longer reported as
  "unchanged". Snapshots made before this change need `replace = TRUE` once.
- Replace a table that is used by an SQL view; it failed before.
- Do not open input lines that are file paths or URLs.
- Reject lines with data after a NUL byte; that data was dropped in silence.
- Read UTF-8 files in sessions with any locale.
- Include the session time zone in the run identity, because dates without a
  zone are compared in it. Snapshots made before this change
  need `replace = TRUE` once.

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
