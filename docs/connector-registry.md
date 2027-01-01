# Source connector roadmap and evidence matrix

The registry adds **planning, not new source execution**. Evidence comes from exact successful synthetic tests on linked commits/configurations, not all versions of each engine or the entire current dependency stack. 28 database engine routes and four file-source types; eight engines have synthetic DB-preview evidence, one file route has local FHIR analytics evidence, two file routes (CSV and Parquet) have preview evidence, 21 routes remain planned.

## Evidence by route

| Source | Category / interface | Proposed/tested R route | Status / evidence | Scope or next integration gate |
|---|---|---|---|---|
| SQLite | relational / dbi | [RSQLite](https://CRAN.R-project.org/package=RSQLite) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51968403633) | Synthetic SQLite source preview; SQLite local analytics sink separately tested. |
| PostgreSQL | relational / dbi | [RPostgres](https://CRAN.R-project.org/package=RPostgres) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51968403633) | PostgreSQL 16.8; bound parameters, typed casts, 1k/10k, replay and failure recovery. |
| MariaDB | relational / dbi | [RMariaDB](https://CRAN.R-project.org/package=RMariaDB) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51968403633) | MariaDB 11.4.5; prepared filter, explicit precision casts and replay. |
| MySQL Community | relational / dbi | [RMariaDB](https://CRAN.R-project.org/package=RMariaDB) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51975411873) | MySQL 8.4.5; two of three synthetic rows, exact unsigned BIGINT/DECIMAL and UTC TIMESTAMP with explicit casts. |
| Oracle Database | relational / dbi_odbc | [odbc; Oracle Instant Client + ODBC driver](https://www.oracle.com/database/technologies/faq-instant-client.html) | Planned | Test approved local instance/driver; NUMBER scale, TIMESTAMP WITH TIME ZONE, CLOB bounds and read-only transaction. |
| Microsoft SQL Server | relational / dbi_odbc | [odbc; Microsoft ODBC Driver](https://learn.microsoft.com/sql/connect/odbc/download-odbc-driver-for-sql-server) | Planned | Test approved instance, DECIMAL and BIGINT text, DATETIMEOFFSET, Unicode, parameter markers and TLS. |
| IBM Db2 | relational / dbi_odbc | [odbc; IBM Data Server ODBC/CLI](https://www.ibm.com/docs/en/db2/11.5.x?topic=drivers-data-server-driver-odbc-cli) | Planned | Test selected LUW edition, DECFLOAT, DECIMAL, timestamp, result cleanup and read-only isolation; other editions separate. |
| SAP HANA | relational / dbi_odbc | [odbc; SAP HANA HDBODBC client](https://help.sap.com/docs/hana-cloud/sap-hana-cloud-getting-started-guide/connect-to-sap-hana-database-in-sap-hana-cloud-via-odbc) | Planned | Test authenticated TLS, DECIMAL, NVARCHAR, DATE/TIMESTAMP, prepared query and consistent snapshot. |
| Firebird | relational / dbi_jdbc | [RJDBC; Jaybird JDBC](https://firebirdsql.org/en/jdbc-driver/) | Planned | Test local Community server; INT128, DECFLOAT, time zones and bounded fetch/cancellation. |
| DuckDB | embedded_analytics / dbi | [duckdb](https://CRAN.R-project.org/package=duckdb) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51968403633) | DuckDB 2.0.1; synthetic local query and exact explicit casts. |
| Snowflake | cloud_warehouse / dbi_odbc | [odbc; Snowflake ODBC](https://docs.snowflake.com/en/developer-guide/odbc/odbc-download) | Planned | Authorized sandbox only; NUMBER, TIMESTAMP_TZ, VARIANT reject-or-project, budget/query timeout and result paging. |
| Google BigQuery | cloud_warehouse / dbi_api | [bigrquery](https://CRAN.R-project.org/package=bigrquery) | Planned | Authorized project only; maximum bytes billed, job cancellation, exact NUMERIC/BIGNUMERIC, nested/repeated projection and API paging. |
| Amazon Redshift | cloud_warehouse / dbi_odbc | [odbc; Amazon Redshift ODBC](https://docs.aws.amazon.com/redshift/latest/mgmt/configuring-connections.html) | Planned | Authorized sandbox; DECIMAL scale, SUPER projection, query limits and streaming/fetch memory. |
| Databricks SQL | cloud_warehouse / dbi_odbc | [odbc; Databricks ODBC](https://docs.databricks.com/aws/en/integrations/odbc/) | Planned | Authorized warehouse; catalog/schema, DECIMAL, nested types, typed parameters, result limits and query cancellation. |
| Apache Spark | distributed_sql / dbi_spark | [sparklyr](https://CRAN.R-project.org/package=sparklyr) | Planned | Local isolated cluster; DBI bind/fetch contract, DECIMAL, nested arrays/structs, explicit selection and no unbounded collect. |
| Trino | distributed_sql / dbi_jdbc | [RJDBC; Trino JDBC](https://trino.io/docs/current/client/jdbc.html) | Planned | Isolated open test engine; prepared statements, DECIMAL, catalog/schema, pagination and cancellation. |
| PrestoDB | distributed_sql / dbi_jdbc | [RJDBC; PrestoDB JDBC](https://prestodb.io/getting-started/) | Planned | Separate connector from Trino; prepared query/fetch/cancellation, DECIMAL and catalog boundaries. |
| ClickHouse | columnar_analytics / dbi_odbc | [odbc 1.7.2; official ClickHouse ODBC 1.7.0](https://github.com/ClickHouse/clickhouse-odbc) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51978418791) | ClickHouse 26.8.76.5; static trusted SELECT, read-only fixture role, UInt64/Decimal128 text, bounds/replay. Prepared binding, timezone and production streaming unverified. |
| MongoDB | document / document_bson | [mongolite](https://CRAN.R-project.org/package=mongolite) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51969229377) | MongoDB 7.0.16; strict top-level BSON text/ObjectId/Decimal128 fixed lexical scale/ISO UTC dates only; no nested/Int64/bare Double. |
| Apache CouchDB | document / document_http | [httr2 (candidate HTTP adapter)](https://docs.couchdb.org/en/stable/api/database/find.html) | Planned | Reviewed Mango find, explicit projected fields, bounded bookmarks, revisions/conflicts and repeatability on immutable fixture. |
| Apache Cassandra | wide_column / cql_client | [approved CQL client; R adapter research](https://cassandra.apache.org/doc/latest/cassandra/developing/cql/dml.html) | Planned | Partition-key limits, paging state, explicit consistency level, TTL/tombstones and exact decimal types. |
| Google Bigtable | wide_column / bigtable_api | [authorized Bigtable client; R adapter research](https://docs.cloud.google.com/bigtable/docs/reference/libraries) | Planned | Authorized emulator/sandbox; bounded row-key range, cell families/version timestamps and interruption recovery. |
| Neo4j | graph / graph_http | [httr2 (candidate Query API adapter)](https://neo4j.com/docs/query-api/current/query/) | Planned | Parameterized Cypher, bounded paths/cardinality, stable scoped IDs, typed results and response errors independent of HTTP status. |
| Redis | key_value / redis_protocol | [redux](https://redis.io/docs/latest/commands/scan/) | Planned | Bounded cursor scans, duplicate/empty pages, expiry changes, typed serialization and snapshot caveat. |
| Amazon DynamoDB | key_value / aws_api | [paws.database](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Query.Pagination.html) | Planned | Authorized emulator/sandbox; key-scoped Query, empty pages with continuation token, N string precision, consistency and read capacity budget. |
| Elasticsearch | search / search_http | [httr2 (candidate search API adapter)](https://www.elastic.co/guide/en/elasticsearch/reference/8.19/paginate-search-results.html) | Planned | Point-in-time plus stable search_after, bounds, typed values, missing/null and PIT closure. |
| OpenSearch | search / search_http | [httr2 (candidate search API adapter)](https://docs.opensearch.org/latest/search-plugins/searching-data/point-in-time/) | Planned | Separate engine; PIT lifecycle, stable tie-break, consistent pagination and retry/expiry tests. |
| Arrow IPC / Feather | file / file_arrow | [arrow](https://arrow.apache.org/docs/r/) | Planned | File source, not database. Validate schema, bounded record batches, integer/decimal precision and immutable content fingerprint. |
| Parquet | file / local_file_duckdb | [DuckDB 2.0.1](https://r.duckdb.org/reference/duckdb.html) | [verified_file_preview](https://github.com/f-slg/fhiretl/actions/runs/53169804460) | `etl_preview_file()`: one local flat file, exact BIGINT/DECIMAL text, UTC timestamps, size/row/byte bounds and replay. |
| CSV | file / local_file_duckdb | [DuckDB 2.0.1](https://r.duckdb.org/reference/duckdb.html) | [verified_file_preview](https://github.com/f-slg/fhiretl/actions/runs/53169804460) | `etl_preview_file()`: one local UTF-8 file, strict header, exact text, explicit UTC, size/row/byte bounds and replay. |
| FHIR R4 NDJSON / gzip | file / file_ndjson | [base R; jsonlite](https://hl7.org/fhir/R4/nd-json.html) | [verified_file_analytics](https://github.com/f-slg/fhiretl/actions/runs/51964897270) | Local FHIR R4 analytics to SQLite; not tabular-to-FHIR or database-source preview. |
| H2 | embedded_analytics / dbi_jdbc | [RJDBC 0.2-10; H2 2.5.252](https://www.h2database.com/html/main.html) | [verified_db_preview](https://github.com/f-slg/fhiretl/actions/runs/51980553306) | Only explicit strategy=h2-rjdbc for embedded H2 memory; exact DBI/rJava/Java versions, text binds/projections, bounds and replay. Generic DBI bind path and other JDBC engines not verified. |

## Connection and trust boundaries

```r
library(fhiretl)
etl_source_registry()
etl_source_plan("oracle")          # static planned route, NOT supported execution
etl_source_plan("sqlite", require_verified = TRUE)
# Optional: explicitly supply a caller-owned local test connection:
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
plan <- etl_source_plan("sqlite", connection = con, require_verified = TRUE)
DBI::dbDisconnect(con)
```

No function in this registry acquires, stores, prints, installs, or tests
credentials, drivers, DSNs, connection strings or endpoints. The optional
connection argument is inspected for *class only*, is never returned and is not
used for network activity. MySQL and MariaDB share a class: engine identity must
be independently verified in an authorized isolated test. This planning helper
is not a security boundary or an authorization token.

The existing DBI adapter is a generic bounded SELECT stream, not a universal
database driver. Use only externally supplied, authorized, least-privilege
read-only connections and reviewed parameterized queries. A SELECT can still
invoke server-side functions with side effects. Placeholder syntax, server
identity, typed conversions, operation bounds and read-only permissions must
be verified per driver. Avoid credentials in scripts and repository settings;
use institution-managed authentication outside fhiretl.

For vendor ODBC use the [odbc DBI backend](https://odbc.r-dbi.org/) and approved
vendor driver/manager; for JDBC use [RJDBC](https://CRAN.R-project.org/package=RJDBC)
and externally provisioned matching JVM/JAR. For Oracle an additional
[ROracle OCI route](https://CRAN.R-project.org/package=ROracle) may be evaluated
separately. Do not infer that either route supports the existing binding and
streaming API merely from DBI compatibility. Presto and Trino are separate
backends; the older RPresto package is listed as archived in the
[CRAN database task view](https://cran.r-project.org/web/views/Databases.html).
Sparklyr and BigQuery API require their own driver-specific gates. ClickHouse has a narrow static ODBC SELECT evidence gate, not verified prepared binding or other ClickHouse drivers.
A vendor's current package may require newer R than fhiretl; optional drivers
are not declared mandatory package dependencies. Review vendor licensing/EULA,
platform compatibility, data residency and billing before any installation or
connection. No proprietary EULA was accepted to prepare this registry.

Document, wide-column, graph, key-value and search engines are distinct
adapter contracts; do not route them through DBI as if they were row-oriented
SQL sources. Arrow/Parquet/CSV are file sources; NDJSON is an existing local
FHIR analytics input. Redis and search indexes are not assumed authoritative
clinical registries. MongoDB evidence covers a narrow, explicit BSON subset
only. No database publication beyond the existing local SQLite analytics
destination is verified by this matrix. Remote FHIR delivery is a separate
adapter/layer.

## Promotion gates (no paid or production resources)

- P1 institutional priorities: Oracle, SQL Server, Db2, Snowflake, BigQuery
  and other pending engines, with externally authorized synthetic sandboxes. Prefer open
  disposable fixtures when available; vendor accounts/licenses/compute
  explicitly approved before use, never embedded in CI.
- Pin exact source server image/version, driver version, R, target FHIR
  version and upstream package commits. Read-only fixture connection, reviewed
  SELECT/filter, parameter binding or a typed API request. Test scoped IDs,
  duplicate/zero-row/overflow handling and cross-batch repeatability.
- Assert exact integer/decimal lexical values; UTC and offset/date semantics;
  UTF-8; null versus missing; bounds in rows/bytes/time; source schema and
  nested fields. No implicit floating-point coercion or lossy casts.
- Verify streaming/fetch completion, cursor cleanup, cancellation, disconnect,
  timeout, failed/empty page, stable pagination and retry without duplicating
  or silently skipping records. Record reconciliation and loss metadata,
  independently read back result counts. Do not accept a successful connection
  alone as integration proof.
- Cloud query jobs may consume compute or write temporary results; the
  approved sandbox, read privileges, query limits, billing bounds and data
  location must be independently configured. No cloud connections are made
  by this registry or its CI.
- Publish exact synthetic evidence (run link and commit) only after passed
  tests, then update the registry. No clinical profile, vocabulary, production
  performance, national compliance, or security certification is inferred.

The consolidated package check tests registry metadata and class-only inspection. Exact individual source evidence links remain historical; current dependency regression tests do not promote untested routes.