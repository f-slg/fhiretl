\name{etl_preview_file}
\alias{etl_preview_file}
\title{Bounded local CSV or Parquet to offline FHIR R4 preview}
\usage{
etl_preview_file(path, mapping, projection, utc_columns = character(),
  max_file_bytes = 16L * 1024L * 1024L, batch_size = 1000L,
  max_rows = 10000L, byte_limits = .preview_byte_defaults(),
  expected_engine_shas = NULL, dry_run = TRUE, previous = NULL,
  include_bundle = FALSE)
}
\arguments{
\item{path}{Existing single local regular CSV or Parquet file (no URL/glob).}
\item{mapping}{Reviewed fhirbuild R4 mapping.}
\item{projection}{Named character vector: output column names mapped to distinct source column names.}
\item{utc_columns}{Output names explicitly projected as UTC timestamps.}
\item{max_file_bytes}{Physical file bound, at most 64 MiB.}
\item{batch_size}{Positive fetch batch bound.}
\item{max_rows}{Positive row bound, at most 100000.}
\item{byte_limits}{Named field, document, batch and total byte limits.}
\item{expected_engine_shas}{Optional exact candidate Git SHA pins.}
\item{dry_run}{Default TRUE returns a no-SQL plan; FALSE reads local bytes and previews.}
\item{previous}{Optional previous manifest with matching format and projection.}
\item{include_bundle}{TRUE explicitly includes generated collection JSON.}
}
\value{Redacted plan or existing offline FHIR R4 preview plus file SHA-256 provenance.}
\description{Reads only an explicitly selected single local file through the verified optional DuckDB 2.0.1 driver, using a private in-memory connection with a bound file allowlist, locked external access, no extension auto-install/load, and fixed queries with quoted column identifiers.}
\details{CSV format options are fixed, never detected automatically. CSV supports an unquoted unique ASCII comma header, strict UTF-8, no raw NUL, text columns, standard quoted values, and physical line bounds. Parquet supports a flat bounded scalar schema; integer/decimal casts preserve exact text, projected UTC timestamps require millisecond/microsecond UTC logical metadata and are formatted as UTC. Naive timestamps, floating types, nested schemas and projected nulls are refused. CSV declared UTC columns must contain explicit calendar-valid Z timestamps. Rows and bytes are limited after driver fetch, not guaranteed process memory; ordered query may allocate before fetch. No arbitrary SQL, remote files, writes, network transport or clinical validation. Require immutable authorized synthetic sources.}
