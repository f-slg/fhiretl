# Static, evidence-scoped source planning. No DB interaction or credentials.
#' List source connector capabilities and planned adapters
#'
#' @return A data.frame of engine/file capabilities and evidence links.
#' @export
etl_source_registry <- function() {
  result <- data.frame(
    source = c("sqlite", "postgresql", "mariadb", "mysql", "oracle", "sqlserver", "db2", "hana", "firebird", "duckdb", "snowflake", "bigquery", "redshift", "databricks", "spark", "trino", "presto", "clickhouse", "mongodb", "couchdb", "cassandra", "bigtable", "neo4j", "redis", "dynamodb", "elasticsearch", "opensearch", "arrow_ipc", "parquet", "csv", "ndjson"),
    label = c("SQLite", "PostgreSQL", "MariaDB", "MySQL Community", "Oracle Database", "Microsoft SQL Server", "IBM Db2", "SAP HANA", "Firebird", "DuckDB", "Snowflake", "Google BigQuery", "Amazon Redshift", "Databricks SQL", "Apache Spark", "Trino", "PrestoDB", "ClickHouse", "MongoDB", "Apache CouchDB", "Apache Cassandra", "Google Bigtable", "Neo4j", "Redis", "Amazon DynamoDB", "Elasticsearch", "OpenSearch", "Arrow IPC / Feather", "Parquet", "CSV", "FHIR R4 NDJSON / gzip"),
    category = c("relational", "relational", "relational", "relational", "relational", "relational", "relational", "relational", "relational", "embedded_analytics", "cloud_warehouse", "cloud_warehouse", "cloud_warehouse", "cloud_warehouse", "distributed_sql", "distributed_sql", "distributed_sql", "columnar_analytics", "document", "document", "wide_column", "wide_column", "graph", "key_value", "key_value", "search", "search", "file", "file", "file", "file"),
    interface = c("dbi", "dbi", "dbi", "dbi", "dbi_odbc", "dbi_odbc", "dbi_odbc", "dbi_odbc", "dbi_jdbc", "dbi", "dbi_odbc", "dbi_api", "dbi_odbc", "dbi_odbc", "dbi_spark", "dbi_jdbc", "dbi_jdbc", "dbi", "document_bson", "document_http", "cql_client", "bigtable_api", "graph_http", "redis_protocol", "aws_api", "search_http", "search_http", "file_arrow", "file_arrow", "file_csv", "file_ndjson"),
    driver_route = c("RSQLite", "RPostgres", "RMariaDB", "RMariaDB", "odbc; Oracle Instant Client + ODBC driver", "odbc; Microsoft ODBC Driver", "odbc; IBM Data Server ODBC/CLI", "odbc; SAP HANA HDBODBC client", "RJDBC; Jaybird JDBC", "duckdb", "odbc; Snowflake ODBC", "bigrquery", "odbc; Amazon Redshift ODBC", "odbc; Databricks ODBC", "sparklyr", "RJDBC; Trino JDBC", "RJDBC; PrestoDB JDBC", "RClickhouse", "mongolite", "httr2 (candidate HTTP adapter)", "approved CQL client; R adapter research", "authorized Bigtable client; R adapter research", "httr2 (candidate Query API adapter)", "redux", "paws.database", "httr2 (candidate search API adapter)", "httr2 (candidate search API adapter)", "arrow", "arrow / DuckDB", "arrow / explicit R parser", "base R; jsonlite"),
    connection_class = c("SQLiteConnection", "PqConnection", "MariaDBConnection", "MariaDBConnection", "", "", "", "", "", "duckdb_connection", "", "", "", "", "", "", "", "", "mongo", "", "", "", "", "", "", "", "", "", "", "", ""),
    status = c("verified_db_preview", "verified_db_preview", "verified_db_preview", "verified_db_preview", "planned", "planned", "planned", "planned", "planned", "verified_db_preview", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "verified_db_preview", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "planned", "verified_file_analytics"),
    entrypoint = c("etl_stream_dbi / etl_preview_fhir", "etl_stream_dbi / etl_preview_fhir", "etl_stream_dbi / etl_preview_fhir", "etl_stream_dbi / etl_preview_fhir", "none", "none", "none", "none", "none", "etl_stream_dbi / etl_preview_fhir", "none", "none", "none", "none", "none", "none", "none", "none", "etl_preview_mongo", "none", "none", "none", "none", "none", "none", "none", "none", "none", "none", "none", "etl_run"),
    priority = c("P1", "P1", "P1", "P1", "P1", "P1", "P1", "P2", "P2", "P1", "P1", "P1", "P2", "P2", "P2", "P2", "P2", "P1", "P1", "P2", "P2", "P2", "P2", "P2", "P2", "P2", "P2", "P2", "P2", "P2", "P1"),
    driver_documentation = c("https://CRAN.R-project.org/package=RSQLite", "https://CRAN.R-project.org/package=RPostgres", "https://CRAN.R-project.org/package=RMariaDB", "https://CRAN.R-project.org/package=RMariaDB", "https://www.oracle.com/database/technologies/faq-instant-client.html", "https://learn.microsoft.com/sql/connect/odbc/download-odbc-driver-for-sql-server", "https://www.ibm.com/docs/en/db2/11.5.x?topic=drivers-data-server-driver-odbc-cli", "https://help.sap.com/docs/hana-cloud/sap-hana-cloud-getting-started-guide/connect-to-sap-hana-database-in-sap-hana-cloud-via-odbc", "https://firebirdsql.org/en/jdbc-driver/", "https://CRAN.R-project.org/package=duckdb", "https://docs.snowflake.com/en/developer-guide/odbc/odbc-download", "https://CRAN.R-project.org/package=bigrquery", "https://docs.aws.amazon.com/redshift/latest/mgmt/configuring-connections.html", "https://docs.databricks.com/aws/en/integrations/odbc/", "https://CRAN.R-project.org/package=sparklyr", "https://trino.io/docs/current/client/jdbc.html", "https://prestodb.io/getting-started/", "https://CRAN.R-project.org/package=RClickhouse", "https://CRAN.R-project.org/package=mongolite", "https://docs.couchdb.org/en/stable/api/database/find.html", "https://cassandra.apache.org/doc/latest/cassandra/developing/cql/dml.html", "https://docs.cloud.google.com/bigtable/docs/reference/libraries", "https://neo4j.com/docs/query-api/current/query/", "https://redis.io/docs/latest/commands/scan/", "https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Query.Pagination.html", "https://www.elastic.co/guide/en/elasticsearch/reference/8.19/paginate-search-results.html", "https://docs.opensearch.org/latest/search-plugins/searching-data/point-in-time/", "https://arrow.apache.org/docs/r/", "https://arrow.apache.org/docs/dev/r/articles/dataset.html", "https://arrow.apache.org/docs/dev/r/articles/dataset.html", "https://hl7.org/fhir/R4/nd-json.html"),
    evidence_url = c("https://github.com/f-slg/fhiretl/actions/runs/51968403633", "https://github.com/f-slg/fhiretl/actions/runs/51968403633", "https://github.com/f-slg/fhiretl/actions/runs/51968403633", "https://github.com/f-slg/fhiretl/actions/runs/51975411873", "", "", "", "", "", "https://github.com/f-slg/fhiretl/actions/runs/51968403633", "", "", "", "", "", "", "", "", "https://github.com/f-slg/fhiretl/actions/runs/51969229377", "", "", "", "", "", "", "", "", "", "", "", "https://github.com/f-slg/fhiretl/actions/runs/51964897270"),
    test_scope_or_next_gate = c("Synthetic SQLite source preview; SQLite local analytics sink separately tested.", "PostgreSQL 16.8; bound parameters, typed casts, 1k/10k, replay and failure recovery.", "MariaDB 11.4.5; prepared filter, explicit precision casts and replay.", "MySQL 8.4.5; two of three synthetic rows, exact unsigned BIGINT/DECIMAL and UTC TIMESTAMP with explicit casts.", "Test approved local instance/driver; NUMBER scale, TIMESTAMP WITH TIME ZONE, CLOB bounds and read-only transaction.", "Test approved instance, DECIMAL and BIGINT text, DATETIMEOFFSET, Unicode, parameter markers and TLS.", "Test selected LUW edition, DECFLOAT, DECIMAL, timestamp, result cleanup and read-only isolation; other editions separate.", "Test authenticated TLS, DECIMAL, NVARCHAR, DATE/TIMESTAMP, prepared query and consistent snapshot.", "Test local Community server; INT128, DECFLOAT, time zones and bounded fetch/cancellation.", "DuckDB 2.0.1; synthetic local query and exact explicit casts.", "Authorized sandbox only; NUMBER, TIMESTAMP_TZ, VARIANT reject-or-project, budget/query timeout and result paging.", "Authorized project only; maximum bytes billed, job cancellation, exact NUMERIC/BIGNUMERIC, nested/repeated projection and API paging.", "Authorized sandbox; DECIMAL scale, SUPER projection, query limits and streaming/fetch memory.", "Authorized warehouse; catalog/schema, DECIMAL, nested types, typed parameters, result limits and query cancellation.", "Local isolated cluster; DBI bind/fetch contract, DECIMAL, nested arrays/structs, explicit selection and no unbounded collect.", "Isolated open test engine; prepared statements, DECIMAL, catalog/schema, pagination and cancellation.", "Separate connector from Trino; prepared query/fetch/cancellation, DECIMAL and catalog boundaries.", "Isolated open test engine; UInt64/Decimal exact text, DateTime64 timezone, bounded fetch/result limit and cancellation.", "MongoDB 7.0.16; strict top-level BSON text/ObjectId/Decimal128 fixed lexical scale/ISO UTC dates only; no nested/Int64/bare Double.", "Reviewed Mango find, explicit projected fields, bounded bookmarks, revisions/conflicts and repeatability on immutable fixture.", "Partition-key limits, paging state, explicit consistency level, TTL/tombstones and exact decimal types.", "Authorized emulator/sandbox; bounded row-key range, cell families/version timestamps and interruption recovery.", "Parameterized Cypher, bounded paths/cardinality, stable scoped IDs, typed results and response errors independent of HTTP status.", "Bounded cursor scans, duplicate/empty pages, expiry changes, typed serialization and snapshot caveat.", "Authorized emulator/sandbox; key-scoped Query, empty pages with continuation token, N string precision, consistency and read capacity budget.", "Point-in-time plus stable search_after, bounds, typed values, missing/null and PIT closure.", "Separate engine; PIT lifecycle, stable tie-break, consistent pagination and retry/expiry tests.", "File source, not database. Validate schema, bounded record batches, integer/decimal precision and immutable content fingerprint.", "File source, not database. Fix projection/schema/partitions, decimal/date typed values and content hashes.", "File source, not database. Explicit UTF-8/schema/delimiter, no automatic floating coercion, malformed row quarantine.", "Local FHIR R4 analytics to SQLite; not tabular-to-FHIR or database-source preview."),
    stringsAsFactors = FALSE
  )
  # Only the exact official ClickHouse ODBC synthetic fixture route is tested.
  ch <- result$source == "clickhouse"
  result$interface[ch] <- "dbi_odbc"
  result$driver_route[ch] <- "odbc 1.7.2; official ClickHouse ODBC 1.7.0"
  result$connection_class[ch] <- "OdbcConnection"
  result$status[ch] <- "verified_db_preview"
  result$entrypoint[ch] <- "etl_stream_dbi / etl_preview_fhir"
  result$driver_documentation[ch] <- "https://github.com/ClickHouse/clickhouse-odbc"
  result$evidence_url[ch] <- "https://github.com/f-slg/fhiretl/actions/runs/51978418791"
  result$test_scope_or_next_gate[ch] <- paste("ClickHouse 26.8.76.5; static trusted SELECT,",
    "read-only test role, lexical UInt64/Decimal128, source bounds and R4 replay.",
    "Prepared binding, timezone and production fetch/cancellation are not verified.")
  result <- rbind(result, data.frame(
    source = "h2", label = "H2", category = "embedded_analytics", interface = "dbi_jdbc",
    driver_route = "RJDBC 0.2-10; embedded H2 2.5.252", connection_class = "JDBCConnection",
    status = "verified_db_preview", entrypoint = "etl_stream_dbi / etl_preview_fhir (strategy=h2-rjdbc)", priority = "P2",
    driver_documentation = "https://www.h2database.com/html/main.html",
    evidence_url = "https://github.com/f-slg/fhiretl/actions/runs/51980553306", test_scope_or_next_gate = "Explicit h2-rjdbc only: embedded H2 memory, pinned DBI 1.4.0/RJDBC 0.2-10/rJava 1.0-18/Java 21.0.9+10; text binds and projections, bounds/replay. Generic dbi-bind and other JDBC engines unverified.",
    stringsAsFactors = FALSE))
  files <- result$source %in% c("csv","parquet")
  result$interface[files] <- "local_file_duckdb"
  result$driver_route[files] <- "DuckDB 2.0.1; private bound single-file projection"
  result$status[files] <- "verified_file_preview"
  result$entrypoint[files] <- "etl_preview_file"
  result$driver_documentation[files] <- "https://r.duckdb.org/reference/duckdb.html"
  result$evidence_url[files] <- "https://github.com/f-slg/fhiretl/actions/runs/53169804460"
  result$test_scope_or_next_gate[result$source=="csv"] <- "Synthetic CSV Patient preview, strict unique header, text casts, explicit UTC, physical/row/byte bounds and replay; no remote paths."
  result$test_scope_or_next_gate[result$source=="parquet"] <- "Synthetic flat Parquet Observation preview, exact BIGINT/DECIMAL/UTC timestamp, schema refusal, physical/row/byte bounds and replay; no remote paths."
  result$file_preview_verified <- result$status == "verified_file_preview"
  result$db_preview_verified <- result$status == "verified_db_preview"
  result$file_analytics_verified <- result$status == "verified_file_analytics"
  # No warehouse publication, clinical validation, or live connection inferred.
  result$db_destination_verified <- FALSE
  result$db_destination_verified[result$source == "sqlite"] <- TRUE
  result
}

