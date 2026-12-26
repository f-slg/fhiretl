# Firebird exact local fixture adapter: observed experimental evidence

**Status:** fixture-only experiment; **not a general Firebird connector or production-ready source**. Exact runtime candidate [e6887ae79cb0c61951d625c92d1a5e0979b8cea8](https://github.com/f-slg/fhiretl/commit/e6887ae79cb0c61951d625c92d1a5e0979b8cea8), fhiretl development version 0.2.0.9002, [PR #23](https://github.com/f-slg/fhiretl/pull/23). Dedicated [CI run 52004716720](https://github.com/f-slg/fhiretl/actions/runs/52004716720), job 160792892686, **success**. This document is written afterward on a separate docs-only branch; no runtime change, registry promotion or release.

## Exact tested environment

| Component | Pin |
|---|---|
| Firebird official image, Linux/amd64 | `firebirdsql/firebird@sha256:f3544a24d9dfec32ae58ad29445bf772c8bbc33a6583f62c444bd7bb4b5793cf` |
| Database metadata | Firebird 5.0, LI-V5.0.4.1812 |
| [Jaybird vendor release](https://github.com/FirebirdSQL/jaybird/releases/tag/v6.0.7) ZIP SHA-256 | `137cfb70e260ddde7d5b5459651897226a06d861e3256133834675798261a18b` |
| Extracted and actual loaded Jaybird 6.0.7 JAR SHA-256 | `c0186747e4d56c6083095b722a6da2ae513735c9e6f53c17e48a42f4c4a12158` |
| R bridge and JVM | DBI 1.4.0, RJDBC 0.2-10, rJava 1.0-18, Temurin 21.0.9+10-LTS |
| fhirviews strict candidate | `8c5f4805699398f66080965fe4de7cf87510d8de` |
| fhirbuild candidate | `5d9c4b6a7c03db4170782bd53c7e37a344498c77` |
| fhircore proposed candidate | `af19c2e66c9910ada47d05b273dc464cea5b518f` |

The [official vendor digest](https://github.com/FirebirdSQL/jaybird/releases/tag/v6.0.7) and downloaded bytes were verified against pinned hashes in CI; the runtime separately fingerprints the JAR actually supplying the connection class via its protection-domain code source, requiring a bounded regular local file. No JAR or server binary is shipped in the package. See [earlier feasibility probe](adr/0018-firebird-probe.md) for independent database/driver setup evidence. The official Firebird image project is [firebird-docker](https://github.com/FirebirdSQL/firebird-docker); [Jaybird 6 release notes](https://firebirdsql.org/docs/drivers/java/6.0.x/release_notes.html).

## Explicit contract and guards

`etl_stream_dbi(..., strategy = "firebird-rjdbc-local-fixture")` and `etl_preview_fhir(..., strategy = "firebird-rjdbc-local-fixture")` are the only experimental paths. Default DBI/generic JDBC support is not widened. The runtime requires:

- Explicit `FHIRETL_FIREBIRD_LOCAL_FIXTURE=1`, Linux, exact R JDBC bridge versions, exact JVM and metadata pins, caller-owned valid JDBCConnection, exact fixed local fixture address, designated synthetic reader identity and actual connection read-only flag. Runtime checks the loaded JAR's file-backed path and SHA rather than trusting driver claims or caller-provided unrelated files.
- Fixed local fixture URL (loopback host port 13050 and fixture.fdb), fixed SELECT below; no caller-controlled arbitrary SQL. One nonmissing scalar UTF-8 text parameter, at most 128 bytes; `max_rows <= 2`.
- Native prepared-at-send RJDBC `dbSendQuery(..., list = unname(params))`, bounded fetch with one-row overflow probe; exact character projection columns/order `id, big, weight, event_date, note` and stable schema. No implicit numeric coercion. SQL result cleared on exit.
- Dry-run does not submit the data query, but reads connection metadata to establish the fixture binding; plan is redacted, excluding URL, reader identity, raw parameter, and database path.
- FHIR preview requires both explicit exact fhirviews/fhirbuild SHA pins and handshake; preserves binding across plan, execution and replay, applies existing field/document/batch/total byte budgets, locally constructs bounded R4 graph and collection output. No FHIR server writes.

```sql
SELECT ID AS "id",CAST(BIG_VALUE AS VARCHAR(64)) AS "big",CAST(QTY AS VARCHAR(64)) AS "weight",CAST(EVENT_DATE AS VARCHAR(10)) AS "event_date",NOTE AS "note" FROM SYNTHETIC WHERE ID >= ? ORDER BY ID
```

**Security scope:** The CI disposable container has host port bound to 127.0.0.1, a dedicated fixture database and SELECT-only fixture user; cleanup removes the container and volume. This is not an OS-level no-egress proof, arbitrary SQL security parser, general production connection policy, or verification of caller privileges by metadata alone. An identically named loopback service is not inherently trusted; use only this authorized synthetic test context. Do not use this strategy against real data or a production tunnel. The JDBC flag and role denial are separate checks. No general snapshot/transaction consistency, timezone, INT128/DECFLOAT, concurrent ingestion, remote TLS, larger rows, Windows/macOS, cancellation or throughput claims.

## Observed dedicated tests

The [exact synthetic SQL fixture](https://github.com/f-slg/fhiretl/blob/e6887ae79cb0c61951d625c92d1a5e0979b8cea8/tests/integration/firebird-fixture.sql) produced two rows and two one-row batches. Actual source character values matched exactly: signed BIGINT `9007199254740993` and `9223372036854775807`; fixed DECIMAL(22,2) `72.00` and `9007199254740993.01`; DATE `2026-01-02` and `2026-01-03`; SQL NULL first note and synthetic text second. Constructed two R4 Observation resources, exact lexical representation in wire, strict resource parsing, local view IDs and final status; two-row replay with different batch size reported identical reconciliation. This is explicitly synthetic, not healthcare measurements or clinical validity.

Eight explicit refusals, all observed PASS: row overflow (source), field byte budget (budget), altered query (source), nontext parameter (source), hard fixture row cap (source), missing exact engine pins (preview), generic default JDBC without callback side effects (source), read-only flag false (source). Then direct INSERT denied, injection-shaped scalar parameter yielded zero rows, exact positive preview recovered with two resources. Separate guard test file: four expectations PASS, 0 failures/warnings/skips (unrelated SQLite connection refusal, unsupported generic JDBC strategy, normal SQLite dry-run and null binding). Evidence logs include `FIREBIRD_ADAPTER_POSITIVE`, eight `FIREBIRD_ADAPTER_REFUSAL` and `FIREBIRD_ADAPTER_PASS`. No package-wide R CMD check claim from this dedicated job.

Registry remains **planned** for Firebird in this tested runtime; no claim of general verified DBI preview, no main merge, no CRAN submission. Next steps require separate authorization and scoped tests rather than broadening this fixture guard.
