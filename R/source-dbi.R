# Read-oriented prototype. Drivers are responsible for transport, permissions
# and value representations; this adapter does not coerce source data.
.db_limit <- function(x) {
  is.numeric(x) && length(x) == 1L && !is.na(x) && is.finite(x) &&
    x >= 1 && x == floor(x) && x <= .Machine$integer.max
}

.db_schema <- function(x) {
  list(columns = names(x), storage = unname(vapply(x, typeof, character(1))),
       classes = unname(lapply(x, class)))
}

# Opt-in only: RJDBC 0.2-10 prepares and binds at dbSendQuery(..., list=).
# Guard the exact tested driver, runtime and embedded H2 backend; do not extend
# this binding strategy to arbitrary JDBC connections.
.db_source_strategy <- function(strategy) {
  if (!is.character(strategy) || length(strategy) != 1L || is.na(strategy) ||
      !strategy %in% c("dbi-bind", "h2-rjdbc")) {
    .abort_etl("source", "Use the explicit dbi-bind or h2-rjdbc source strategy.")
  }
  strategy
}

.db_h2_binding <- function(con, params) {
  if (!inherits(con, "JDBCConnection") || !requireNamespace("RJDBC", quietly = TRUE) ||
      !requireNamespace("rJava", quietly = TRUE) ||
      !identical(utils::packageDescription("RJDBC")$Version, "0.2-10") ||
      !identical(utils::packageDescription("rJava")$Version, "1.0-18") ||
      !identical(utils::packageDescription("DBI")$Version, "1.4.0")) {
    .abort_etl("source", "h2-rjdbc requires the tested RJDBC, rJava and DBI connection versions.")
  }
  if (!length(params) || !all(vapply(params, function(x)
    is.character(x) && length(x) == 1L && !is.na(x), logical(1)))) {
    .abort_etl("source", "h2-rjdbc requires at least one non-missing scalar text bound parameter.")
  }
  md <- .safe({
    meta <- rJava::.jcall(methods::slot(con, "jc"), "Ljava/sql/DatabaseMetaData;", "getMetaData")
    list(product = rJava::.jcall(meta, "S", "getDatabaseProductName"),
         version = rJava::.jcall(meta, "S", "getDatabaseProductVersion"),
         driver = rJava::.jcall(meta, "S", "getDriverName"),
         driver_version = rJava::.jcall(meta, "S", "getDriverVersion"),
         url = rJava::.jcall(meta, "S", "getURL"),
         java = rJava::.jcall("java/lang/System", "S", "getProperty", "java.runtime.version"))
  }, "source", "Could not verify the embedded H2 JDBC driver metadata.")
  version_pin <- function(x) is.character(x) && length(x) == 1L &&
    !is.na(x) && grepl("^2\\.5\\.252($|[[:space:]])", x)
  if (!identical(md$product, "H2") || !identical(md$driver, "H2 JDBC Driver") ||
      !version_pin(md$version) || !version_pin(md$driver_version) ||
      !is.character(md$url) || length(md$url) != 1L || is.na(md$url) ||
      !grepl("^jdbc:h2:mem:[A-Za-z0-9_-]+$", md$url) ||
      !identical(md$java, "21.0.9+10-LTS")) {
    .abort_etl("source", "h2-rjdbc is restricted to the tested embedded H2 2.5.252 and Java build.")
  }
  # No JDBC URL, user, query, or parameter values appear in this metadata.
  list(strategy = "h2-rjdbc-prepare-at-send", backend = "embedded-H2-memory",
       product_version = md$version, driver_version = md$driver_version,
       RJDBC = "0.2-10", rJava = "1.0-18", DBI = "1.4.0", java = md$java,
       parameter_contract = "scalar-text", projection_contract = "explicit-character-columns")
}