#' Create an offline plan for a caller-managed source
#'
#' @param source Exact source ID from etl_source_registry().
#' @param connection Optional open connection: class inspection only; no
#'   connection methods are invoked and the object is never returned.
#' @param require_verified Require recorded synthetic source evidence.
#' @return A static redacted planning list. Does not authorize execution.
#' @export
etl_source_plan <- function(source, connection = NULL, require_verified = FALSE) {
  if (!is.character(source) || length(source) != 1L || is.na(source) ||
      !nzchar(source))
    stop("Use an exact source ID from etl_source_registry().", call. = FALSE)
  if (!is.logical(require_verified) || length(require_verified) != 1L ||
      is.na(require_verified))
    stop("require_verified must be TRUE or FALSE.", call. = FALSE)
  reg <- etl_source_registry()
  row <- reg[reg$source == source, , drop = FALSE]
  if (nrow(row) != 1L)
    stop("Unknown source ID; inspect etl_source_registry().", call. = FALSE)
  evidence <- row$db_preview_verified || row$file_analytics_verified || row$file_preview_verified
  if (require_verified && !evidence)
    stop("Source is planned; no synthetic integration evidence yet.", call. = FALSE)
  checked <- FALSE
  if (!is.null(connection)) {
    if (!row$db_preview_verified)
      stop("Connection inspection is only available for tested DB preview routes.",
           call. = FALSE)
    # This cannot establish database identity: mysql and mariadb share class.
    # Deliberately do not use dbIsValid, dbGetInfo, print, or credential APIs.
    if (!inherits(connection, row$connection_class) ||
        (row$interface %in% c("dbi", "dbi_odbc", "dbi_jdbc") && !inherits(connection, "DBIConnection")))
      stop("Connection class differs from the recorded source route.", call. = FALSE)
    checked <- TRUE
  }
  plan <- as.list(row[1L, , drop = FALSE])
  plan$connection_class_checked <- checked
  plan$server_identity_verified <- FALSE
  plan$read_only_verified <- FALSE
  plan$network_accessed <- FALSE
  plan$execution_authorized <- FALSE
  plan$credential_policy <- "caller-managed; no storage or retrieval"
  plan
}
