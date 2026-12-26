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
