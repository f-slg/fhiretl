# These tests read real files: they need the exact verified optional driver.
skip_without_file_reader <- function() {
  skip_if_not_installed("fhirbuild")
  skip_if_not_installed("duckdb")
  skip_if_not(identical(as.character(utils::packageVersion("duckdb")), "2.0.1"),
              "duckdb 2.0.1")
}

csv_file <- function(lines, env = parent.frame()) {
  f <- local_file(".csv", env)
  writeBin(charToRaw(enc2utf8(paste0(paste(lines, collapse = "\n"), "\n"))), f)
  f
}

local_file <- function(ext, env) {
  f <- tempfile(fileext = ext)
  do.call(on.exit, list(substitute(unlink(F), list(F = f)), add = TRUE), envir = env)
  f
}

parquet_file <- function(sql, env = parent.frame()) {
  f <- local_file(".parquet", env)
  con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbExecute(con, paste0("COPY (", sql, ") TO ",
    DBI::dbQuoteString(con, normalizePath(f, winslash = "/", mustWork = FALSE)),
    " (FORMAT PARQUET)"))
  f
}

patient <- function() fhirbuild::build_mapping("Patient",
  fields = c(id = "id", gender = "gender", "identifier[0].value" = "big"))
patient_columns <- c(id = "id", gender = "gender", big = "big", at = "at")
header <- "id,big,gender,at"
row1 <- "demo-p1,9007199254740993,female,2026-01-02T00:00:00Z"
row2 <- "demo-p2,9007199254740994,male,2026-01-03T00:00:00.123456Z"
read_patients <- function(f, ...) {
  etl_preview_file(f, patient(), patient_columns, "at", dry_run = FALSE, ...)
}

observation <- function() fhirbuild::build_mapping("Observation",
  fields = c(id = "id", "valueQuantity.value" = "weight",
             "identifier[0].value" = "big", effectiveDateTime = "dt"),
  constants = list(status = "final", "code.text" = "synthetic"))
observation_columns <- c(id = "id", weight = "weight", big = "big", dt = "dt")
read_observations <- function(f, ...) {
  etl_preview_file(f, observation(), observation_columns, "dt", dry_run = FALSE, ...)
}
observation_sql <- function(weight = "72.00::DECIMAL(20,2)",
                            dt = "TIMESTAMPTZ '2026-01-02 01:00:00+01'") {
  paste0("SELECT 'demo-o1' AS id, ", weight,
         " AS weight, 9007199254740993::BIGINT AS big, ", dt, " AS dt")
}

test_that("a CSV file keeps exact text and reconciles on replay", {
  skip_without_file_reader()
  f <- csv_file(c(header, row1, row2))
  sha <- digest::digest(file = f, algo = "sha256")
  a <- read_patients(f, batch_size = 1L, max_rows = 2L, include_bundle = TRUE)
  expect_equal(a$manifest$resources, 2)
  expect_identical(a$manifest$file_source$source_sha256, sha)
  expect_identical(digest::digest(file = f, algo = "sha256"), sha)
  for (x in c("9007199254740993", "9007199254740994", "demo-p1", "demo-p2"))
    expect_match(a$bundle_json, x, fixed = TRUE)
  b <- read_patients(f, previous = a$manifest)
  expect_identical(b$reconciliation, "identical")

  g <- csv_file(c(header, row2, row1))
  d <- read_patients(g, previous = a$manifest)
  expect_identical(d$reconciliation, "source-changed")
  expect_identical(d$manifest$collection_sha256, a$manifest$collection_sha256)
  expect_error(etl_preview_file(g, patient(), c(id = "id", gender = "gender", big = "big"),
    dry_run = FALSE, previous = a$manifest), "explicit projection", class = "fhiretl_error")
})

test_that("rows that look like comments are never dropped", {
  skip_without_file_reader()
  m <- fhirbuild::build_mapping("Patient",
    fields = c(id = "id", "identifier[0].value" = "note"))
  f <- csv_file(c("note,id", "#1,demo-p1", "2,demo-p2", "#3 x,demo-p3"))
  a <- etl_preview_file(f, m, c(id = "id", note = "note"), dry_run = FALSE,
                        include_bundle = TRUE)
  expect_equal(a$manifest$resources, 3)
  expect_match(a$bundle_json, "#3 x", fixed = TRUE)
})

test_that("quoted values, CRLF, a BOM and swapped names are read exactly", {
  skip_without_file_reader()
  m <- fhirbuild::build_mapping("Patient",
    fields = c(id = "id", "identifier[0].value" = "code"))
  f <- local_file(".csv", environment())
  writeBin(c(as.raw(c(239, 187, 191)),
             charToRaw("code,id\r\ndemo-p1,\"a,\"\"b\"\"\"\r\ndemo-p2,NULL\r\n")), f)
  # The output names are the source names, exchanged.
  a <- etl_preview_file(f, m, c(id = "code", code = "id"), dry_run = FALSE,
                        include_bundle = TRUE)
  entries <- jsonlite::parse_json(a$bundle_json)$entry
  values <- vapply(entries, function(e) e$resource$identifier[[1]]$value, "")
  names(values) <- vapply(entries, function(e) e$resource$id, "")
  expect_identical(values[c("demo-p1", "demo-p2")],
                   c("demo-p1" = "a,\"b\"", "demo-p2" = "NULL"))
})

