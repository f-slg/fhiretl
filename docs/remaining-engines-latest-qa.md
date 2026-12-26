# Remaining existing database configurations: latest candidate QA

Runtime exact b07a3085ea22d09f749ba41f4b1524056eaba839 unchanged. Exact full
chain fhircore af19c2e66c9910ada47d05b273dc464cea5b518f, fhirbuild 5d9c4b6a7c03db4170782bd53c7e37a344498c77, fhirviews 8c5f4805699398f66080965fe4de7cf87510d8de.
Previously verified configurations only: MariaDB11.4.5 (prior image digest
49117dcc565cf51aa57ac5fca59ab31213402ff0eae6ffc13c46a37b938f7e4b;
RMariaDB1.4.0); ClickHouse26.8.76.5 official
29a2d71d76dd570e9639b29ff2bbc7320525a526147d7d256bc9d4436306d0fe
official Unicode ODBC1.7.0 archive SHA-256
7cbabbb06e8956d7de4223074d7ba7d84731383192a3507ea76db259df5fea82,
R odbc1.7.2; H2 embedded memory 2.5.252 exact JAR SHA-256
90b11dc413da82070ef15fc943282c1408e6ffd34fa68998335fea8603b5ff20,
DBI1.4.0, RJDBC0.2-10, rJava1.0-18, Temurin21.0.9+10. All previously
recorded synthetic local fixture routes with exact same driver/configuration.

MariaDB bound SQL, explicit read-only transaction and lexical integer/decimal,
UTC/null and bounded R4 preview; ClickHouse only static reviewed SELECT with
fixture read-only role, no prepared/generic ODBC claim; H2 only explicit
`h2-rjdbc` embedded-memory strategy, generic DBI/JDBC intentionally refused.
Strict literal FHIR JSON resource shape and local typed identity views added
to previous graphs; these are not clinical/profile/terminology checks. Local
synthetic services only, no real data, no proprietary EULA, no new engine
count, no runtime or main/release change, no artifact upload.

## Observed exact results

[Run 52003372264](https://github.com/f-slg/fhiretl/actions/runs/52003372264), exact QA-only source `2611e42b4ed5b106680b082df404d0d2d18621e9`: all three independent jobs passed on first attempt. Runtime b07a3085 unchanged, exact full core/build/views chain as above.

| Engine | Verified output | Negative/boundary evidence |
|---|---|---|
| MariaDB 11.4.5-MariaDB-ubu2404 / RMariaDB1.4.0 | 2/3 bound source rows, signed BIGINT exact DECIMAL text, UTC milliseconds, unprojected NULL read, 2 Observation strict wire/input and typed local view, identical replay. | Source row cap and required null identity refusal, no fixture mutation during read-only transaction. |
| ClickHouse 26.8.76.5 / official ODBC1.7.0 / R odbc1.7.2 | Image digest and official driver archive checks verified; static SELECT 2/3 fixture rows, exact UInt64 and Decimal128 source text, date, 2 Observation strict wire/local typed view and deterministic replay. | Row cap and field-byte cap, actual fixture role INSERT denied, three fixture rows unchanged and cursor recovery; no prepared-binding or generic ODBC claim. |
| Embedded H2 2.5.252 / RJDBC0.2-10 / DBI1.4.0 / rJava1.0-18 / Java21.0.9+10-LTS | Exact jar hash verified, prepared native and explicit h2-rjdbc path 2 rows and 125 payload bytes; exact signed BIGINT/DECIMAL text, 2 Patient strict wire/local typed identity view, deterministic replay. | Literal SQL-like bound parameter matched zero rows; row/field/total bounds, callback and cleanup recovery, non-text params and projection refused, changed strategy rejected. Generic DBI sequence refused with zero callbacks, unrelated SQLite class rejected, default SQLite regression passed. No generic JDBC support. |

These outcomes reconfirm existing three configurations on the latest exact integrated chain. Together with prior latest heterogeneous [run 52002562398](https://github.com/f-slg/fhiretl/actions/runs/52002562398) (Postgres/MySQL/Mongo) and independent SQLite/DuckDB stack tests, all eight previously evidenced database configurations have latest-chain evidence in their explicitly bounded scopes. No new database route promotion. No clinical/semantic/profile validation or production readiness claim. No data beyond synthetic fixtures, no FHIR destination writes, no artifact uploads or runtime main/release changes.
