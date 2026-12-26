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
      !strategy %in% c("dbi-bind", "h2-rjdbc", "firebird-rjdbc-local-fixture")) {
    .abort_etl("source", "Use the explicit dbi-bind, h2-rjdbc or firebird-rjdbc-local-fixture source strategy.")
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

# Synthetic fixture only, not a generic JDBC or remote Firebird source API.
.db_firebird_fixture_query <- function() {
  'SELECT ID AS "id",CAST(BIG_VALUE AS VARCHAR(64)) AS "big",CAST(QTY AS VARCHAR(64)) AS "weight",CAST(EVENT_DATE AS VARCHAR(10)) AS "event_date",NOTE AS "note" FROM SYNTHETIC WHERE ID >= ? ORDER BY ID'
}

.db_firebird_binding <- function(con, query, params, max_rows) {
  if (!identical(Sys.getenv("FHIRETL_FIREBIRD_LOCAL_FIXTURE"), "1") ||
      !identical(unname(Sys.info()[["sysname"]]), "Linux") ||
      !inherits(con, "JDBCConnection") || !requireNamespace("RJDBC", quietly = TRUE) ||
      !requireNamespace("rJava", quietly = TRUE) ||
      !identical(utils::packageDescription("RJDBC")$Version, "0.2-10") ||
      !identical(utils::packageDescription("rJava")$Version, "1.0-18") ||
      !identical(utils::packageDescription("DBI")$Version, "1.4.0"))
    .abort_etl("source", "firebird-rjdbc-local-fixture requires explicit synthetic opt-in and exact tested Linux JDBC bridge.")
  if (!identical(query, .db_firebird_fixture_query()))
    .abort_etl("source", "Firebird fixture strategy requires the exact reviewed fixture SELECT.")
  if (max_rows > 2L)
    .abort_etl("source", "Firebird fixture strategy requires a row bound at most two.")
  if (length(params) != 1L || !is.character(params[[1L]]) ||
      length(params[[1L]]) != 1L || is.na(params[[1L]]) ||
      nchar(enc2utf8(params[[1L]]), type = "bytes") > 128L)
    .abort_etl("source", "Firebird fixture strategy requires one bounded nonmissing scalar text parameter.")
  jc <- methods::slot(con, "jc")
  md <- .safe({
    meta <- rJava::.jcall(jc, "Ljava/sql/DatabaseMetaData;", "getMetaData")
    list(product = rJava::.jcall(meta,"S","getDatabaseProductName"),
      version = rJava::.jcall(meta,"S","getDatabaseProductVersion"),
      driver = rJava::.jcall(meta,"S","getDriverName"),
      driver_version = rJava::.jcall(meta,"S","getDriverVersion"),
      url = rJava::.jcall(meta,"S","getURL"),
      user = rJava::.jcall(meta,"S","getUserName"),
      readonly = rJava::.jcall(jc,"Z","isReadOnly"),
      java = rJava::.jcall("java/lang/System","S","getProperty","java.runtime.version"))
  }, "source", "Could not verify the fixed Firebird JDBC fixture metadata.")
  if (!identical(md$product,"Firebird 5.0") || !identical(md$version,"LI-V5.0.4.1812") ||
      !identical(md$driver,"Jaybird JCA/JDBC driver") || !identical(md$driver_version,"6.0.7") ||
      !identical(md$url,"jdbc:firebirdsql://127.0.0.1:13050//var/lib/firebird/data/fixture.fdb") ||
      !identical(md$user,"FIXTURE_READER") || !isTRUE(md$readonly) ||
      !identical(md$java,"21.0.9+10-LTS"))
    .abort_etl("source", "Firebird strategy requires exact fixed loopback fixture, reader identity and read-only connection.")
  # Verify the jar actually providing the connection class, not just a caller's
  # unrelated file hash or the driver's claimed version. Never follow URLs.
  sha <- .safe({
    clazz <- rJava::.jcall(jc,"Ljava/lang/Class;","getClass")
    domain <- rJava::.jcall(clazz,"Ljava/security/ProtectionDomain;","getProtectionDomain")
    code_source <- rJava::.jcall(domain,"Ljava/security/CodeSource;","getCodeSource")
    location <- rJava::.jcall(code_source,"Ljava/net/URL;","getLocation")
    if (!identical(rJava::.jcall(location,"S","getProtocol"),"file"))
      .abort_etl("source","Firebird requires an exact local Jaybird jar.")
    uri <- rJava::.jcall(location,"Ljava/net/URI;","toURI")
    path <- rJava::.jcall(uri,"S","getPath")
    if (!identical(basename(path),"jaybird-6.0.7.jar") ||
        !utils::file_test("-f",path) || is.na(file.info(path)$size) ||
        file.info(path)$size <= 0 || file.info(path)$size > 10000000L)
      .abort_etl("source","Firebird requires an exact bounded local Jaybird jar.")
    digest::digest(file=path,algo="sha256",serialize=FALSE)
  }, "source", "Could not fingerprint the loaded local Jaybird driver.")
  if (!identical(sha,"c0186747e4d56c6083095b722a6da2ae513735c9e6f53c17e48a42f4c4a12158"))
    .abort_etl("source","Loaded Jaybird jar digest does not match the fixture pin.")
  list(strategy="firebird-rjdbc-local-fixture",backend="synthetic-loopback-Firebird",
    product_version=md$version,driver_version=md$driver_version,driver_sha256=sha,
    RJDBC="0.2-10",rJava="1.0-18",DBI="1.4.0",java=md$java,
    connection_read_only=TRUE,parameter_contract="one-bounded-scalar-text",
    projection_contract="fixed-fixture-character-columns")
}

#' Plan or stream bounded SELECT query batches through DBI
#' @param con Open source DBI connection; read-only permissions required for execution.
#' @param query Trusted single SELECT statement using driver-specific placeholders.
#' @param params List of scalar parameters bound by the driver.
#' @param callback Function called with a data.frame and its batch number.
#' @param batch_size Maximum rows requested per dbFetch call.
#' @param max_rows Maximum delivered rows before failing closed.
#' @param dry_run Logical; TRUE returns a plan without submitting SQL.
#' @param strategy Explicit source binding strategy: default dbi-bind, experimental h2-rjdbc or fixed synthetic Firebird fixture only.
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
  if (strategy == "firebird-rjdbc-local-fixture")
    plan$source_binding <- .db_firebird_binding(con, query, params, max_rows)
  if (dry_run) return(plan)
  if (!is.function(callback)) {
    .abort_etl("source", "Provide a batch callback before executing the query.")
  }
  # A SELECT may invoke database routines with side effects. The lexical
  # constraint above is not a security parser. Enforce read-only permissions
  # on the caller-provided database connection; never accept untrusted SQL.
  result <- if (strategy %in% c("h2-rjdbc","firebird-rjdbc-local-fixture")) {
    .safe(DBI::dbSendQuery(con, query, list = unname(params)), "source",
          if (strategy == "h2-rjdbc") "Could not start the reviewed H2 prepared query." else
            "Could not start the fixed Firebird fixture query.")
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
    data <- if (strategy %in% c("h2-rjdbc","firebird-rjdbc-local-fixture")) {
      .safe(DBI::dbFetch(result, n = as.integer(to_fetch), block = as.integer(to_fetch)),
            "source", if (strategy == "h2-rjdbc") "Could not fetch an H2 source batch." else
              "Could not fetch a Firebird fixture source batch.", batch + 1L)
    } else .safe(DBI::dbFetch(result, n = as.integer(to_fetch)), "source",
                 "Could not fetch a source batch.", batch + 1L)
    if (!is.data.frame(data)) {
      .abort_etl("source", "The DBI driver did not provide a data.frame.", batch + 1L)
    }
    if (strategy == "h2-rjdbc" && nrow(data) > 0L &&
        !all(vapply(data, is.character, logical(1)))) {
      .abort_etl("source", "h2-rjdbc requires explicit character projections; cast numeric/decimal/BIGINT columns in reviewed SQL.", batch + 1L)
    }
    if (strategy == "firebird-rjdbc-local-fixture" &&
        (!identical(names(data), c("id","big","weight","event_date","note")) ||
         !all(vapply(data,is.character,logical(1)))))
      .abort_etl("source","Firebird fixture requires exact explicit character projection schema.",batch+1L)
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
