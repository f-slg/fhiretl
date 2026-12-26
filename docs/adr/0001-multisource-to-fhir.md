# ADR 0001 — Portable multi-source data ingestion and FHIR delivery

**Status:** proposed architecture and incremental acceptance gates. This branch
includes an experimental bounded DBI SELECT adapter and synthetic SQLite tests;
it does not yet implement production connectors, incremental replication, or
writes to FHIR servers. No interoperability claim is made until driver-specific
integration tests pass.

## Decision

Keep the pipeline orchestration in fhiretl; view evaluation and FHIR client
protocol operations stay in [fhirviews](https://github.com/f-slg/fhirviews);
mapping/constructing FHIR resources will delegate to
[fhirbuild](https://github.com/f-slg/fhirbuild). No copied FHIRPath engine,
parallel FHIR type constructors, or package dependency cycle.

```mermaid
flowchart LR
  SQL["DBI: relational sources"] --> S["Bounded read + source lineage"]
  DOC["MongoDB/document sources"] --> S
  FHIR["FHIR REST/Bulk sources"] --> S
  S --> A["Immutable batches / checkpoint log"]
  A --> B["fhirbuild: explicit typed map + resource graph"]
  B --> V["Validation + planned delivery manifest"]
  V --> C["fhirviews: capability-aware FHIR client"]
  C --> T["FHIR server"]
  C --> R["Receipts / uncertain-result reconciliation"]
  R --> A
  V --> Q["Redacted rejection journal"]
  A --> O["SQL on FHIR / local analytic destinations"]
```

Separate **source adapters**, **mapping contracts**, **destination adapters**,
and **execution journal**. Each adapter declares capabilities and supported
driver versions; a generic DBI interface is not an assurance that every driver
preserves types, streams, or has equivalent transaction semantics.
Dependencies are optional where possible and credentials belong to the
caller's approved secrets facilities, never package configuration or logs.

## Connector matrix

The stacked experimental feature branch exercises synthetic SQLite and isolated PostgreSQL 16.8, and adds dedicated DuckDB and MariaDB 11.4.5 checks (see branch CI logs for outcomes). Only the particular checked configurations and capabilities may be claimed. MySQL, Oracle, SQL Server and MongoDB remain unverified; MariaDB test results do not imply MySQL equivalence. The offline preview explicitly accepts R4/4.0.1 only; other versions fail before reads.

| Source | Proposed R driver / protocol | Critical contract to verify |
|---|---|---|
| SQLite | RSQLite | Bounded dbFetch, binding, integer/REAL/TEXT, no implicit numeric precision claims. |
| DuckDB | duckdb + DBI | DECIMAL and HUGEINT round trip; explicit string casts when needed; cursor memory and streaming semantics. |
| PostgreSQL | RPostgres + DBI | BIGINT as integer64 or text; NUMERIC decimal as text for exactness; distinguish timestamp without timezone from timestamptz; bound parameters; repeatable snapshot and lexicographic seek. |
| Oracle | odbc + Oracle ODBC driver, alternatively ROracle | NUMBER(p,s) and 38-digit integer precision as explicit text; DATE time component, TIMESTAMP WITH TIME ZONE vs LOCAL TIME ZONE and session normalization; Oracle-style binds, row ordering and read consistency; licensed/authorized client and infrastructure. |
| SQL Server | odbc + Microsoft ODBC driver | BIGINT, DECIMAL(p,s), DATETIME2 vs DATETIMEOFFSET; driver/session settings, bound placeholders, ordered seek and snapshot isolation if enabled; explicit TLS. |
| MySQL / MariaDB | RMariaDB + DBI | signed/unsigned BIGINT, exact DECIMAL, DATETIME local semantics vs TIMESTAMP session timezone conversion; UTF-8, SQL mode, collation and repeatable read. Test each server family separately. |
| MongoDB | mongolite, separate document adapter | Stable BSON ObjectId, Decimal128 and Int64; missing vs null, arrays, BSON dates vs local timestamps; canonical Extended JSON, filter stages via structured parameters, resume token or stable ordered key where supported. Never flatten arbitrary nested documents implicitly into R doubles. |
| FHIR R4 | fhirviews REST and Bulk Data | CapabilityStatement, paging, authorization scopes, _lastUpdated overlap, tombstones/version history and bulk manifests. |
| CSV / NDJSON / Parquet | local adapters; arrow optional for Parquet | Explicit schema, exact-value text, encoding, source content identity and partition boundaries. No automatic locale/date interpretation. |

For all relational drivers, fetch with DBI dbSendQuery, dbBind and dbFetch
rather than concatenating untrusted SQL or using OFFSET as a durable
cursor. The existing etl_stream_dbi prototype accepts only a reviewed SELECT
without semicolons, streams driver-returned data.frame columns without coercion,
provides dry-run by default and enforces a row bound on execution. A SELECT
can invoke routines; source account permissions must be read-only. The
prototype is not yet checkpointed and cannot guarantee that a given driver
does not buffer the complete result.

### Required precision policy

- BIGINT above 2^53 may not survive conversion through an R double.
  Require tested integer64 or typed character projection from the database
  and preserve the original lexical value through mapping.
- Source NUMERIC/DECIMAL must retain scale and exactness when semantics require
  it; request a dialect-specific character representation where the driver
  otherwise yields double. No round-trip precision claim for SQLite REAL.
  fhirbuild must reject unsupported or lossy conversions rather than silently
  rounding, and FHIR JSON serialization must be tested end-to-end.
- Timestamps need an explicit zone/offset policy and separate original
  representation. Do not infer a timezone for local DATE/DATETIME values.
  Test daylight-saving boundaries and offset-preserving expectations.
- Distinguish SQL NULL, missing Mongo field, explicit BSON null, valid empty
  string and absent FHIR element. Define how each mapping handles them.
- Version the source projection/type contract independently of the mapping
  and capture driver/server versions and locale/timezone configuration.

## Durable extraction

Declare a source identity, source query/projection digest, protected parameter
identity, mapping version, destination identity, cursor columns, order and
snapshot/watermark. Use a stable unique ordered key (or tuple) and keyset
pagination. For mutable sources use a consistent snapshot where supported, or
a documented high-water plus overlap/reconciliation strategy; tie-break
timestamps with stable identifiers. Refuse checkpoints without a proven
ordering contract. Do not infer deletion from missing overlap rows: require
historical event/tombstone evidence or a confirmed full snapshot.

DBI cursor tokens are not portable across connections. Persist progress only
after durable storage of a batch with its validated source cursor, not merely
after dbFetch returns. Each retry reconstructs from an immutable batch or
a defined resumable boundary. Protect checkpoint and rejection metadata, apply
retention rules, and do not log source keys, credentials, clinical payloads,
query parameters or raw SQL by default.

## FHIR outbound contract (planned; default is no writes)

An explicit destination plan identifies server base, FHIR version, profile,
target resources, operation modes, maximum transaction entries and bytes,
mapping version, stable identities and required capabilities. Dry-run evaluates
synthetic payload structure and produces a redacted plan; it does not submit
requests, disclose payloads or obtain credentials.

Before an authorized delivery, use fhirviews for CapabilityStatement checks:
require compatible R4 version, relevant resource interactions, search
parameters and transaction/conditional operation support. Unsupported
capabilities or unknown validation semantics stop execution. Validate profile
and references locally with synthetic fixtures; use authorized server
validation when required. FHIR client, authentication and wire encoding remain
fhirviews responsibilities.

Resource identities must be stable and scoped to the declared source/tenant
and resource type. Use an agreed system and stable source key or deterministic
namespace-derived identifier, with collision tests; never generate different
IDs on retry or infer identity from patient names. Treat stable ID hashes as
potentially identifying information.

Build bounded FHIR transaction Bundles only when advertised and explicitly
enabled by the operator. Distinguish create-only conditional POST using
ifNoneExist, deliberate conditional update or PUT Type/id and version-aware
If-Match when permitted. Verify authoritative OperationOutcome and per-entry
statuses/references. Do not assume server atomicity for batch requests or
continue if a conditional match returns more than one resource.

After timeout or lost response the commit state is **uncertain**, not failed:
persist the attempt and reconcile via a confirmed id/version/business-key
lookup before retry. Retry only safe/idempotent operations, honor throttling
and Retry-After, bound retry and exponential backoff, avoid retrying profile
and authorization errors. Update checkpoints only after a reconciled durable
receipt. Record accepted, explicitly rejected, unknown and intentionally
skipped counts; totals must reconcile. Quarantine record evidence privately
and use short redacted reason codes, no plaintext PHI in dead-letter logs.

## Acceptance gates

1. SQLite: synthetic typed query, scalar binds, dry-run, row bound, result
   cleanup and explicit callback failure. Prove exact resource outputs in the
   separate local FHIR-to-SQLite path.
2. PostgreSQL/SQL Server/MySQL/MariaDB: isolated containers with pinned images,
   generated fixtures including exact decimals, 64-bit identifiers beyond
   2^53, timestamp offset/zone, NULL, UTF-8 and repeated keys. Use bound
   parameters and driver-specific read-only credentials. Compare count,
   sanitized schemas and exact lexical values before and after mapping.
3. Oracle: license-aware authorized test infrastructure and pinned driver;
   run same contract and timezone cases. Never claim support from a successful
   connection alone.
4. MongoDB: isolated pinned Mongo container with synthetic BSON Int64,
   Decimal128, ObjectId, nested arrays, missing/null and dates; test typed
   document adapter, ordering/resume and provenance before publication.
5. Isolated HAPI FHIR R4: pinned test instance and synthetic profiles/resources,
   exact request contracts; transaction success/atomic failure, unsupported
   capabilities, conditional create/update duplicated retries, ambiguous key,
   optimistic concurrency, simulated lost response, recovery and read-back.
   Reconcile source receipts, destination versions, references and counts.
6. Independent review plus reproducible load/throughput/memory/restart
   benchmarks on equal workloads and pinned versions. No PHI in CI artifacts.

## International comparison

[Helios Integration Engine](https://github.com/HeliosSoftware/hie) documents a
Rust integration service with Python transformations, folders/S3/HL7 v2/SQL/
FHIR sources, idempotent record deliveries toward HFS, receipts, operating
metrics and alert rules. It is a substantive comparator, not equivalent to
this development R package. fhiretl's proposed differentiators are R-native
clinical analytics workflows, SQL on FHIR ViewDefinitions, the reusable
fhirviews/fhirbuild ecosystem, and explicit cross-driver precision and
snapshot contracts. These are design intentions and evaluation criteria;
there is no demonstrated superiority or compatibility parity with HIE.
