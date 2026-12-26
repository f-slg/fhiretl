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

## Observed exact result

[Run 52026639177](https://github.com/f-slg/fhiretl/actions/runs/52026639177) first attempt PASS, exact QA source `e3ffa6041c2aa3c41955629fc6d3def572543d3b`, unchanged ETL b07a3085ea22d09f749ba41f4b1524056eaba839. Server actual 5.0.4 FIXTURE_READER, R odbc 1.7.2. Server image digest `f3544a24d9dfec32ae58ad29445bf772c8bbc33a6583f62c444bd7bb4b5793cf`. Publisher v3.5.0-rc3 Linux archive SHA-256 `4a47168f15d7bb16a887d4db68a937b11367f0d370c351dce404e1252aa39ba6`, extracted ODBC library SHA-256 `01759f4321c11de7cb6ec7ce840ccb4c373dfa6cce639279ccd7200cb13f4188`, exact client copied from pinned server image SHA-256 `19f820868a7524faafc7e334c745a86edabe48f18a35e77b27667778c65b504c`. Package source pin verification passed before runtime. Retain these artifact digests in any later repeat; do not use a moving driver tag.

- Existing `etl_stream_dbi` default dbi-bind prepared two distinct reviewed query shapes with scalar bound parameters. Exact BIGINT 9223372036854775807 and DECIMAL 9007199254740993.01 plus 72.00, date, SQL NULL, literal SQL-like bound input matched zero rows.
- Existing `etl_preview_fhir` yielded two synthetic Observation R4 resources, exact wire and strict resource input shape, typed local ID/status view and identical replay. No generic JDBC strategy or new runtime adapter.
- Refusals observed: source row cap (phase source), field byte cap (phase budget), null required identity (phase preview); attempted write denied under reader/READONLY configuration and source count unchanged, cursor recovery and new successful preview.

This confirms a maintained but **prerelease** official native ODBC route in a specific local synthetic configuration, not stable Firebird ODBC release verification, arbitrary SQL security, generic remote Firebird/ODBC certification or production readiness. Fixture-only Jaybird route independently remains narrower. Registry runtime was not modified. No external DB, credentials, PHI, generated artifact upload, main merge or publication.
