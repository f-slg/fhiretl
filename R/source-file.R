# Explicit single-file offline source. Never accept arbitrary SQL, paths with
# remote/glob syntax, connection objects, or write destinations.
.file_source_path <- function(path, max_file_bytes) {
  if (!.db_limit(max_file_bytes) || max_file_bytes > 64 * 1024^2)
    .abort_etl("file", "Use a positive physical file byte limit at most 64 MiB.")
  # Control characters include real line breaks. Do not test for a literal
  # backslash followed by n or r: Windows paths such as C:/Users/runneradmin
  # contain them when written with backslashes.
  unsafe <- function(x) any(vapply(c("*","?","[","]","{","}"), function(y)
    grepl(y,x,fixed=TRUE),logical(1))) || grepl("[[:cntrl:]]",x) ||
    grepl("^[[:alpha:]][[:alnum:]+.-]*:",x) && !grepl("^[A-Za-z]:/",gsub(intToUtf8(92),"/",x,fixed=TRUE)) ||
    startsWith(x,"//") || startsWith(x,"\\\\")
  if (!is.character(path) || length(path)!=1L || is.na(path) || !nzchar(path) ||
      unsafe(path) || !grepl("\\.(csv|parquet)$",path,ignore.case=TRUE) ||
      !file.exists(path) || !utils::file_test("-f",path))
    .abort_etl("file","Supply one existing local CSV or Parquet regular file without URL/glob syntax.")
  local <- .safe(normalizePath(path,winslash="/",mustWork=TRUE),"file","Could not resolve local file.")
  if (unsafe(local) || !grepl("\\.(csv|parquet)$",local,ignore.case=TRUE) ||
      !identical(tolower(tools::file_ext(path)),tolower(tools::file_ext(local))))
    .abort_etl("file","Resolved local file path or format is outside the contract.")
  size <- file.info(local)$size
  if (length(size)!=1L || is.na(size) || size<=0 || size>max_file_bytes)
    .abort_etl("file","Physical source file byte limit exceeded or file is empty.")
  list(path=local,format=tolower(tools::file_ext(local)),bytes=as.double(size))
}

.file_columns <- function(x) {
  is.character(x) && length(x)>0L && length(x)<=128L && !anyNA(x) &&
    !anyDuplicated(tolower(x)) && all(grepl("^[A-Za-z_][A-Za-z0-9_]{0,62}$",x))
}

.file_header <- function(path) {
  header <- NULL
  # The byte scanner is shared with NDJSON; report its refusals as CSV ones.
  tryCatch(.scan_ndjson(path,function(txt,line) {
    if (line==1) header <<- sub("\\r$","",txt)
  },file_index=1L,max_line_bytes=1024L*1024L),
    warning=function(w) .abort_etl("file","CSV bytes could not be read without warnings."),
    error=function(e) .abort_etl("file",
      "CSV requires UTF-8 text without NUL bytes and physical lines of at most 1 MiB.",
      line=if (inherits(e,"fhiretl_error")) e$line))
  if (is.null(header) || !grepl("^[A-Za-z_][A-Za-z0-9_]{0,62}(,[A-Za-z_][A-Za-z0-9_]{0,62})*$",header))
    .abort_etl("file","CSV requires a simple unquoted comma-separated ASCII header.")
  columns <- strsplit(header,",",fixed=TRUE)[[1L]]
  if (!.file_columns(columns)) .abort_etl("file","CSV column names are duplicated or unsupported.")
  columns
}

.file_connection <- function(path) {
  if (!requireNamespace("duckdb",quietly=TRUE) ||
      !identical(as.character(utils::packageVersion("duckdb")),"2.0.1"))
    .abort_etl("file","Install the verified optional DuckDB 2.0.1 driver.")
  con <- .safe(DBI::dbConnect(duckdb::duckdb(shared_home=FALSE,
    config=list(autoinstall_known_extensions="false",autoload_known_extensions="false",
      allow_community_extensions="false",temp_directory="",memory_limit="128MB",threads="1")),
    dbdir=":memory:"),"file","Could not open private DuckDB file reader.")
  ready <- FALSE
  on.exit(if (!ready) try(DBI::dbDisconnect(con,shutdown=TRUE),silent=TRUE),add=TRUE)
  .safe({
    DBI::dbExecute(con,"SET allowed_paths = [ ? ]",params=list(path))
    DBI::dbExecute(con,"SET enable_external_access=false")
    DBI::dbExecute(con,"SET lock_configuration=true")
    settings <- DBI::dbGetQuery(con,paste0("SELECT current_setting('allowed_paths') AS paths, ",
      "current_setting('enable_external_access') AS external_access, ",
      "current_setting('lock_configuration') AS locked"))
    if (!identical(as.character(settings$paths[[1L]]),path) ||
        !identical(settings$external_access,FALSE) || !identical(settings$locked,TRUE))
      .abort_etl("file","Could not verify single-file locked DuckDB access.")
  },"file","Could not restrict DuckDB to the bound local file.")
  ready <- TRUE
  con
}

