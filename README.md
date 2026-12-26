# fhiretl

**Transactional FHIR analytics and offline construction pipelines for R.**
[Español](README.es.md) · [Roadmap](ROADMAP.md) · [Security](SECURITY.md)

**Development candidate 0.2.0.9000** (not a release, not submitted to CRAN).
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
remotes::install_github("f-slg/fhiretl", ref = "preflight/cran-fhiretl-0.1.0")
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


## Public API

| Function | Purpose | Does it execute by default? |
|---|---|---|
| `etl_run(files, view, con, table)` | Atomic local NDJSON/gzip → SQLite typed snapshot | Yes, on the caller-owned SQLite connection |
| `etl_checkpoint(con, table)` | Read integrity/provenance metadata | Local metadata read |
| `etl_source_registry()` | List 32 evidence-scoped routes | No connection |
| `etl_source_plan(source, connection)` | Static route and optional class inspection | No query/network |
| `etl_stream_dbi(con, query, params, callback)` | Reviewed bounded read batches | No, dry run |
| `etl_preview_fhir(con, query, mapping, ...)` | DBI → fhirbuild bounded offline graph/collection | No, dry run |
| `etl_preview_mongo(collection, columns, mapping, ...)` | Projected Mongo Extended JSON → offline graph | No, dry run |
| `etl_transaction_preview(bundle_json, base_url, ...)` | Structural R4 transaction review | No; execution restricted to explicitly fenced synthetic loopback mock |

### Source selection and scope

```r
registry <- etl_source_registry()
registry[, c("source", "status", "driver_route", "entrypoint", "evidence_url")]
etl_source_plan("postgresql", require_verified = TRUE)
etl_source_plan("oracle") # planned only; not execution permission
```

The eight verified database-source routes are **SQLite, PostgreSQL, MariaDB,
MySQL Community, DuckDB, MongoDB, ClickHouse and embedded H2**. One local
NDJSON analytics route and two local file preview routes are separately verified; 21 routes are planned. The
registry never installs software, acquires credentials, connects or identifies
a server. MariaDB and MySQL share an RMariaDB class; ODBC and JDBC classes do
not establish vendor identity. Evidence is scoped to the listed driver,
version, fixture and tested contract.

### PostgreSQL: one bound query, explicit lexical precision

Only use a caller-owned authorized **synthetic** PostgreSQL connection `pg`
with a fixture table `fictional(id, weight)` and a reviewed SELECT.
Provision authentication independently; the package does not manage passwords.
The exact CI uses PostgreSQL 16.8 and the RPostgres driver.

```r
mapping <- fhirbuild::build_mapping("Observation",
  fields = c(id = "id", "valueQuantity.value" = "weight"),
  constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
                   "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
q <- "SELECT id, weight::text AS weight FROM fictional WHERE id >= $1 ORDER BY id"
plan <- etl_preview_fhir(pg, q, mapping, params = list("demo-o1"))
# Explicit read of the authorized synthetic fixture only:
out <- etl_preview_fhir(pg, q, mapping, params = list("demo-o1"),
                        dry_run = FALSE, batch_size = 500L, max_rows = 10000L)
out$manifest
```

SQL-side text casts preserve the source lexical decimal; no claim is made that
the analytic SQLite REAL sink can recover original precision. SQL placeholders
are driver-specific. The preview's response is an offline collection manifest,
not a committed destination or a server receipt. PostgreSQL 1k/10k benchmark
and read-only failure/retry tests were separately verified on previous pins.

### MongoDB: explicit document projection

Use a caller-owned `mongolite` collection `documents` of synthetic documents
with BSON ObjectId `_id`, fixed-point Decimal128 `weight` and ISO UTC BSON
Date `time`. The tested MongoDB 7.0.16 + mongolite 4.1.0 adapter requests a
projected JSON cursor ordered by `_id`, and accepts only declared wrapper
shapes.

```r
columns <- c("_id" = "oid", weight = "decimal", time = "date")
m <- fhirbuild::build_mapping("Observation",
  fields = c(id = "_id", "valueQuantity.value" = "weight",
             effectiveDateTime = "time"),
  constants = list(status = "final", "code.text" = "Synthetic measurement",
                   "valueQuantity.unit" = "kg"))
etl_preview_mongo(documents, columns, m, query = "{}")
# Explicit synthetic read; default does not submit a find query.
etl_preview_mongo(documents, columns, m, dry_run = FALSE, max_rows = 100L)
```

