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

#' Plan or stream bounded SELECT query batches through DBI
#' @param con Open source DBI connection; read-only permissions required for execution.
#' @param query Trusted single SELECT statement using driver-specific placeholders.
#' @param params List of scalar parameters bound by the driver.
#' @param callback Function called with a data.frame and its batch number.
#' @param batch_size Maximum rows requested per dbFetch call.
#' @param max_rows Maximum delivered rows before failing closed.
#' @param dry_run Logical; TRUE returns a plan without submitting SQL.
#' @return Redacted plan or an execution summary. No FHIR writes.
#' @export
etl_stream_dbi <- function(con, query, params = list(), callback = NULL,
                           batch_size = 1000L, max_rows = 100000L,
                           dry_run = TRUE) {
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
  if (dry_run) return(plan)
  if (!is.function(callback)) {
    .abort_etl("source", "Provide a batch callback before executing the query.")
  }
  # A SELECT may invoke database routines with side effects. The lexical
  # constraint above is not a security parser. Enforce read-only permissions
  # on the caller-provided database connection; never accept untrusted SQL.
  result <- .safe(DBI::dbSendQuery(con, query), "source",
                  "Could not start the reviewed query.")
  on.exit(try(DBI::dbClearResult(result), silent = TRUE), add = TRUE)
  if (length(params)) {
    .safe(DBI::dbBind(result, params), "source", "Could not bind query parameters.")
  }
  rows <- 0
  batch <- 0L
  schema <- NULL
  repeat {
    # Ask for at most one row past the limit to detect truncation rather than
    # silently announcing success for a prefix. Avoid integer overflow.
    to_fetch <- min(batch_size, (as.double(max_rows) - rows) + 1)
    data <- .safe(DBI::dbFetch(result, n = as.integer(to_fetch)), "source",
                  "Could not fetch a source batch.", batch + 1L)
    if (!is.data.frame(data)) {
      .abort_etl("source", "The DBI driver did not provide a data.frame.", batch + 1L)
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
