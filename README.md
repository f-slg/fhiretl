# fhiretl

**Transactional, reproducible FHIR analytics pipelines for R.**

[Español](README.es.md) · [Roadmap](ROADMAP.md) · [Challenges and limitations](#scope-and-safety) · [Security](SECURITY.md)

[![R-CMD-check](https://github.com/f-slg/fhiretl/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/f-slg/fhiretl/actions/workflows/R-CMD-check.yaml)
[![MIT license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.md)

**Development preview (0.0.0.9000).** It is not submitted to CRAN, not certified for clinical use, and does not claim interoperability with every FHIR server or implementation guide.

## Purpose

FHIR analytics requires more than converting a resource into rows. A pipeline
needs a repeatable definition, a recoverable publication step, clear handling
of invalid inputs, and evidence of precisely what it loaded.
fhiretl is the orchestration layer for these concerns in the R FHIR ecosystem.

| Layer | Responsibility |
|---|---|
| [fhirviews](https://github.com/f-slg/fhirviews) | Execute portable SQL on FHIR views and evaluate FHIRPath; access FHIR servers. |
| fhiretl | Validate the execution contract, stage typed tables, reconcile and publish snapshots, record provenance. |
| fhirbuild (companion project) | Construct and validate resources from explicit mappings. Not required by this package. |

This implementation delegates transformation semantics to the released
fhirviews public API (>= 0.5.1, including Spanish names). It does not fork or
rewrite the FHIRPath engine.

```mermaid
flowchart LR
  F["Local R4 NDJSON / gzip"] --> P["Preflight: resource shape + SHA-256"]
  V["Typed ViewDefinition"] --> E["fhirviews strict batch evaluation"]
  P --> E
  E --> S["SQLite typed staging"]
  S --> Q["Reconcile resources / rows and rehash inputs"]
  Q --> T["Atomic publish: table + current manifest"]
  Q --> R["On failure: rollback"]
```

## Installation and quick start

Requires R >= 4.1.0 and an available SQLite driver. These are synthetic
data, included in the package; internet is not needed to execute the pipeline.

```r
install.packages(c("pak", "RSQLite"))
pak::pak("f-slg/fhiretl")

library(fhiretl)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
files <- system.file("extdata", "patients.ndjson", package = "fhiretl")
view <- system.file("extdata", "patients-view.json", package = "fhiretl")
first <- etl_run(files, view, con, "patients", batch_size = 2L)
first$status                         # committed
DBI::dbReadTable(con, "patients")     # 3 rows
etl_checkpoint(con, "patients")     # metadata only
etl_run(files, view, con, "patients", batch_size = 2L)$status  # unchanged
DBI::dbDisconnect(con)
```

The included `ViewDefinition` explicitly declares FHIR primitive types, e.g.
`{"name":"birth_date","path":"birthDate","type":"date"}`. Nested select and
filter semantics are delegated to fhirviews, but result columns must be scalar;
this loader will not silently flatten collections.

## Publication and recovery guarantees

- Input identities are ordered SHA-256 hashes of local file bytes (compressed
  bytes for gzip). The run identity includes the view hash, destination, versions
  and batch size. Changing any of these makes a new snapshot.
- Every nonblank NDJSON line must contain a JSON object with a scalar
  resourceType. Top-level Bundles, arrays and strings are rejected before
  evaluation. FHIR profile conformance is a separate validation concern.
- The evaluator reads by bounded batches; validation preflight also streams
  the input. SQLite stage creation, append, count reconciliation, publication,
  and current checkpoint are performed in one database transaction.
- Retry after failure with corrected or immutable inputs. No partial rows
  are committed. A repeated identical active run returns `unchanged`.
- A different managed snapshot requires `replace = TRUE`. An unmanaged table
  is never silently overwritten. A missing or row-count/schema-inconsistent
  managed table is rejected rather than silently repaired.
- This is full-snapshot idempotence, **not resource-level deduplication or
  incremental upsert**. Multiple rows for a resource can be valid ViewDefinition
  output; no row keys or uniqueness are invented.
- The current manifest records source hashes, view hash, resource type, column
  types, counts, package/adapter versions and UTC commit time. It intentionally
  contains neither source paths nor raw resources. Retain the exact view and
  source files separately for reproducibility.

## Scope and safety

| Included | Not yet claimed |
|---|---|
| Local R4 NDJSON and .ndjson.gz | Bulk Data downloads, HTTP paging and incremental REST |
| RSQLite, typed scalar output | PostgreSQL, DuckDB, Parquet and other adapters |
| Full-snapshot atomic replacement | Incremental upserts and checkpoint offsets |
| Rollback with a redacted error phase/block/line | Quarantine with record-level reconciliation |
| Content hashes before and after processing | Immutable file snapshots and concurrent writers |
| Schema and row-count reconciliation | Detection of arbitrary external modifications with unchanged counts |

Do not modify an fhiretl-managed table or the reserved checkpoint/stage names
outside this package. Use immutable inputs and one dedicated SQLite connection
with no active transaction. Do not pass a connection to sensitive databases
unless you have authority to create or replace its tables. No remote server
writes or credential acquisition are implemented.

SQLite REAL is approximate for decimals. Partial dates and references remain
strings, and no timestamp or unit conversions are inferred. A valid
ViewDefinition and successful load are not evidence of clinical profile
conformance, legal compliance, or release readiness.

Treat extracted rows and databases as sensitive health information. Content
hashes can also be sensitive; the manifest is not a public anonymization
artifact. Do not commit real patient data, credentials, source extracts, or
SQLite databases to the repository. Use the included synthetic fixture.

## Verification strategy

`tests/testthat` covers typed loads, idempotence, managed replacement, failures
before and after staging, rollback, checkpoint consistency, malformed and
non-resource JSON, gzip, empty inputs, and schema/identifier rejection. The
workflow requests R release checks on Linux, Windows and macOS without
uploading build artifacts. Results are evidence only after a run succeeds;
no external pilot or independent benchmark has been completed for this preview.

References: [FHIR R4](https://hl7.org/fhir/R4/) ·
[SQL on FHIR](https://sql-on-fhir.org/) ·
[FHIR Bulk Data](https://hl7.org/fhir/uv/bulkdata/)

Author: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522)

## Candidate compatibility — 143-type coverage gate

Development branch **compat/fhirviews-0.7** targets the exact [fhirviews PR #49
candidate](https://github.com/f-slg/fhirviews/tree/672ada20e29a878cd34ea05a5efcc4d6674c1f09)
(672ada20e29a878cd34ea05a5efcc4d6674c1f09; package version 0.6.0.9000, a candidate for 0.7).
The dependency remains fhirviews >= 0.5.1: no draft dependency or Remotes
entry is pinned in DESCRIPTION. A separate branch-only GitHub Actions lane
installs the exact SHA, verifies the installed revision, and runs the same
package checks; no artifacts or dependency cache are uploaded by that lane.
The ordinary cross-platform CRAN dependency path remains intact.

The test suite freezes all 143 concrete resource type names from the
candidate's R4 mapping registry. It generates synthetic id and meta.versionId
fixtures for **every type**, plus a distractor of a different type, and runs
through the actual typed ViewDefinition evaluator, SQLite publication,
checkpoint and identical replay. It compares the snapshot to the runtime
registry when the installed upstream exposes it. A targeted mixed-type
test additionally checks a filtered Observation view, a reference and a
quantity choice value. This is a **143-type projection/persistence smoke
gate**, not a claim that all FHIR elements, profiles, construction, server
interactions, or reverse mappings are supported or validated. Passing results
require execution; see CI, not this text, for the current outcome. If the
installed fhirviews package records an exact Git SHA, fhiretl includes it in
the snapshot identity and manifest. Existing released builds without a Git
SHA retain their original run identity.

## Toward multi-source FHIR integration

See [ADR 0001](docs/adr/0001-multisource-to-fhir.md) for the connector matrix
and acceptance plan for Oracle, PostgreSQL, SQL Server, MySQL, MariaDB,
SQLite, DuckDB and MongoDB, including precision, checkpoints, credential
handling and reconciliation. The new experimental etl_stream_dbi() adapter
returns a redacted dry-run by default and can explicitly stream bounded
parameterized SELECT results to a callback. SQLite synthetic tests are
provided; other driver support remains unverified. It does not yet transform
or deliver resources to FHIR; the planned outbound adapter delegates mapping
to fhirbuild and client protocol operations to fhirviews. No FHIR writes are
enabled by default or implemented by this prototype.

## Experimental DBI-to-FHIR offline preview

The separate feature branch adds `etl_preview_fhir()`, delegating construction
and global graph checks to optional fhirbuild. Default dry run submits no SQL;
explicit `dry_run = FALSE` reads a trusted, ordered and bounded SELECT and
produces an offline collection digest and resource-count reconciliation. The
optional collection JSON is sensitive; no FHIR destination or server write
is supported. A previous manifest compares exact identity set, serialized
collection and engine versions. The query must have consistent snapshot and
stable ordering; entire bounded graph remains in memory. Exact numerics should
be explicitly cast to text where the driver would otherwise round them.

The feature-specific CI lane pins fhirviews and fhirbuild candidate commits,
checks SQLite unit tests and exercises RPostgres against a disposable PostgreSQL
service with synthetic rows. Other source drivers remain unverified.

The feature preview accepts explicitly only FHIR R4 (4.0.1), and rejects
other releases before SQL. Additional branch CI tests DuckDB and disposable
MariaDB with prepared queries and explicit DECIMAL/BIGINT text casts; consult
CI logs for actual results. This does not imply MySQL compatibility. Oracle,
SQL Server and MongoDB remain future driver-specific integrations.

### MongoDB (experimental, stacked document branch)

`etl_preview_mongo()` reads a bounded mongolite projected cursor, preserving
explicit ObjectId, Decimal128 scale and ISO UTC BSON date wrappers. No implicit
numeric or nested-document flattening: unsupported encodings and missing/null
required fields fail closed. Default plan does not submit a find query. The
same fhirbuild offline R4 graph and snapshot reconciliation are used. See
[ADR 0003](docs/adr/0003-mongo-preview.md) and CI for verified scope.

### Test-only FHIR destination (experimental)

`etl_transaction_preview()` validates a narrow R4 transaction plan offline;
explicit `execute = TRUE` is restricted to a literal HTTP loopback mock. It
requires version-preconditioned PUT, checks CapabilityStatement, reconciles
entry status and identity with redacted OperationOutcome severity counts, and
never retries POST. No production transport, authentication or server-side
clinical conformance claim. See [ADR 0004](docs/adr/0004-destination-mock.md).

### Snapshot integrity and analytic precision (hardening candidate)

SQLite managed snapshots use a canonical typed multiset digest in addition to
schema and row count; same-shape external alterations fail closed on replay.
Legacy checkpoints without content digest require a new managed table.
**Analytic decimal values are SQLite REAL (binary64), not exact decimal storage.**
The separate source-to-resource preview preserves explicit decimal text under
tested contracts; this does not make analytic SQL decimal output exact.
See [ADR 0005](docs/adr/0005-content-integrity.md).

### Payload bounds and optional engine SHA handshake

Bounded DBI/Mongo previews additionally enforce field, row/document, batch
and cumulative source payload sizes before retaining batches. This does not
bound driver prefetch or the global R graph heap. Optional exact Git SHA pins
check installed engines before source reads; stable callers can omit pins
and use the supported API. See [ADR 0006](docs/adr/0006-payload-bounds.md).

### MySQL Community source experiment

Separate isolated CI exercises MySQL Community 8.4.5 with the RMariaDB driver,
explicit UTC TIMESTAMP, unsigned BIGINT and DECIMAL text casts, bound SELECT
and bounded offline R4 previews. Success applies to this configuration, not
all MySQL or MariaDB versions. See [ADR 0009](docs/adr/0009-mysql-source.md).

## Experimental source connector planning registry

This draft lists verified synthetic source-route evidence separately from planned
enterprise, cloud, document, graph, key-value, search and file adapters. See
[the source connector matrix](docs/connector-registry.md). `etl_source_registry()`
and `etl_source_plan()` are offline metadata helpers; they do not enable a new
connection or authorize execution.