.file_schema <- function(con, path, format) {
  if (format=="csv") {
    columns <- .file_header(path)
    # Nothing is sniffed: automatic detection may take rows that start with
    # '#' as comments and drop them without any error.
    from <- paste0("read_csv(?, auto_detect=false, columns={",
      paste0("'",columns,"': 'VARCHAR'",collapse=", "),"}, header=true, ",
      "delim=',', quote='\"', escape='\"', comment='', strict_mode=true, ignore_errors=false, null_padding=false, ",
      "compression='none', skip=0)")
  } else {
    from <- "read_parquet(?)"
    meta <- .safe(DBI::dbGetQuery(con,
      "SELECT name,type,num_children,converted_type,logical_type FROM parquet_schema(?) LIMIT 130",
      params=list(path)),"file","Could not interpret local Parquet metadata.")
    if (nrow(meta)<2L || nrow(meta)>129L || is.na(meta$num_children[[1L]]) ||
        meta$num_children[[1L]]!=nrow(meta)-1L ||
        any(!is.na(meta$num_children[-1L]) & meta$num_children[-1L]>0L) ||
        anyNA(meta$type[-1L]))
      .abort_etl("file","Parquet requires one flat scalar schema of at most 128 columns.")
    columns <- meta$name[-1L]
    if (!.file_columns(columns)) .abort_etl("file","Parquet column names are duplicated or unsupported.")
  }
  desc <- .safe(DBI::dbGetQuery(con,paste0("DESCRIBE SELECT * FROM ",from),params=list(path)),
    "file","Could not verify source column schema.")
  types <- desc$column_type
  if (!identical(desc$column_name,columns) || anyNA(types) ||
      !all(types %in% c("VARCHAR","BOOLEAN","DATE","BIGINT","UBIGINT","HUGEINT","UHUGEINT",
        "INTEGER","UINTEGER","SMALLINT","USMALLINT","TINYINT","UTINYINT","TIMESTAMP WITH TIME ZONE") |
        grepl("^DECIMAL\\([0-9]+,[0-9]+\\)$",types)))
    .abort_etl("file","File schema changed or contains unsupported/non-exact source types.")
  if (format=="parquet" && any(types=="TIMESTAMP WITH TIME ZONE")) {
    t <- which(types=="TIMESTAMP WITH TIME ZONE")+1L
    if (anyNA(meta$converted_type[t]) || anyNA(meta$logical_type[t]) ||
        !all(meta$converted_type[t] %in% c("TIMESTAMP_MICROS","TIMESTAMP_MILLIS")) ||
        !all(grepl("isAdjustedToUTC=1",meta$logical_type[t],fixed=TRUE)) ||
        !all(grepl("NANOS=<null>",meta$logical_type[t],fixed=TRUE)))
      .abort_etl("file","Parquet UTC timestamps require verified millisecond/microsecond logical metadata.")
  }
  list(from=from,types=stats::setNames(types,columns))
}

