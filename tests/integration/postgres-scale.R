# Disposable PostgreSQL only; no production connections and no FHIR writes.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_POSTGRES_TEST") == "1")
args <- commandArgs(trailingOnly = TRUE)
sizes <- if (!length(args)) c(1000L, 10000L) else suppressWarnings(as.integer(args))
stopifnot(length(sizes) <= 3L, all(!is.na(sizes)), all(sizes >= 1L & sizes <= 100000L))
con <- DBI::dbConnect(RPostgres::Postgres(), host = "127.0.0.1", port = 5432L,
                      user = "postgres", password = "synthetic-only", dbname = "postgres")
tryCatch({
  DBI::dbExecute(con, "BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY")
  # Prepared bound parameter, stable logical identities and deterministic order.
  q <- paste0("SELECT 'demo-o' || lpad(i::text, 6, '0') AS id, ",
              "(72.00::numeric(8,2))::text AS weight ",
              "FROM generate_series(1, $1::integer) AS x(i) ORDER BY i")
  m <- fhirbuild::build_mapping("Observation",
    fields = c(id = "id", "valueQuantity.value" = "weight"),
    constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
                     "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
  for (n in sizes) {
    gc()
    t <- system.time(a <- etl_preview_fhir(con, q, m, params = list(n),
        batch_size = 500L, max_rows = n, dry_run = FALSE, include_bundle = TRUE))
    # Exact numeric lexical token for each Observation; do not reserialize.
    tokens <- gregexpr('"value"\\s*:\\s*72\\.00(?=[,}\\s])', a$bundle_json, perl = TRUE)[[1L]]
    decimal_count <- sum(tokens >= 0L)
    stopifnot(a$manifest$source_rows == n, a$manifest$resources == n,
              a$batches == ceiling(n/500), decimal_count == n)
    cat(sprintf("BENCHMARK PostgreSQL rows=%d accepted=%d rejected=0 batches=%d decimal_exact=%d elapsed_seconds=%.3f rows_per_second=%.1f\n",
        n, a$manifest$resources, a$batches, decimal_count, t[["elapsed"]],
        n/max(t[["elapsed"]], 0.001)))
    # Full replay at 1k with different batch partition, same identity & content.
    if (n <= 1000L) {
      b <- etl_preview_fhir(con, q, m, params = list(n), batch_size = 137L,
                           max_rows = n, dry_run = FALSE, previous = a$manifest)
      stopifnot(b$reconciliation == "identical")
      cat("REPLAY cross-partition deterministic: PASS\n")
    }
    rm(a)
  }
  # Duplicate logical identity across batches: entire preview fails closed;
  # nothing is accepted for delivery, no partial manifest emitted.
  duplicate_q <- paste0("SELECT 'duplicate'::text AS id, '72.00'::text AS weight ",
                        "FROM generate_series(1, $1::integer) AS x(i) ORDER BY i")
  err <- tryCatch(etl_preview_fhir(con, duplicate_q, m, params = list(2L),
                                  batch_size = 1L, max_rows = 2L, dry_run = FALSE),
                  error = identity)
  stopifnot(inherits(err, "fhiretl_error"))
  cat("DUPLICATE input_rows=2 accepted_for_delivery=0 preview_aborted=TRUE\n")
  err <- tryCatch(etl_stream_dbi(con, q, params = list(1000L), batch_size = 100L,
      max_rows = 1000L, dry_run = FALSE,
      callback = function(data, n) if (n == 2L) stop("synthetic cancellation")),
    error = identity)
  stopifnot(inherits(err, "fhiretl_error"), err$phase == "callback")
  # Cursor is closed; read-only transaction can continue after a client error.
  retry <- etl_preview_fhir(con, q, m, params = list(10L), max_rows = 10L,
                           dry_run = FALSE)
  stopifnot(retry$manifest$resources == 10L)
  cat("CANCELLATION cursor cleanup and retry: PASS\n")
  DBI::dbExecute(con, "ROLLBACK")
  # A server-side SQL error aborts a PostgreSQL transaction; caller rolls
  # back explicitly, then retries using a new consistent read snapshot.
  DBI::dbExecute(con, "BEGIN READ ONLY")
  err <- tryCatch(etl_stream_dbi(con, "SELECT 1 / $1::integer AS bad",
     params = list(0L), dry_run = FALSE, callback = function(data, n) NULL),
    error = identity)
  stopifnot(inherits(err, "fhiretl_error"))
  DBI::dbExecute(con, "ROLLBACK")
  DBI::dbExecute(con, "BEGIN READ ONLY")
  retry <- etl_preview_fhir(con, q, m, params = list(10L), max_rows = 10L,
                           dry_run = FALSE)
  stopifnot(retry$manifest$resources == 10L)
  DBI::dbExecute(con, "ROLLBACK")
  cat("SQL ERROR explicit rollback and fresh snapshot retry: PASS\n")
}, finally = DBI::dbDisconnect(con))
