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

The exact-version jar is downloaded only from the official Maven Central
HTTPS endpoint, checksummed against its published SHA-256 sidecar before
loading, and its observed SHA-256 printed. This verifies correspondence
to the registry bytes, not independent publisher attestation; no jar is
committed or uploaded. No H2 server, proprietary driver, external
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