test_that("a header without rows gives an empty collection", {
  skip_without_file_reader()
  a <- read_patients(csv_file(header))
  expect_equal(a$manifest$resources, 0)
})

test_that("CSV input outside the contract is refused", {
  skip_without_file_reader()
  refused <- function(...) expect_error(..., class = "fhiretl_error")
  f <- csv_file(c(header, row1, row2))
  refused(read_patients(f, max_rows = 1L))
  refused(read_patients(f, byte_limits = c(field = 2, document = 100, batch = 100, total = 100)))
  refused(etl_preview_file(f, patient(), c(id = "absent"), dry_run = FALSE))
  refused(etl_preview_file(f, patient(), patient_columns, "at", dry_run = FALSE,
    expected_engine_shas = c(fhirbuild = strrep("0", 40))))
  bad <- list(
    duplicate_header = c("id,ID,gender,at", row1),
    quoted_header = c('"id",big,gender,at', row1),
    short_row = c(header, row1, "demo-p2,1,male"),
    long_row = c(header, row1, paste0(row2, ",extra")),
    open_quote = c(header, row1, 'demo-p2,"1,male,2026-01-02T00:00:00Z'),
    repeated_id = c(header, row1, row1),
    null = c(header, "demo-p1,,female,2026-01-02T00:00:00Z"),
    impossible_date = c(header, "demo-p1,1,female,2026-02-30T00:00:00Z"),
    not_utc = c(header, "demo-p1,1,female,2026-01-02T00:00:00+01:00"))
  for (n in names(bad))
    expect_error(read_patients(csv_file(bad[[n]])), class = "fhiretl_error", info = n)
})

test_that("invalid CSV bytes are reported as CSV and with their line", {
  skip_without_file_reader()
  for (byte in c(0, 255)) {
    f <- local_file(".csv", environment())
    writeBin(c(charToRaw(paste0(header, "\ndemo-p1,1")), as.raw(byte),
               charToRaw(",female,2026-01-02T00:00:00Z\n")), f)
    e <- expect_error(read_patients(f), "CSV requires UTF-8", class = "fhiretl_error")
    expect_equal(e$line, 2)
  }
})

test_that("a Parquet file keeps exact decimals, integers and UTC instants", {
  skip_without_file_reader()
  f <- parquet_file(paste(observation_sql(), "UNION ALL SELECT 'demo-o2',",
    "9007199254740993.01::DECIMAL(20,2), 2::BIGINT, TIMESTAMPTZ '2026-01-03 02:00:00+02'"))
  a <- read_observations(f, batch_size = 1L, include_bundle = TRUE)
  expect_equal(a$manifest$resources, 2)
  for (x in c("72.00", "9007199254740993.01", "9007199254740993",
              "2026-01-02T00:00:00.000000Z", "2026-01-03T00:00:00.000000Z"))
    expect_match(a$bundle_json, x, fixed = TRUE)
  expect_identical(read_observations(f, previous = a$manifest)$reconciliation, "identical")
  expect_error(etl_preview_file(f, observation(), observation_columns, dry_run = FALSE),
               "UTC timestamp explicitly", class = "fhiretl_error")
})

test_that("Parquet types without an exact text are refused", {
  skip_without_file_reader()
  bad <- list(double = observation_sql("72.5::DOUBLE"),
              null = observation_sql("NULL::DECIMAL(8,2)"),
              nested = observation_sql("[1,2]"),
              local_time = observation_sql(dt = "TIMESTAMP '2026-01-02 01:00:00'"))
  for (n in names(bad))
    expect_error(read_observations(parquet_file(bad[[n]])), class = "fhiretl_error", info = n)
  # A text file with the wrong extension.
  f <- local_file(".parquet", environment())
  writeLines(c(header, row1), f)
  expect_error(read_observations(f), class = "fhiretl_error")
})

test_that("the DuckDB connection reads the selected file only", {
  skip_without_file_reader()
  f <- normalizePath(csv_file(c(header, row1)), winslash = "/")
  other <- normalizePath(csv_file(c(header, row2)), winslash = "/")
  con <- fhiretl:::.file_connection(f)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  q <- "SELECT count(*) AS n FROM read_csv(?)"
  expect_equal(as.numeric(DBI::dbGetQuery(con, q, params = list(f))$n), 1)
  expect_error(DBI::dbGetQuery(con, q, params = list(other)))
  expect_error(DBI::dbExecute(con, "SET enable_external_access=true"))
  expect_error(DBI::dbExecute(con, paste0("COPY (SELECT 1) TO '", other, "'")))
})
