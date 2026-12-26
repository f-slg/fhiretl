# Firebird official ODBC generic DBI feasibility (experimental prerelease)

Exact unchanged ETL runtime b07a3085ea22d09f749ba41f4b1524056eaba839; prior
fixture-only Jaybird verified independently e6887ae79cb0c61951d625c92d1a5e0979b8cea8,
run 52004716720. No changes to that special JDBC guard. DBI generic prepare-after-send
was refused under RJDBC; evaluate a separate maintained ODBC driver instead.

Firebird ODBC driver is IDPL per [official project](https://firebirdsql.org/en/odbc-driver/).
Stable 3.0.1 and prerelease 3.5.0-rc3 are separate; the latter [official release](https://github.com/FirebirdSQL/firebird-odbc-driver/releases/tag/v3.5.0-rc3)
published Dec. 26, 2026 includes recent fixes. The candidate uses only this exact
publisher prerelease verified by asset digest and library hash, client library copied
from previously pinned Firebird5.0.4 official image, R odbc1.7.2, exact latest
core af19/build5d9c/views8c5f chain. No production claim; no proprietary EULA or driver redistribution.

Synthetic disposable loopback server, fixed reader user granted SELECT only, driver
READONLY=Y, no external source. Test two reviewed prepared query shapes with
existing `dbi-bind`, explicit text casts, SQL NULL, signed BIGINT/decimal/date,
row/byte/identity refusal, denied write and cursor recovery, local strict-wire/view
and deterministic R4 replay. No arbitrary SQL authorization, no generic JDBC
support, no server transport, clinical conformance or registry promotion unless
actual tests pass. This branch contains QA scripts only, not package runtime changes.
