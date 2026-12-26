# H2 / RJDBC source characterization (experimental)

This branch is separate from fhiretl PR7 and other engine work. It tests
**embedded in-memory H2 2.5.252** (official Maven coordinate
`com.h2database:h2:2.5.252`, dual MPL 2.0 / EPL 1.0), **RJDBC 0.2-10** (MIT),
**rJava 1.0-18** (LGPL-2.1), DBI 1.4.0 and open Temurin JDK 21.0.9+10.
Sources: [H2 license](https://www.h2database.com/html/license.html),
[official Maven artifact](https://central.sonatype.com/artifact/com.h2database/h2/2.5.252),
[RJDBC CRAN](https://cran.r-project.org/package=RJDBC),
[rJava CRAN](https://cran.r-project.org/package=rJava),
[DBI CRAN](https://cran.r-project.org/package=DBI).

The exact-version jar is downloaded from official Maven Central, or the
matching official H2 vendor release asset if Maven is unavailable. Before
loading, its SHA-256 must equal the observed [H2 release asset digest](https://github.com/h2database/h2database/releases/tag/version-2.5.252):
`90b11dc413da82070ef15fc943282c1408e6ffd34fa68998335fea8603b5ff20`.
This is a vendor-release metadata digest, not a separate signing attestation;
no jar is committed or uploaded. The Maven checksum sidecar was unavailable in the initial run. No H2 server, proprietary driver, external
database, actual credentials or real data.

The test distinguishes three outcomes:

1. **Native RJDBC prepared cursor**: real SQL with placeholders and literal
   isolation, exact DECIMAL(30,10) and BIGINT text via explicit SQL VARCHAR
   projections, one-row chunks, rejecting rows/field bytes/total bytes at
   configured limits. These limits apply after driver fetch and before
   accumulating rows, not JDBC heap/transport enforcement.
2. **Modern DBI path**: actual dbIsValid, send-query-before-bind, dbBind,
   dbFetch and completion method probes, plus fhiretl stream/preview.
   A driver-specific success is not a claim of generic DBI compatibility;
   unsupported calls are recorded as such without silently replacing the
   driver's API. If direct path passes, verify source/preview counts and
   native fhiretl row and field-byte bounds.
3. **Test-only broker**: bounded native cursor result fed to exact fhirbuild
   candidate to construct two local R4 Patient resources, collection only
   and no server writes. This is not an exported fhiretl H2 adapter.

Potential future adapter: separately reviewed RJDBC backend implementation
with explicit connection validity check using JDBC connection state,
prepare-and-bind at query submission (never SQL interpolation), bounded
native fetch and cursor cleanup, schema/decimal/BIGINT type contract,
explicit server-side projection/bounds and read-only permissions. Gate it
on an actual driver test rather than bypassing generic DBI checks.
No support/routing claim until a dedicated adapter passes reusable API tests.

CI runs on one standard public Ubuntu VM with 15-minute timeout and no
artifact/cache upload. No main or existing branch edits, releases, or
automatic use of H2 for production.


## Optional exact H2 strategy gate

The candidate adds an explicit experimental `strategy = "h2-rjdbc"` to `etl_stream_dbi` and `etl_preview_fhir`. Default `dbi-bind` remains unchanged. The strategy accepts only a verified RJDBC connection for embedded H2 2.5.252 memory URL and the exact tested JDBC/rJava/DBI/JVM versions, requires bound non-missing scalar text parameters and explicit character SQL projections (raw numeric values are rejected to prevent silent R precision loss), and passes `list=` to RJDBC's documented prepared-query submission; no SQL interpolation. The same row-fetch, schema, cursor-release and preview byte-budget logic is reused. The redacted plan and preview manifest carry source-binding metadata; a differing prior binding contract fails closed. No generic JDBC engine or non-memory H2 mode is claimed. This is local synthetic preview-only. The exact optional strategy is verified by the local synthetic gate below; it remains experimental and is not a general H2 or JDBC compatibility claim.


## Verified CI evidence

- Initial native driver characterization: [run 51979315804](https://github.com/f-slg/fhiretl/actions/runs/51979315804), exact commit `70eb565942116941931ee0135fdd9dffce016116`. Official Maven Central delivered the exact H2 jar whose SHA-256 matched vendor release metadata, verified Java/RJDBC/rJava/DBI versions, real prepared filter, DECIMAL/BIGINT text, parameter literal isolation and row/field/total byte tests. Generic modern DBI path failed at unbound `dbSendQuery` with JDBC.result.error before bind, zero callbacks; native broker produced an offline two-patient collection. That negative result is preserved.
- Optional adapter: [run 51980553306 — SUCCESS](https://github.com/f-slg/fhiretl/actions/runs/51980553306), exact commit `1c8e0ac1534df4ff99a63b767c9255f65b951afb`, job 160715778462, December 26 2026. Two prepared rows, 125 measured source payload bytes, exact explicit DECIMAL/BIGINT text, literal parameter matched zero rows, row and byte limits, callback/cursor recovery, redacted metadata and binding mismatch, exact two-R4-Patient offline collection and identical reconciliation. Numeric DOUBLE projection rejected; raw DECIMAL storage was character but the lexical-fidelity assertion used explicit casts only.
- Default SQLite preview still succeeds and rejects the explicit H2 strategy on an unrelated DBI connection. Existing default DBI/preview/budget tests passed 23+18+13 = 54 assertions, no failures, warnings or skips. Full platform R-CMD-check for this branch was not performed.
- No remote database, external FHIR endpoint, file-mode or network-mode H2, proprietary JDBC engine, patient data, deployment or clinical certification. Exact Java and driver version restriction prevents implied Oracle/SQL Server/JDBC coverage. The source query/parameters and JDBC URL are not exposed in the binding metadata. Read-only database permissions and reviewed SQL remain the caller's responsibility; budgets do not bound transport/driver-internal allocation.

The initial workflow Java resolver and Maven checksum-sidecar failures were corrected with verified runtime build and pinned vendor release digest, respectively. No checksum weakening or fallback to an unverified source occurred.