BSON Int64/Double, nested arrays/documents, missing/null required fields and
unsupported date/decimal encodings are rejected. A wrapper-shaped literal
subdocument can be ambiguous with relaxed Extended JSON; this test does
not establish canonical BSON type provenance. Use explicit source schemas
and a read-only role; no durable Mongo resume token is implemented.

### ClickHouse: static reviewed SELECT via official ODBC

In the tested fixture, use caller-owned `ch` on ClickHouse 26.8.76.5 via the
official Unicode ODBC 1.7.0 driver and R `odbc` 1.7.2. This route **tested
static reviewed SELECT only, not prepared parameter binding**. Do not insert
user input into SQL or infer support for other ODBC engines.

```r
q <- paste(
  "SELECT id, toDecimalString(weight, 2) AS weight",
  "FROM fixture.fictional WHERE id >= 'demo-o1' ORDER BY id")
etl_preview_fhir(ch, q, mapping, dry_run = FALSE, max_rows = 2L)
```

The integration separately checks UInt64/Decimal128 lexical casts, read-only
fixture role and row/byte failure recovery. The exact run is
[ClickHouse static ODBC CI](https://github.com/f-slg/fhiretl/actions/runs/51978418791);
bound placeholders, timezone and server-side streaming memory are not verified.

### H2: opt-in exact embedded JDBC strategy

Independent integration validates embedded H2 2.5.252 in memory, H2 jar
SHA-256 `90b11dc413da82070ef15fc943282c1408e6ffd34fa68998335fea8603b5ff20`,
RJDBC 0.2-10, rJava 1.0-18, DBI 1.4.0 and Temurin Java 21.0.9+10-LTS.
Provision and verify the authorized H2 jar separately; package installation
does not fetch jars or configure Java. Use a caller-owned embedded in-memory
connection `h2` and static synthetic fixture. Only scalar text parameters and
explicit character projections are accepted.

```r
m <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
q <- 'SELECT ID AS "id" FROM SYNTHETIC WHERE ID >= ? ORDER BY ID'
etl_preview_fhir(h2, q, m, params = list("demo-p1"), strategy = "h2-rjdbc")
etl_preview_fhir(h2, q, m, params = list("demo-p1"), strategy = "h2-rjdbc",
                 dry_run = FALSE, max_rows = 10L)
```

The default `dbi-bind` strategy does not work for this specific RJDBC
prepare-at-send contract. The explicit adapter checks metadata, versions,
local in-memory URL shape and Java build; no generic JDBC, Oracle or SQL
Server support is implied. See [H2 guarded strategy](docs/adr/0012-h2-rjdbc.md)
and [consolidated H2 test](https://github.com/f-slg/fhiretl/actions/runs/51981138416).

### Payload limits, version and replay

```r
budget <- c(field = 1048576, document = 2097152,
            batch = 8388608, total = 67108864)
pins <- c(fhirviews = "672ada20e29a878cd34ea05a5efcc4d6674c1f09",
          fhirbuild = "aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3")
# On a previously authorized local fixture:
# etl_preview_fhir(pg, postgres_query, observation_mapping, dry_run = FALSE,
#                  byte_limits = budget, expected_engine_shas = pins)
```

Limits are positive bytes; document denotes a relational row or raw projected
Mongo document. A field/document/batch/cumulative overflow fails closed before
retaining the source batch. Driver fetch/prefetch happens first, and map/graph
heap, R object overhead and constructed output are not bounded by these input
payload limits. Expected engine SHA is optional; explicit pins must match before
source reads. Only FHIR R4 / 4.0.1 is implemented by these previews. Comparing
a previous manifest checks sorted logical identity set and exact collection
bytes; it is not an incremental cursor, source-side transaction or proof of
remote delivery. Protect all returned digests.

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
32 routes (8 DB-preview evidence, 2 local file preview, 1 local file analytics, 21 planned).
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
the consolidated source lane. Helios is a potential external interoperability
comparison/lab, **not an executed or verified fhiretl destination**. These are base R4 synthetic experiments, not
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

## CRAN preflight (not a submission)

[Local/package-check protocol](docs/cran-preflight.md) builds a source tarball
and runs `R CMD check --as-cran --no-manual` with pinned staged dependencies;
no Docker labs, jars or health data in the tarball. The optional fhirbuild
and fhircore projects are development candidates, not yet CRAN releases;
final release dependencies, multi-platform checks and maintainer review are
required before any formal submission.

### Dedicated all-resource ETL gate

The experimental mixed R4 gate checks the exact fhircore/fhirviews/fhiretl
catalogue agreement and every ordinary resource's common id/version projection,
content digest and replay. Special Bundle/Binary/Parameters are refused by
generic ETL and have separate explicit synthetic payload checks. Abstract and
unknown types fail closed. This is not full element coverage or clinical
validation. See [ADR 0013](docs/adr/0013-all-r4-etl-coverage.md).

### Experimental version-specific offline DBI preview

Separate `etl_preview_structural()` path uses exact shared fhircore/fhirbuild
model bytes to assemble restricted synthetic Patient/Observation for R4B/R5.
Explicit mapping, text source values, synthetic scoped IDs, exact dependency
pins, bounds and model-specific replay; requires a local pinned model directory.
No R4 mapping reuse, no server, clinical validation or SQL-on-FHIR for these
releases. See [ADR 0014](docs/adr/0014-versioned-structural-preview.md).

The version-specific structural experiment additionally targets DSTU2 1.0.2,
STU3 3.0.2 and experimental R6 6.0.0-snapshot1 for restricted synthetic
Patient/Observation fields. See [ADR 0015](docs/adr/0015-legacy-structural-preview.md).
DSTU1 remains inspector-only, not an ETL structural construction target.

## Unified development candidate: release coverage

| FHIR release | Exact release | Verified ETL scope |
|---|---|---|
| DSTU1 | 0.0.82 | Refused by ETL construction; inspector only in fhircore |
| DSTU2 | 1.0.2 | Limited offline structural Patient/Observation sample |
| STU3 | 3.0.2 | Limited offline structural Patient/Observation sample |
| R4 | 4.0.1 | 143 ordinary resource types: common id/version projection and SQLite replay; Bundle/Binary/Parameters explicitly separate |
| R4B | 4.3.0 | Limited offline structural Patient/Observation sample |
| R5 | 5.0.0 | Limited offline structural Patient/Observation sample |
| R6 | 6.0.0-snapshot1 | Experimental ballot snapshot, limited offline structural Patient/Observation sample |

No cross-release conversion or clinical profile validation is implied.
The prior experiment results are indexed in [candidate evidence](docs/unified-candidate.md).

The synthetic `demo-` scope is a caller convention, not anonymization, a PHI
detector, or a security boundary. Do not use real records until authorized
institutional deployment, independent security and clinical validation, and
applicable data-protection controls are in place.

### Proposed stable packaging preflight

See [release dependency and exact model provenance contract](docs/cran-preflight-0.2.0.md). Version 0.2.0 in this branch is a proposed local preflight, not a release. Published CRAN packages lack Git SHA fields; the opt-in release structural mode pins exact API versions and model SHA-256 without depending on RemoteSha. The development SHA mode remains the default.

### Strict NDJSON input boundary

Plain/gzip sources are scanned as decompressed raw bytes before text reading: 16 MiB per physical line, 128 nesting depth, valid UTF-8, no raw NUL and no duplicate decoded object member names (including nested arrays). Valid CRLF/no final LF and repeated values remain accepted. Unknown and special/abstract resource types remain rejected. This is an input contract, not clinical validation or an evaluator memory bound. Snapshot identities bind the input contract; explicitly replace earlier snapshots if needed. See [ADR](docs/adr/0016-strict-ndjson-input.md).

### Experimental local CSV and Parquet

See [local file ADR](docs/adr/0017-local-csv-parquet.md) for the explicit bounded offline `etl_preview_file()` source, verified on [dedicated CI 51993576967](https://github.com/f-slg/fhiretl/actions/runs/51993576967). No arbitrary SQL, remote S3 or Dux/Helios integration; optional DuckDB 2.0.1. File routes are not extra DB engines.

```r
# Explicit dry-run, then opt-in local synthetic preview
etl_preview_file("patient.csv", mapping,
  projection = c(id = "id", gender = "gender", big = "external_id"))
# Supply dry_run = FALSE to execute offline; no FHIR server is contacted.
```
