\name{etl_stream_dbi}
\alias{etl_stream_dbi}
\title{Plan or stream bounded DBI SELECT query batches}
\usage{etl_stream_dbi(con, query, params = list(), callback = NULL,
  batch_size = 1000L, max_rows = 100000L, dry_run = TRUE, strategy = "dbi-bind")}
\arguments{
  \item{con}{Open DBI source connection. The caller must enforce read-only permissions before execution.}
  \item{query}{Trusted single SELECT statement using the driver's bound placeholders; no semicolons.}
  \item{params}{List of scalar parameters bound by the DBI driver.}
  \item{callback}{Function receiving a batch data.frame and its number; required when executing.}
  \item{batch_size}{Maximum number of rows requested per fetch. The driver may buffer results internally.}
  \item{max_rows}{Maximum rows delivered successfully; exceeding this fails the stream.}
  \item{dry_run}{If TRUE (default), return a redacted plan without sending SQL.}
  \item{strategy}{Default \code{dbi-bind}; explicitly select experimental \code{h2-rjdbc} for the exact tested embedded H2 2.5.252 JDBC driver and versions only. Requires non-missing scalar text parameters and explicit SQL character projections for returned fields. The experimental \code{firebird-rjdbc-local-fixture} strategy is strictly limited to exact synthetic Firebird fixture, loaded JAR digest, fixed local reader/read-only connection, explicit opt-in and fixed SELECT with max two rows.}
}
\description{
Development adapter prototype for streaming approved SELECT queries through DBI.
The default plan does not execute any SQL or contact a FHIR server.
When execution is explicit, parameters are bound by the driver and original
data.frame column classes are preserved as supplied. Fetching proceeds in
bounded batches; the entire result is not accumulated by this function.
}
\details{
The optional h2-rjdbc strategy restricts the connection to the tested embedded H2 memory database and exact RJDBC, rJava, DBI and Java versions, and binds through RJDBC's prepared query submission without SQL interpolation. Other JDBC engines or H2 modes are not established by this test. The Firebird fixture-only strategy uses the same explicit prepare-at-send path but has separate exact fixture/JAR/metadata and projection guards; no generic Firebird or JDBC support. Use a dedicated database
account with read-only permissions: even SELECT can invoke routines with side
effects, so the lexical check is not a SQL safety parser. Never pass
untrusted SQL. The callback can have side effects: unlike etl_run, this
adapter does not roll them back or persist a checkpoint. A row-limit,
callback or driver failure means the stream is incomplete. Exact DECIMAL,
large integer and timestamp semantics depend on the driver; use explicit
dialect-specific projections where required. No database credentials,
parameter values or SQL text are returned. The query hash does not identify
its parameter values or source state; retain and protect those separately.
No FHIR mapping or server writes are implemented in this adapter.
}
\value{A redacted plan or execution summary with source schema and row counts.}
\examples{
if (requireNamespace("RSQLite", quietly = TRUE)) {
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  DBI::dbWriteTable(con, "fictional", data.frame(id = 1:3))
  etl_stream_dbi(con, "SELECT id FROM fictional WHERE id >= ?", list(2L))
  etl_stream_dbi(con, "SELECT id FROM fictional WHERE id >= ?", list(2L),
                 callback = function(x, batch) print(nrow(x)), dry_run = FALSE)
  DBI::dbDisconnect(con)
}
}