#' Plan or stream bounded SELECT query batches through DBI
#' @param con Open source DBI connection; read-only permissions required for execution.
#' @param query Trusted single SELECT statement using driver-specific placeholders.
#' @param params List of scalar parameters bound by the driver.
#' @param callback Function called with a data.frame and its batch number.
#' @param batch_size Maximum rows requested per dbFetch call.
#' @param max_rows Maximum delivered rows before failing closed.
#' @param dry_run Logical; TRUE returns a plan without submitting SQL.
#' @param strategy Explicit source binding strategy: default dbi-bind, or experimental h2-rjdbc.
#' @return Redacted plan or an execution summary. No FHIR writes.
#' @export
etl_stream_dbi <- function(con, query, params = list(), callback = NULL,
                           batch_size = 1000L, max_rows = 100000L,
                           dry_run = TRUE, strategy = "dbi-bind") {
  strategy <- .db_source_strategy(strategy)
  if (!inherits(con, "DBIConnection") || !DBI::dbIsValid(con)) {
    .abort_etl("source", "Use a valid DBI source connection.")
  }
  if (!is.character(query) || length(query) != 1L || is.na(query) ||
      !grepl("^[[:space:]]*SELECT([[:space:]]|\\()", query, ignore.case = TRUE) ||
      grepl(";", query, fixed = TRUE)) {
    .abort_etl("source", "Use a single reviewed SELECT statement without semicolons.")
  }
  if (!is.list(params) || !all(vapply(params, function(x)
    is.atomic(x) && length(x) == 1L, logical(1)))) {
    .abort_etl("source", "Bind a list of scalar parameters through the driver.")
  }
  if (!.db_limit(batch_size) || !.db_limit(max_rows)) {
    .abort_etl("source", "batch_size and max_rows must be positive integers.")
  }
  if (!is.logical(dry_run) || length(dry_run) != 1L || is.na(dry_run)) {
    .abort_etl("source", "dry_run must be TRUE or FALSE.")
  }
  plan <- list(status = "dry-run",
               driver_class = class(con)[[1L]],
               query_sha256 = digest::digest(enc2utf8(query), algo = "sha256",
                                              serialize = FALSE),
               parameter_count = length(params),
               batch_size = as.integer(batch_size), max_rows = as.integer(max_rows))
  if (strategy == "h2-rjdbc") plan$source_binding <- .db_h2_binding(con, params)
  if (dry_run) return(plan)
  if (!is.function(callback)) {
    .abort_etl("source", "Provide a batch callback before executing the query.")
  }
  # A SELECT may invoke database routines with side effects. The lexical
  # constraint above is not a security parser. Enforce read-only permissions
  # on the caller-provided database connection; never accept untrusted SQL.
  result <- if (strategy == "h2-rjdbc") {
    .safe(DBI::dbSendQuery(con, query, list = unname(params)), "source",
          "Could not start the reviewed H2 prepared query.")
  } else .safe(DBI::dbSendQuery(con, query), "source",
               "Could not start the reviewed query.")
  on.exit(try(DBI::dbClearResult(result), silent = TRUE), add = TRUE)
  if (strategy == "dbi-bind" && length(params)) {
    .safe(DBI::dbBind(result, params), "source", "Could not bind query parameters.")
  }
  rows <- 0
  batch <- 0L
  schema <- NULL
  repeat {
    # Ask for at most one row past the limit to detect truncation rather than
    # silently announcing success for a prefix. Avoid integer overflow.
    to_fetch <- min(batch_size, (as.double(max_rows) - rows) + 1)
    data <- if (strategy == "h2-rjdbc") {
      .safe(DBI::dbFetch(result, n = as.integer(to_fetch), block = as.integer(to_fetch)),
            "source", "Could not fetch an H2 source batch.", batch + 1L)
    } else .safe(DBI::dbFetch(result, n = as.integer(to_fetch)), "source",
                 "Could not fetch a source batch.", batch + 1L)
    if (!is.data.frame(data)) {
      .abort_etl("source", "The DBI driver did not provide a data.frame.", batch + 1L)
    }
    if (strategy == "h2-rjdbc" && nrow(data) > 0L &&
        !all(vapply(data, is.character, logical(1)))) {
      .abort_etl("source", "h2-rjdbc requires explicit character projections; cast numeric/decimal/BIGINT columns in reviewed SQL.", batch + 1L)
    }
    current <- .db_schema(data)
    if (is.null(schema)) schema <- current
    if (!identical(schema, current)) {
      .abort_etl("source", "Source batch schema changed; no implicit coercion.", batch + 1L)
    }
    nr <- nrow(data)
    if (!nr) break
    if (rows + nr > max_rows) {
      .abort_etl("source", "Source row limit exceeded; the stream is incomplete.", batch + 1L)
    }
    batch <- batch + 1L
    .safe(callback(data, batch), "callback", "Source consumer failed.", batch)
    rows <- rows + nr
    done <- .safe(DBI::dbHasCompleted(result), "source", "Could not check query completion.")
    if (isTRUE(done)) break
  }
  plan$status <- "read"
  plan$rows <- rows
  plan$batches <- batch
  plan$schema <- schema
  plan
}
