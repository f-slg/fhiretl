# fhiretl

**Transactional FHIR analytics and offline construction pipelines for R.**
[Español](README.es.md) · [Roadmap](ROADMAP.md) · [Security](SECURITY.md)

**Development candidate 0.1.0.9000** (not a release, not submitted to CRAN).
No production deployment or clinical/profile certification is claimed.

## Architecture

| Package | Responsibility |
|---|---|
| [fhirviews](https://github.com/f-slg/fhirviews) | SQL on FHIR ViewDefinitions, FHIRPath, FHIR protocol client, resource construction primitives |
| [fhirbuild](https://github.com/f-slg/fhirbuild) | Explicit tabular mappings and offline resource graph construction |
| **fhiretl** | Source reads, bounded previews, repeatable analytics snapshots, provenance and reconciliation |

```mermaid
flowchart LR
  S["DBI / document data"] --> P["Bounded projection and source read"]
  P --> B["fhirbuild offline graph"]
  B --> M["Collection preview + reconciliation"]
  F["Local FHIR R4 NDJSON"] --> V["fhirviews typed ViewDefinition"]
  V --> T["SQLite staging + typed content digest"]
  T --> C["Atomic table + checkpoint"]
  M -. "Separate test-only path" .-> H["Disposable HAPI via fhirviews client"]
```

## Install this exact development candidate

The normal analytic loader supports fhirviews >= 0.5.1; offline construction
requires optional fhirbuild. For reproducible candidate testing, use a separate
development R library and the **exact tested** upstream revisions:

```r
install.packages(c("remotes", "RSQLite"))
remotes::install_github("f-slg/fhirviews",
  ref = "672ada20e29a878cd34ea05a5efcc4d6674c1f09")
remotes::install_github("f-slg/fhircore",
  ref = "05c2a73b8d82678a2fbaabf9ca66baee63d4e351")
remotes::install_github("f-slg/fhirbuild",
  ref = "aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3")
remotes::install_github("f-slg/fhiretl", ref = "candidate/0.1.0")
```

The optional exact engine SHA handshake checks installed provenance before
source reads; it is not cryptographic package attestation. Other driver
packages are supplied by the caller, not installed automatically.

### Local synthetic FHIR analytics

```r
library(fhiretl)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
files <- system.file("extdata", "patients.ndjson", package = "fhiretl")
view <- system.file("extdata", "patients-view.json", package = "fhiretl")
etl_run(files, view, con, "patients")$status # committed
DBI::dbReadTable(con, "patients")
etl_checkpoint(con, "patients")
etl_run(files, view, con, "patients")$status # unchanged
DBI::dbDisconnect(con)
```

Every nonblank NDJSON line must be literal JSON object text. Typed scalar
ViewDefinition evaluation is delegated to fhirviews. Input SHA-256 and row
counts are verified; typed SQLite multiset digest detects same-shape external
edits; publication and checkpoint commit together. Replacement of a distinct
managed snapshot requires explicit permission. Old checkpoints without a
supported digest fail closed. **SQLite REAL analytics are binary64, not exact
decimal storage**; semantic FHIR validation is separate.

### Bounded offline resource construction

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(con, "synthetic", data.frame(id = c("demo-a", "demo-b")))
mapping <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
etl_preview_fhir(con, "SELECT id FROM synthetic ORDER BY id", mapping)
# Default dry-run: no SQL. Explicit FALSE permits reading the local test source.
result <- etl_preview_fhir(con, "SELECT id FROM synthetic ORDER BY id", mapping,
                          dry_run = FALSE, max_rows = 2L)
result$manifest
DBI::dbDisconnect(con)
```

`etl_stream_dbi()` streams reviewed bound SELECT queries and preserves the
driver's primitive data representation. `etl_preview_fhir()` delegates the
bounded global graph to fhirbuild. `etl_preview_mongo()` uses strict projected
Extended JSON for text, ObjectId, fixed-point Decimal128 and ISO UTC BSON date
wrappers. No arbitrary flattening, Int64/Double coercion, null substitution or
unambiguous BSON wrapper provenance guarantee. Both previews cap received
field/document/batch/total payloads **after driver fetch, before accumulation**;
this is not a driver prefetch/heap bound. Use reviewed, read-only source roles,
stable ordering and consistent snapshots. See [payload contract](docs/adr/0006-payload-bounds.md).

## Verified source configurations and evidence

The following configurations were exercised independently in candidate branch
CI with exact dependencies. The previous consolidated source matrix was green
with the original fhirbuild pin; the new dependency regression rechecks package
and PostgreSQL. Other engine evidence retains its original commit and pins. This is not
all datatype, driver, platform or production behavior.

| Source | Tested configuration and scope |
|---|---|
| SQLite | RSQLite synthetic typed source and atomic analytics sink, content digest/replay |
| PostgreSQL | 16.8 + RPostgres, bound query, decimal text, stream/replay, rollback/cancellation; previous 1k/10k synthetic benchmark |
| DuckDB | R package 2.0.1, explicit BIGINT/DECIMAL text casts and offline preview |
| MariaDB | 11.4.5 + RMariaDB 1.4.0, bound query and exact text casts |
| MySQL | Community 8.4.5 + RMariaDB 1.4.0, separately tested unsigned BIGINT/DECIMAL/UTC TIMESTAMP |
| MongoDB | 7.0.16 + mongolite 4.1.0, selected Extended JSON wrappers, bounds and replay |
| ClickHouse | 26.8.76.5 + official ODBC 1.7.0 / R odbc 1.7.2, static SELECT (binding not tested), UInt64/Decimal128 text and bounded replay; [prior source CI](https://github.com/f-slg/fhiretl/actions/runs/51978418791) |
| H2 | 2.5.252 embedded in-memory only, explicit `strategy = 'h2-rjdbc'`, RJDBC 0.2-10 / rJava 1.0-18 / DBI 1.4.0 / Temurin 21.0.9+10; text binds/projections, bounds/replay. Other JDBC engines not verified. |
| Oracle / SQL Server | **Not verified**; separate environments and driver contracts |

Use `etl_source_registry()` and `etl_source_plan()` for static planning of
32 routes (8 DB-preview evidence, 1 local file analytics, 23 planned).
These functions do not connect, acquire credentials or authorize execution.
See [source registry](docs/connector-registry.md).

The R4 resource registry test exercises common id/meta.versionId elements
through the actual evaluator and SQLite for 143 types, not full resource or
profile validation. Earlier PostgreSQL scale observations: [1k and 10k source
benchmark](https://github.com/f-slg/fhiretl/actions/runs/51967780687);
100k is optional and was not run. See [benchmark protocol](docs/benchmark.md).

## Destination safety and separate HAPI experiments

`etl_transaction_preview()` reviews version-preconditioned R4 PUT transactions
offline by default. Execution is **restricted to the synthetic loopback mock**,
with fixture flag, sentinel, minimal demo Patient, exact keys and explicit
version/conditional identifier. It does not enable real destinations; POST
never retries automatically and uncertain results require reconciliation.
See [destination ADR](docs/adr/0004-destination-mock.md).

The archived CI-only lab scripts use the existing pinned fhirviews client on
a digest-pinned HAPI 8.12.0 disposable container with generated marker and
loopback binding. Prior [two-resource roundtrip](https://github.com/f-slg/fhiretl/actions/runs/51973637528)
and [eight-resource surveillance cohort](https://github.com/f-slg/fhiretl/actions/runs/51974335800)
passed on their exact experiment commits. No heavy HAPI rerun is part of
the consolidated source lane. These are base R4 synthetic experiments, not
WHO/Ecuador profile conformance, epidemiological or clinical certification.
See [roundtrip ADR](docs/adr/0007-disposable-hapi.md) and [cohort ADR](docs/adr/0008-surveillance-cohort.md).

## Institution-facing limitations

- No production transport, credential acquisition, Bulk Data or incremental
  replication, durable source offsets, multi-facility identity matching,
  record-level quarantine, or fully verified database drivers.
- The checkpoint is a local consistency digest, not authentication against
  an actor with write access to both data and checkpoint. Protect digests and
  extracted payload as sensitive. Use immutable inputs and dedicated connections.
- A valid resource, successful transaction or analytics replay is not clinical
  profile/terminology validation, legal compliance or clinical safety evidence.
- Cross-source identity needs trusted source namespace, exact FHIR release and
  explicitly resolved ambiguity before multiple facilities are combined.
- Never commit protected health data, source extracts or credentials.

[API and connector ADRs](docs/adr/) · [FHIR R4](https://hl7.org/fhir/R4/) ·
[SQL on FHIR](https://sql-on-fhir.org/)

Author: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522) · MIT