#' Preview offline R4 construction from one local CSV or Parquet file
#' @export
etl_preview_file <- function(path,mapping,projection,utc_columns=character(),
  max_file_bytes=16L*1024L*1024L,batch_size=1000L,max_rows=10000L,
  byte_limits=.preview_byte_defaults(),expected_engine_shas=NULL,
  dry_run=TRUE,previous=NULL,include_bundle=FALSE) {
  file <- .file_source_path(path,max_file_bytes)
  if (!.file_columns(projection) || !.file_columns(names(projection)) ||
      !is.character(utc_columns) || anyNA(utc_columns) || anyDuplicated(utc_columns) ||
      !all(utc_columns %in% names(projection)))
    .abort_etl("file","Use an explicit unique output-to-source column projection and UTC output subset.")
  if (!.db_limit(batch_size) || !.db_limit(max_rows) || max_rows>100000L ||
      !is.logical(dry_run) || length(dry_run)!=1L || is.na(dry_run) ||
      !is.logical(include_bundle) || length(include_bundle)!=1L || is.na(include_bundle))
    .abort_etl("file","Use valid batch/row bounds (at most 100000 rows) and explicit preview mode.")
  limits <- .preview_limits(byte_limits)
  expected <- .preview_expected_shas(expected_engine_shas)
  projection_hash <- .preview_sha(as.character(jsonlite::toJSON(
    list(projection=as.list(projection),utc_columns=as.list(utc_columns)),auto_unbox=TRUE)))
  plan <- list(status="dry-run",format=file$format,physical_bytes=file$bytes,
    max_file_bytes=max_file_bytes,projection_sha256=projection_hash,
    batch_size=batch_size,max_rows=max_rows,byte_limits=limits,target_fhir_version="4.0.1",
    expected_engine_shas=expected)
  if (dry_run) return(plan)
  .preview_handshake(expected)
  if (!is.null(previous)) {
    old <- if (is.list(previous)) previous[["file_source",exact=TRUE]] else NULL
    if (!is.list(old) || !identical(old[["contract"]],"fhiretl-local-file-v1") ||
        !identical(old[["format"]],file$format) ||
        !identical(old[["projection_sha256"]],projection_hash))
      .abort_etl("file","Previous manifest differs in file format or explicit projection.")
  }
  before <- .identities(file$path)
  con <- .file_connection(file$path)
  on.exit(try(DBI::dbDisconnect(con,shutdown=TRUE),silent=TRUE),add=TRUE)
  schema <- .file_schema(con,file$path,file$format)
  if (!all(unname(projection) %in% names(schema$types)))
    .abort_etl("file","A projected source column is missing.")
  source_types <- unname(schema$types[projection])
  utc <- names(projection) %in% utc_columns
  if (file$format=="parquet" && !identical(utc,source_types=="TIMESTAMP WITH TIME ZONE"))
    .abort_etl("file","Declare every projected Parquet UTC timestamp explicitly; naive timestamps are unsupported.")
  quoted <- as.character(DBI::dbQuoteIdentifier(con,unname(projection)))
  aliases <- as.character(DBI::dbQuoteIdentifier(con,names(projection)))
  expressions <- paste0("CAST(",quoted," AS VARCHAR)")
  for (i in seq_along(expressions)) {
    q <- quoted[[i]]
    if (utc[[i]] && file$format=="parquet")
      expressions[[i]] <- paste0("strftime(make_timestamp(epoch_us(",q,")),'%Y-%m-%dT%H:%M:%S.%fZ')")
    if (utc[[i]] && file$format=="csv")
      expressions[[i]] <- paste0("CASE WHEN regexp_full_match(",q,
        ",'[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?Z') ",
        "AND try_cast(",q," AS TIMESTAMPTZ) IS NOT NULL THEN ",q,
        " ELSE error('Invalid explicit UTC timestamp') END")
    expressions[[i]] <- paste0("CASE WHEN ",q," IS NULL THEN error('Null projected source field') ELSE ",
      expressions[[i]]," END AS ",aliases[[i]])
  }
  query <- paste0("SELECT ",paste(expressions,collapse=", ")," FROM ",schema$from,
    " ORDER BY ",paste(aliases,collapse=", "))
  out <- etl_preview_fhir(con,query,mapping,params=list(file$path),batch_size=batch_size,
    max_rows=max_rows,dry_run=FALSE,previous=previous,include_bundle=include_bundle,
    byte_limits=limits,expected_engine_shas=expected)
  if (!identical(before,.identities(file$path)))
    .abort_etl("file","Local source file changed during preview.")
  out$manifest$file_source <- list(contract="fhiretl-local-file-v1",format=file$format,
    physical_bytes=file$bytes,source_sha256=before[[1L]],projection_sha256=projection_hash,
    duckdb_version=as.character(utils::packageVersion("duckdb")))
  if (!is.null(previous) && identical(out$reconciliation,"identical") &&
      !identical(previous$file_source$source_sha256,before[[1L]]))
    out$reconciliation <- "source-changed"
  out
}
