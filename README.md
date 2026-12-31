# fhiretl <img src="man/figures/logo.png" align="right" height="120" alt="fhiretl hexagonal logo" />

**Transactional HL7® FHIR® analytics and bounded offline construction pipelines for R.**

[Español](README.es.md) · [Roadmap](ROADMAP.md) · [Security](SECURITY.md) · [MIT license](LICENSE.md) · [Six-project capability matrix](https://github.com/f-slg/fhiretl/blob/acf89d0b50701b246f55e9006196b5647bbcca2d/docs/SIX-PACKAGE-CAPABILITY-MATRIX.md)

> **This development branch uses 0.0.0.9000.** It loads a complete
> local NDJSON snapshot into SQLite. The historical **0.2.0** candidate
> and the experimental adapters described below have separate source
> commits. Check the revision before relying on a feature.

## Try a local snapshot

With DBI, RSQLite and fhirviews installed, this example loads three synthetic
patients into an in-memory database. Repeating the same load leaves the
rows and the checkpoint unchanged.

```r
library(fhiretl)
local({
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con))
  f <- system.file("extdata", "patients.ndjson", package = "fhiretl", mustWork = TRUE)
  v <- system.file("extdata", "patients-view.json", package = "fhiretl", mustWork = TRUE)
  first <- etl_run(f, v, con, "patients")
  again <- etl_run(f, v, con, "patients")
  checkpoint <- etl_checkpoint(con, "patients")
  stopifnot(first$status == "committed", again$status == "unchanged",
            checkpoint$rows == 3L, checkpoint$input_policy == "ndjson-v2",
            identical(first$manifest$run_id, again$manifest$run_id))
})
```

Before migrating an existing snapshot, review the source files, dependent
tables and indexes. The new `ndjson-v2` input policy requires one explicit
`replace = TRUE` for older checkpoints. A foreign key pointing to the table
blocks replacement. A schema change that breaks a working SQL view rolls
back. Rebuild any indexes and triggers you need after a successful swap.

For reference keys, pass `server` to `etl_run()` with a server-aware
version of fhirviews. Process each source separately. References to other
servers produce missing keys and a warning. The checkpoint stores a hash
of the scope and the installed JavaScript evaluator when present. See
`?etl_run` for input limits and compatibility.

## Current evidence map (26 December 2026)

The [exact six-project capability matrix](https://github.com/f-slg/fhiretl/blob/acf89d0b50701b246f55e9006196b5647bbcca2d/docs/SIX-PACKAGE-CAPABILITY-MATRIX.md) distinguishes current main, prepared ordinary archives and development evidence. Current ordinary **0.2.0** source remains `c64693403fb1b0ef24b8477452f0848738b9a37e`, tested with the five-package frozen version vector. The latest development ETL candidate used by strict cross-family QA is `1fc072e74ddd7363a2f4541864dc68d8540ebb32` (0.2.0.9001). It is **not** the prepared archive or default branch. The [renamed six-project integration CI 52031657764](https://github.com/f-slg/fhirstack/actions/runs/52031657764) tested exact strict development pins and two separate fhircdm lanes; no broader integration is implied.

- **Broad R4:** [strict wire + ETL 52026692069](https://github.com/f-slg/fhirstack/actions/runs/52026692069) executed 147 example/synthetic wires spanning all 143 ordinary R4 row resource types with 143 separate managed SQLite tables, exact source/typed content/identity reconciliation and unchanged replay. Duplicate-member and invalid UTF-8 replacement refused, prior table/checkpoint preserved. Bundle, Binary and Parameters are 3 additional concrete special payload types (separate explicit paths); Resource/DomainResource are abstract. Input examples are not a collectively closed graph and this does not validate every field, clinical profile or every version. [Exact report](https://github.com/f-slg/fhirstack/blob/6f762fa297a314dd4c7980f1db2128401cf86b5e/benchmarks/R4-STRICT-ETL-OBSERVED.md).
- **Why exact engine pins matter:** fhirviews true PR49 head `672ada20e29a878cd34ea05a5efcc4d6674c1f09` and its strict descendant `8c5f4805699398f66080965fe4de7cf87510d8de` both report 0.6.0.9000 (planned 0.7.0), not a published 0.7.0 release. Both have bounded positive 143-type assembly, but only the latter exports the strict JSON reader required by the reviewed strict integrated lane. [Two-lane comparison](https://github.com/f-slg/fhirstack/actions/runs/52025738599).
- **Sources:** eight specific proven database preview configurations, not 32 database connectors. On the earlier tested `b07a3085ea22d09f749ba41f4b1524056eaba839` development stack, PostgreSQL/MySQL/Mongo [52002562398](https://github.com/f-slg/fhiretl/actions/runs/52002562398), MariaDB/ClickHouse/H2 [52003372264](https://github.com/f-slg/fhiretl/actions/runs/52003372264), and SQLite/DuckDB [51998971375](https://github.com/f-slg/fhiretl/actions/runs/51998971375) were separately reconfirmed under explicit scopes. Later registry: 8 DB previews, 2 file formats, 1 NDJSON analytics, 21 planned. Oracle and SQL Server remain unverified. Firebird experiments below are not promoted to stable or registry support.
- **Bounded lifecycle metadata experiment:** [52011104569](https://github.com/f-slg/fhiretl/actions/runs/52011104569) exact development `578397be5cc9244f49a06e347573ab5b06a74740` tested 40 synthetic events/20 identities, replay, 11 quarantine cases, rollback and simulated lost acknowledgement (outcome unknown, no automatic retry). Not installed by the ordinary archive, not persistent CDC, durable clinical store or crash recovery. Ordinary `etl_run` remains atomic per-table full snapshot, not a cross-table/distributed transaction.
- **Independent production gates:** official validators, terminology/IG alignment, real authorized deployments, license/brand permission, security/privacy and operational resilience still require independent verification. No new CRAN submission, release or clinical certification.

## What fhiretl does

Transforming FHIR resources into tables is one part of the problem. A health-data pipeline also needs reproducible input identities, explicit source projections, bounded reads, transactional publication, replay detection, and safe failure behavior. fhiretl organizes those responsibilities in the R FHIR family.

| Package | Responsibility |
|---|---|
| [fhircore](https://github.com/f-slg/fhircore) | Exact model fingerprint, release metadata, identity/reference and loss-report primitives |
| [fhirbuild](https://github.com/f-slg/fhirbuild) | Explicit mappings and offline linked resource construction |
| [fhirviews](https://github.com/f-slg/fhirviews) | FHIRPath, SQL on FHIR ViewDefinitions and protocol client |
| **fhiretl** | Bounded source reads, local construction previews, local analytics, atomic SQLite snapshots and reconciliation |
| [fhirstack](https://github.com/f-slg/fhirstack) | Explicit companion compatibility checks and synthetic integration demonstration |
| [fhircdm](https://github.com/f-slg/fhircdm) | Independent experimental FHIR→CDM previews (OMOP; separate PCORnet subset), not part of the five frozen archives |

```mermaid
flowchart LR
  S["Reviewed DBI / projected document source"] --> P["Bounded extraction + explicit text projections"]
  P --> B["fhirbuild offline graph / structural preview"]
  C["fhircore exact local model"] --> B
  B --> M["Local R4 collection / resource preview + manifest"]
  F["Local R4 NDJSON / gzip"] --> V["fhirviews typed ViewDefinition"]
  V --> T["SQLite staging + typed content digest"]
  T --> Q["Reconcile and commit"]
  Q --> K["Atomic table + checkpoint"]
  Q --> R["On failure: rollback"]
  M -. "Separate isolated experiments" .-> H["Synthetic transaction review / disposable HAPI"]
```

## Install exact proposed stable source versions

Requires R >= 4.1.0. Use a separate R library and the already-tested ordinary source tarballs, not GitHub-install metadata that marks a candidate SHA. The [final source freeze](https://github.com/f-slg/fhircore/blob/qa/final-five-source-freeze-no-submission/docs/FINAL-FIVE-SOURCE-FREEZE.md) records provenance, per-tarball SHA-256, observed compatibility and a short-lived [GitHub Actions ZIP](https://github.com/f-slg/fhircore/actions/runs/52006642444/artifacts/17935057207) (expires January 9, 2027 at 21:03 UTC). It is not a release or CRAN submission; the repository and artifact are accessible to signed-in GitHub users. Rebuild from the exact public source commits when necessary, rather than a moving branch:

| Package | Proposed version | Exact source |
|---|---|---|
| fhirviews | 0.6.0 | [364106e](https://github.com/f-slg/fhirviews/tree/364106e780db7719f5d8e84be09b21ceddd60be9) |
| fhircore | 0.1.0 | [af19c2e](https://github.com/f-slg/fhircore/tree/af19c2e66c9910ada47d05b273dc464cea5b518f) |
| fhirbuild | 0.2.0 | [5daf912](https://github.com/f-slg/fhirbuild/tree/5daf912fe55df48e7f20b7c8cda103540d83495c) |
| fhiretl | 0.2.0 | [c646934](https://github.com/f-slg/fhiretl/tree/c64693403fb1b0ef24b8477452f0848738b9a37e) |
| fhirstack | 0.1.0 | [ff680e2](https://github.com/f-slg/fhirstack/tree/ff680e2f21cb4a786686018bcb8afc6644953da2) |

With the ZIP extracted into the current directory, first verify the SHA-256 values against the manifest. In R, install dependencies in an authorized library and install the source archives in order:

```r
install.packages(c("cli", "httr2", "jsonlite", "rlang", "V8",
                   "digest", "DBI", "RSQLite"))
archives <- c("fhirviews_0.6.0.tar.gz", "fhircore_0.1.0.tar.gz",
              "fhirbuild_0.2.0.tar.gz", "fhiretl_0.2.0.tar.gz",
              "fhirstack_0.1.0.tar.gz")
for (f in archives) install.packages(f, repos = NULL, type = "source")
stopifnot(packageVersion("fhiretl") == "0.2.0")
fhirstack::stack_release_check(strict = TRUE, capabilities = TRUE,
                              fhirviews_version = "0.6.0")
```

For manual rebuild: clone each repository, detach at the full commit in the table and run `R CMD build <checkout-directory>` followed by `R CMD INSTALL <archive>` in the same order. Building fhirviews vignettes also requires knitr, rmarkdown and Pandoc. A compiler/toolchain may be needed for dependencies on some systems. Driver packages and Java/server software are separately managed; no automatic driver, JAR, model archive or credential installation is performed. The exact frozen artifacts are from Linux R 4.6.2; a rebuild may have different archive hashes.

The existing published-baseline contract uses fhirviews **0.5.1**. The corrective **0.6.0** version must be selected explicitly; the unchanged default fhirstack gate continues targeting 0.5.1. Both exact ordinary ETL release vectors passed the R5 model and R4 preview smoke; candidate SHA mode is separate. Neither version metadata nor Git provenance provides cryptographic installed-package attestation.

## Quick start: two synthetic Patients, local analytics and replay

This example follows the verified ordinary source R4 path. All resources are fictional. The only write is to an explicitly created in-memory SQLite database; no FHIR endpoint is called.

```r
library(fhiretl)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
path <- tempfile(fileext = ".ndjson")

m <- fhirbuild::build_mapping("Patient", fields = c(id = "patient_id"))
source <- fhirbuild::build_source(
  data.frame(patient_id = c("release-demo-p1", "release-demo-p2")), m)
graph <- fhirbuild::build_graph(list(patients = source))
fhirbuild::build_write(graph, path)

view <- system.file("extdata", "patient-id-view.json", package = "fhirstack",
                    mustWork = TRUE)
first <- etl_run(path, view, con, "patients", batch_size = 1L)
first$status                             # "committed"
DBI::dbReadTable(con, "patients")         # two synthetic IDs
etl_checkpoint(con, "patients")         # current provenance
etl_run(path, view, con, "patients", batch_size = 1L)$status # "unchanged"
DBI::dbDisconnect(con)
unlink(path)
```

An included independent demo also uses `system.file("extdata","patients.ndjson", package="fhiretl")` and `patients-view.json`. ViewDefinitions explicitly declare scalar primitive column types; evaluation is delegated to fhirviews, not rewritten by fhiretl.

### Offline construction preview from a bounded source

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(con, "synthetic", data.frame(id = c("demo-a", "demo-b")))
DBI::dbExecute(con, "PRAGMA query_only=ON")
mapping <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
q <- "SELECT id FROM synthetic ORDER BY id"
plan <- etl_preview_fhir(con, q, mapping, max_rows = 2L) # dry-run
out <- etl_preview_fhir(con, q, mapping, max_rows = 2L,
                        dry_run = FALSE, include_bundle = TRUE)
out$manifest$resources                 # 2
DBI::dbDisconnect(con)
```

Only R4 (4.0.1) uses this generic mapped construction path; the output is a local graph/collection preview, not a remote transaction receipt.

### Version-specific structural preview

`etl_preview_structural()` is a separate restricted synthetic Patient/Observation path for DSTU2 (1.0.2), STU3 (3.0.2), R4B (4.3.0), R5 (5.0.0) and experimental R6 snapshot (6.0.0-snapshot1), subject to exact local model bytes and shared build API. It is not a general converter, universal structural assembler, SQL-on-FHIR implementation for later releases, or clinical validator. DSTU1 and R4 use different routes.

For example, with previously verified extracted R5 StructureDefinition files at `model_r5`, use the explicit ordinary release vector:

```r
# model_r5 must be an authorized local directory, not a URL.
versions <- c(fhirviews = "0.6.0", fhirbuild = "0.2.0", fhircore = "0.1.0")
pin <- "sha256:f5f9b92e2c9556f82891795bf0d18b870019a4e296ea8b3d456efd440f95b2e1"
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(con, "demo",
  data.frame(id = c("DEMO-P1", "DEMO-P2"), active_text = c("true", "false")))
DBI::dbExecute(con, "PRAGMA query_only=ON")
result <- etl_preview_structural(con,
  "SELECT id, active_text FROM demo ORDER BY id",
  resource = "Patient", fields = c(id = "id", active = "active_text"),
  target_fhir_version = "5.0.0", model_directory = model_r5,
  source_scope = "demo-release", engine_mode = "release",
  expected_versions = versions, expected_model_manifest = pin,
  dry_run = FALSE, include_resources = TRUE)
result$manifest$resources # 2
DBI::dbDisconnect(con)
```

This R5 case and mismatched version/model/SHA refusals actually passed with both exact ordinary dependency lanes (see [ETL preflight](https://github.com/f-slg/fhiretl/actions/runs/52005368896)). Model files are not included in the package. The default candidate mode instead requires explicit matching engine/core SHA pins; do not mix the two contracts. Read the [exact model preparation and verification evidence](https://github.com/f-slg/fhircore/blob/qa/final-five-source-freeze-no-submission/docs/FINAL-FIVE-SOURCE-FREEZE.md).

## Public API — proposed 0.2.0

| Function | Purpose | Default execution |
|---|---|---|
| `etl_run()` | R4 NDJSON/gzip → SQLite typed full snapshot | Local transaction |
| `etl_checkpoint()` | Current table provenance and integrity metadata | Local read |
| `etl_source_registry()` / `etl_source_plan()` | Static evidence-scoped planning/class inspection | No network/query |
| `etl_stream_dbi()` | Reviewed bounded SELECT batches with explicit driver strategy | Dry-run |
| `etl_preview_fhir()` | R4 DBI → offline mapped graph/collection | Dry-run |
| `etl_preview_mongo()` | Projected Extended JSON → offline graph | Dry-run |
| `etl_preview_structural()` | Exact model, restricted synthetic version-specific preview | Dry-run |
| `etl_transaction_preview()` | Separate synthetic transaction review | Review only by default; fenced loopback mock only |

## Eight tested database-source configurations

Evidence is for **specific synthetic fixture configurations** and exact runtime/dependency pins, not a guarantee for every database version, data type, driver or production workload. SQLite is the only tested analytics destination. Other engines below are **sources for local preview**, not writable destinations. The proposed 0.2.0 registry has 32 planned/evidence-scoped routes: 8 DB preview, 1 local NDJSON analytics, 23 planned. Later development adds separate file-preview routes; Firebird remains planned in the runtime registry.

| Source | Exact tested route and scope | Evidence |
|---|---|---|
| SQLite | RSQLite, local typed source/atomic analytics, commit and unchanged replay | [Final ordinary chain](https://github.com/f-slg/fhircore/actions/runs/52006642444), [default regression](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| PostgreSQL | 16.8 / RPostgres 1.5.0, 2/3 fixture rows; bound filter, signed BIGINT/DECIMAL casts, UTC, null/identity refusal, strict wire/view/replay | [Latest heterogeneous CI](https://github.com/f-slg/fhiretl/actions/runs/52002562398) |
| MySQL Community | 8.4.5 / RMariaDB 1.4.0, 2/3 rows; bound filter, unsigned BIGINT/DECIMAL lexical precision, UTC/null/refusals | [Latest heterogeneous CI](https://github.com/f-slg/fhiretl/actions/runs/52002562398) |
| MongoDB | 7.0.16 / mongolite 4.1.0; explicit ObjectId/Decimal128/ISO UTC projection, null/missing/Double refusal, strict R4 replay | [Latest heterogeneous CI](https://github.com/f-slg/fhiretl/actions/runs/52002562398) |
| MariaDB | 11.4.5 / RMariaDB 1.4.0; 2/3 rows, signed BIGINT/DECIMAL casts, UTC/null/refusal/replay | [Remaining engines CI](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| ClickHouse | 26.8.76.5 / official ODBC 1.7.0 + R odbc 1.7.2; 2/3 rows, static trusted SELECT only, UInt64/Decimal128 text, date, bounds, read-only role and recovery | [Remaining engines CI](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| H2 | Embedded in-memory 2.5.252, explicit `h2-rjdbc`, RJDBC 0.2-10, rJava 1.0-18, DBI 1.4.0, Temurin 21.0.9+10-LTS; text binds/projections, literal isolation and replay | [Remaining engines CI](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| DuckDB | R package 2.0.1; local DBI source query, explicit integer/decimal text projections, preview | [Source configuration CI](https://github.com/f-slg/fhiretl/actions/runs/51968403633) |

The six heterogeneous routes rechecked on later experimental candidates used fhirviews `8c5f4805699398f66080965fe4de7cf87510d8de`, fhirbuild `5d9c4b6a7c03db4170782bd53c7e37a344498c77` and fhircore `af19c2e66c9910ada47d05b273dc464cea5b518f`; those results are not all tests of the final frozen ordinary tarballs. A prior [PostgreSQL 1k/10k synthetic benchmark](https://github.com/f-slg/fhiretl/actions/runs/51967780687) is separate, not a national-scale SLA. ClickHouse parameter binding is **not** verified; arbitrary or untrusted SQL is never a permitted use. No generic JDBC or ODBC claim follows from H2/ClickHouse.

```r
registry <- etl_source_registry()
registry[, c("source", "status", "driver_route", "entrypoint", "evidence_url")]
etl_source_plan("postgresql", require_verified = TRUE)
etl_source_plan("oracle") # planned only, not an execution authorization
```

Oracle, Microsoft SQL Server, IBM Db2, SAP HANA, Snowflake, BigQuery, Redshift, Databricks, Spark, Trino, Presto, CouchDB, Cassandra, Redis, Neo4j, DynamoDB, Elasticsearch/OpenSearch and other listed routes are **not verified**. A connection class alone cannot identify a vendor or establish read-only access.

### Later experimental work (not in proposed stable 0.2.0)

- **CSV and Parquet:** [development file candidate](https://github.com/f-slg/fhiretl/tree/b07a3085ea22d09f749ba41f4b1524056eaba839) uses explicit local file paths, bounded size/rows/bytes, declared projections and rejects unsupported types/encodings rather than silently coercing. [Strict file CI](https://github.com/f-slg/fhiretl/actions/runs/51994783039) produced two synthetic R4 resources per format with exact text/replay, plus 18 explicit refusals (URL/glob, oversize, row/payload limit, wrong projection, duplicate header/identity, malformed/NUL/invalid UTF-8/null CSV, invalid/non-UTC datetime, floating/naive time/null/nested Parquet). Source-change reconciliation and redacted dry-run also passed. Not an arbitrary file, cloud warehouse, Arrow or production ingestion claim.
- **Firebird:** [PR #23 exact runtime e6887ae](https://github.com/f-slg/fhiretl/tree/e6887ae79cb0c61951d625c92d1a5e0979b8cea8), [observed fixture-only evidence](https://github.com/f-slg/fhiretl/blob/docs/firebird-fixture-evidence/docs/FIREBIRD-FIXTURE-ADAPTER-OBSERVED.md). Explicit local fixture strategy, Firebird 5.0.4 / Jaybird 6.0.7 exact loaded JAR digest, fixed SELECT, one bounded scalar text parameter, at most two rows, read-only flag and designated synthetic reader. Two Observation resources retained lexical integer/decimal/date and source NULL; strict wire/local view/replay, eight refusals, denied INSERT, literal isolation and recovery passed [dedicated CI](https://github.com/f-slg/fhiretl/actions/runs/52004716720). **Not a general Firebird connector, not registry promotion, not part of stable source freeze.**

- **Firebird native ODBC alternative:** [QA 52026639177](https://github.com/f-slg/fhiretl/actions/runs/52026639177) used official Firebird 5.0.4, ODBC **3.5.0-rc3 prerelease** and R odbc 1.7.2. Existing default DBI bind on two reviewed local queries, signed integer/decimal/date/NULL, two Observation, row/field/null identity refusals, denied INSERT and recovery. [Exact driver/fixture hashes](https://github.com/f-slg/fhiretl/blob/3e1316654bb8ca8f502c6de1382ee0b30e56470b/docs/firebird-odbc-qa.md). QA-only, not a stable general Firebird connector, generic ODBC support or registry promotion.
- **Device telemetry:** [52030674285](https://github.com/f-slg/fhiretl/actions/runs/52030674285), exact b07a chain; 3 ordered synthetic decimal UTC readings, 1 Device + 1 DeviceMetric +3 Observation local reference checks, three local projections/replay, four refusals and parameter isolation. [Report](https://github.com/f-slg/fhiretl/blob/f9e33798b03b98832c0c6d211964846322b6a9b3/docs/device-telemetry-qa.md). Inspired by the HL7 Caliper accelerator, base R4 only; no actual wearable, clinical interpretation or Caliper/PoCD profile claim.
- **Bulk Data local handoff:** separate fhirstack [52030612780](https://github.com/f-slg/fhirstack/actions/runs/52030612780) QA on strict ETL1fc: three pre-staged files (324 bytes), 1 Location/2 Device, two SQLite projections with replay and malformed replacement preservation, 22 refusals. [Report](https://github.com/f-slg/fhirstack/blob/4acda703adadff8fef6534f274e8b2017617324e/benchmarks/BULK-PUBLIC-HEALTH-LOCAL-OBSERVED.md). Inert manifest URLs, no real kick-off/poll/download/authentication; not an exported fhiretl Bulk client, not Helios accelerator certification.
- **External surveillance reproduction protocol:** [52031947400](https://github.com/f-slg/fhirstack/actions/runs/52031947400) strict local ETL test of 8 fictional resources, 5 managed projections, replay and rollback, exact scope. [Independent protocol](https://github.com/f-slg/fhirstack/blob/676b9d970b3e81cd25ca57e9ac2e3a2acf2c3d3c/docs/EXTERNAL-SURVEILLANCE-REPRODUCTION.md). No live server, national profile, actual incidence or vaccination coverage. Ordinary prepared lane separate.

## Precision, identity, transaction and safety

- Local input identities are ordered **SHA-256 of source file bytes**, including compressed gzip bytes. Literal NDJSON object lines are checked against the known 143 R4 row-resource types; reject raw NUL, duplicate JSON keys, malformed/unknown/abstract and special payloads. Bundle, Binary and Parameters have distinct constraints, not invented row mappings.
- Typed scalar output; the evaluator may legitimately produce more than one row per resource. No invented resource deduplication, patient matching or incremental upsert. Managed SQLite full snapshots reconcile counts, schema, typed row multiset digest and source/view hashes; atomic transaction commits table plus checkpoint. Unmanaged tables are not overwritten. A different managed snapshot requires explicit replacement; failures roll back. Existing rows must not be modified by outside writers.
- Precision is explicit: cast high-range integers, fixed-point DECIMAL and dates to reviewed textual forms at source when exact lexical data matters. SQLite REAL is binary64, not exact decimal arithmetic. Mongo projections reject unsupported BSON types (including bare Double and Int64), nesting and unsupported wrapper shapes; a wrapper-shaped literal document may still be ambiguous, and canonical BSON type provenance is not guaranteed.
- Reviewed SELECT, caller-managed read-only role, stable ordering and consistent source snapshot are prerequisites. Use driver-specific bound parameters where tested; static ClickHouse query only. Preview limits cover **received** field/document/batch/total payload after driver fetch before retaining it, not driver prefetch/heap, full runtime memory or an end-to-end SLA. Dry-run may inspect metadata but does not submit a data query.
- Preview manifests are content/identity/projection hashes and provenance; replay is not a durable server cursor, proof of remote delivery or automatic patient de-duplication. Protect hashes as sensitive information.
- Destination experiments are separate. The transaction review has synthetic fixture fences and no general remote writes. The [disposable HAPI surveillance cohort](https://github.com/f-slg/fhiretl/actions/runs/51974335800) verified synthetic graph roundtrip and cohort counting; the [independent closed graph check](https://github.com/f-slg/fhircore/actions/runs/52003213281) resolved all eight references in an exact generated collection Bundle with zero errors and twelve warnings. This is not clinical or production certification. Do not treat the absence of a recorded dose as confirmed non-vaccination; a synthetic notification is not incidence or diagnosis.

Do not use real patient data, credentials or sources without authorization. Never commit PHI, secret material, real source extracts, SQLite databases or licensed terminology libraries. fhiretl does not download terminology packages or bundle licensed clinical terminology libraries. Use local exact official model files and appropriate licensed/authorized terminology under your organization's governance. Obtain independent profile, vocabulary, reference graph, privacy, security, deployment and operational acceptance testing before use in an institution. No generic production FHIR server/client authorization, regional profile or Ecuadorian legal compliance is asserted.

## Verification and release preparation

- [Stable dual-lane ETL preflight](https://github.com/f-slg/fhiretl/actions/runs/52005368896): exact ordinary 0.5.1 and 0.6.0 dependency lanes, actual two-Patient R4/R5 previews, version/model/SHA refusal and identical replay. Linux `R CMD check --as-cran --no-manual`: 0 errors, 0 warnings, 1 note (offline clock).
- [Final family coexistence](https://github.com/f-slg/fhirstack/actions/runs/52006110891) and [final five source freeze](https://github.com/f-slg/fhircore/actions/runs/52006642444): all exact stable source installs, explicit corrective version/API gate and R4/R5 synthetic smoke. No full platform/check matrix rerun in the freeze.
- [Observed diagnostic inventory](https://github.com/f-slg/fhircore/blob/qa/official-validator-r4-all-146/docs/OFFICIAL-VALIDATOR-R4-ALL-146.md): independent HL7 validator 7.0.11 offline, 146 exact HAPI union fixture types; 59 zero fatal/error, 87 with errors, warnings retained. This is a coverage/diagnostic experiment, not evidence that all types are conformant.

The proposed packages are frozen for review, not submitted or accepted. Formal CRAN submission, release tags, final incoming checks and trademark/name permission remain separate steps. Earlier test evidence applies to its exact commit and runtime only.

## Standards and license

[HL7 FHIR R4](https://hl7.org/fhir/R4/) · [FHIR releases](https://hl7.org/fhir/directory.html) · [SQL on FHIR](https://sql-on-fhir.org/) · [DBI](https://dbi.r-dbi.org/) · [HL7 FHIR licensing and trademarks](https://hl7.org/fhir/R4/license.html)

Project code: [MIT](LICENSE.md); upstream standards, drivers and terminology retain their own licenses and attribution. HL7® and FHIR® are registered trademarks of Health Level Seven International. Their use here identifies the technical specification, not organizational affiliation or endorsement; no trademark permission or naming approval is asserted.

Author: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522)
