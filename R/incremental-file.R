# Persistent local synthetic prototype, explicitly separate from the original
# caller-owned in-memory API. Never open caller-selected arbitrary databases.
.inc_file_magic <- 1179208753L # ASCII FIL1
.inc_file_schema <- 1L
.inc_file_max_bytes <- 64L * 1024L * 1024L
# Linux fixture-only pathname metadata, not an opened-descriptor attestation.
# Fixed GNU stat (does not dereference links by default), fixed effective UID
# command and strictly scoped path regex; no caller-controlled shell/options.
.inc_file_command <- function(command,args) {
  if (!utils::file_test("-f",command)||file.access(command,mode=1L)!=0L)
    .abort_etl("incremental-file","Required Linux file metadata tool unavailable.")
  x <- tryCatch(suppressWarnings(system2(command,args,stdout=TRUE,stderr=FALSE)),
                error=function(e) character())
  if (length(x)!=1L||is.na(x)||!is.null(attr(x,"status")))
    .abort_etl("incremental-file","Could not establish exact Linux file metadata.")
  x
}
.inc_file_uid <- function() {
  uid <- .inc_file_command("/usr/bin/id","-u")
  if (!grepl("^[0-9]+\\z",uid,perl=TRUE))
    .abort_etl("incremental-file","Could not establish effective UID.")
  uid
}
.inc_file_stat <- function(path,uid,kind) {
  if (!.inc_scalar(path,"^/tmp/fhiretl-synthetic-ledger-[A-Za-z0-9]{8,40}(/ledger\\.sqlite(-journal)?)?\\z") ||
      !kind %in% c("directory","file"))
    .abort_etl("incremental-file","Internal fixture metadata path is outside contract.")
  line <- .inc_file_command("/usr/bin/stat",c("--format=%d:%i:%u:%h:%f","--",shQuote(path)))
  if (!grepl("^[0-9]+:[0-9]+:[0-9]+:[0-9]+:[0-9a-fA-F]+\\z",line,perl=TRUE))
    .abort_etl("incremental-file","Unrecognized Linux file metadata.")
  fields <- strsplit(line,":",fixed=TRUE)[[1L]]
  mode <- suppressWarnings(strtoi(fields[[5L]],base=16L))
  expected_type <- if(kind=="directory")16384L else 32768L
  if (is.na(mode)||bitwAnd(mode,61440L)!=expected_type||
      bitwAnd(mode,63L)!=0L||!identical(fields[[3L]],uid))
    .abort_etl("incremental-file","Fixture metadata requires expected file type, private permissions and effective UID ownership.")
  if (kind=="file"&&!identical(fields[[4L]],"1"))
    .abort_etl("incremental-file","Hard links are not permitted; fixture files must have link count one.")
  # Device/inode identifiers are strings; avoid precision loss in R doubles.
  list(device=fields[[1L]],inode=fields[[2L]],uid=fields[[3L]],links=fields[[4L]],mode=fields[[5L]])
}
.inc_file_compare <- function(before,after) {
  if (!identical(before$uid,after$uid)||!identical(before$directory,after$directory)||
      !identical(before$ledger,after$ledger)||
      (!is.null(before$journal)&&!is.null(after$journal)&&!identical(before$journal,after$journal)))
    .abort_etl("incremental-file","Fixture pathname metadata changed across open; refusing to proceed.")
  invisible(NULL)
}
.inc_file_scope <- function(directory, create=FALSE) {
  if (!identical(Sys.getenv("FHIRETL_PERSISTENT_SYNTHETIC"),"1") ||
      !identical(unname(Sys.info()[["sysname"]]),"Linux") ||
      !.inc_scalar(directory,"^/tmp/fhiretl-synthetic-ledger-[A-Za-z0-9]{8,40}\\z"))
    .abort_etl("incremental-file","Use explicit Linux synthetic opt-in and a dedicated /tmp ledger directory.")
  # Only two path components, no URI, traversal, symlink ancestry or arbitrary
  # external paths. The caller's private directory is the trust boundary.
  if (!identical(Sys.readlink("/tmp"),"") ||
      !identical(normalizePath("/tmp",mustWork=TRUE),"/tmp"))
    .abort_etl("incremental-file","Synthetic ledger temporary root is not canonical.")
  link <- Sys.readlink(directory)
  if (!is.na(link)&&nzchar(link))
    .abort_etl("incremental-file","Symbolic links are not permitted.")
  if (create) {
    if (file.exists(directory)||dir.exists(directory))
      .abort_etl("incremental-file","Refusing to overwrite an existing fixture directory.")
    if (!isTRUE(dir.create(directory,recursive=FALSE,mode="0700",showWarnings=FALSE)))
      .abort_etl("incremental-file","Could not exclusively create a new private fixture directory.")
  }
  if (!dir.exists(directory)||!identical(Sys.readlink(directory),""))
    .abort_etl("incremental-file","Fixture directory must be canonical and private.")
  .inc_file_stat(directory,.inc_file_uid(),"directory")
  if (!identical(normalizePath(directory,mustWork=TRUE),directory)||
      is.na(file.info(directory)$mode)||bitwAnd(as.integer(file.info(directory)$mode),63L)!=0L)
    .abort_etl("incremental-file","Fixture directory must be canonical and private.")
  path <- file.path(directory,"ledger.sqlite")
  .inc_file_paths(directory,path,create)
  path
}
.inc_file_paths <- function(directory,path,create=FALSE,expected=NULL) {
  uid <- .inc_file_uid()
  meta <- list(uid=uid,directory=.inc_file_stat(directory,uid,"directory"),ledger=NULL,journal=NULL)
  # Hot rollback journal may be present after interrupted writer; SQLite
  # handles it. WAL/shm files and all other directory objects are refused.
  allowed <- c("ledger.sqlite","ledger.sqlite-journal")
  entries <- list.files(directory,all.files=TRUE,no..=TRUE)
  if (any(!entries %in% allowed))
    .abort_etl("incremental-file","Unexpected fixture directory contents.")
  if (create && length(entries))
    .abort_etl("incremental-file","Refusing creation over existing fixture files.")
  for (entry in allowed) {
    p <- file.path(directory,entry)
    link <- Sys.readlink(p)
    if (!is.na(link)&&nzchar(link))
      .abort_etl("incremental-file","Symbolic links are not permitted.")
    if (file.exists(p)) {
      info <- file.info(p)
      if (!identical(link,"")||!utils::file_test("-f",p)||is.na(info$size)||
          info$size<0||info$size>.inc_file_max_bytes||
          is.na(info$mode)||bitwAnd(as.integer(info$mode),63L)!=0L)
        .abort_etl("incremental-file","Fixture file must be private, bounded and regular.")
      key <- if(entry=="ledger.sqlite")"ledger" else "journal"
      meta[[key]] <- .inc_file_stat(p,uid,"file")
    }
  }
  if (!create && (!file.exists(path)||file.info(path)$size<100||
      !identical(normalizePath(path,mustWork=TRUE),path)))
    .abort_etl("incremental-file","No existing owned fixture ledger found.")
  if (!is.null(expected)) .inc_file_compare(expected,meta)
  meta
}
.inc_file_pragma <- function(con,key) {
  # Internal constants only, never a caller-controlled SQL fragment.
  if (!key %in% c("application_id","user_version","journal_mode","quick_check"))
    .abort_etl("incremental-file","Unknown internal metadata query.")
  DBI::dbGetQuery(con,paste("PRAGMA",key))[[1L]]
}
.inc_file_owned <- function(con) {
  if (!identical(as.integer(.inc_file_pragma(con,"application_id")),.inc_file_magic)||
      !identical(as.integer(.inc_file_pragma(con,"user_version")),.inc_file_schema)||
      !identical(.inc_file_pragma(con,"journal_mode"),"delete"))
    .abort_etl("incremental-file","Fixture database ownership/version/journal contract mismatch.")
  objects <- DBI::dbGetQuery(con,"SELECT type,name,tbl_name,sql FROM sqlite_master")
  # Exactly four managed tables and their internal primary-key indexes.
  if (!setequal(objects$name[objects$type=="table"],unname(.inc_tables))||
      any(!objects$type %in% c("table","index"))||
      any(objects$type=="index" & (!startsWith(objects$name,"sqlite_autoindex_") |
        !objects$tbl_name %in% unname(.inc_tables) | !is.na(objects$sql))))
    .abort_etl("incremental-file","Unexpected fixture database objects.")
  if (!identical(.inc_file_pragma(con,"quick_check"),"ok"))
    .abort_etl("incremental-file","Fixture database integrity check failed.")
  r <- .inc_reader(con)
  if (!r$initialized) .abort_etl("incremental-file","Uninitialized fixture ledger.")
  invisible(NULL)
}
.inc_file_open <- function(directory) {
  path <- .inc_file_scope(directory)
  before <- .inc_file_paths(directory,path)
  con <- .safe(DBI::dbConnect(RSQLite::SQLite(),dbname=path,flags=RSQLite::SQLITE_RW,
                              loadable.extensions=FALSE),
               "incremental-file","Could not open existing fixture ledger without creation.")
  ok <- FALSE
  on.exit(if(!ok)try(DBI::dbDisconnect(con),silent=TRUE),add=TRUE)
  # No automatic busy retry. No WAL, external databases, loadable extensions
  # or arbitrary SQL is exposed through the user API.
  DBI::dbExecute(con,"PRAGMA busy_timeout=0")
  DBI::dbExecute(con,"PRAGMA synchronous=FULL")
  DBI::dbExecute(con,"PRAGMA trusted_schema=OFF")
  .inc_file_paths(directory,path,expected=before)
  .safe(.inc_file_owned(con),"incremental-file","Owned fixture schema/integrity verification failed.")
  ok <- TRUE
  con
}

#' Explicitly create a new private synthetic local SQLite fixture ledger
#' @export
etl_incremental_file_create <- function(directory) {
  path <- .inc_file_scope(directory,create=TRUE)
  before <- .inc_file_paths(directory,path,create=TRUE)
  # Private, newly created directory; no overwrite or pre-existing objects.
  con <- .safe(DBI::dbConnect(RSQLite::SQLite(),dbname=path,flags=RSQLite::SQLITE_RWC,
                              loadable.extensions=FALSE),
               "incremental-file","Could not create new fixture ledger.")
  committed <- FALSE
  on.exit({if(!committed)try(DBI::dbRollback(con),silent=TRUE);try(DBI::dbDisconnect(con),silent=TRUE)},add=TRUE)
  if (!isTRUE(Sys.chmod(path,mode="0600")))
    .abort_etl("incremental-file","Could not restrict fixture file permissions.")
  if (!identical(before$directory,.inc_file_stat(directory,before$uid,"directory")))
    .abort_etl("incremental-file","Fixture directory metadata changed during creation.")
  before$ledger <- .inc_file_stat(path,before$uid,"file")
  DBI::dbExecute(con,"PRAGMA busy_timeout=0")
  stopifnot(identical(DBI::dbGetQuery(con,"PRAGMA journal_mode=DELETE")[[1L]],"delete"))
  DBI::dbExecute(con,"PRAGMA synchronous=FULL")
  DBI::dbExecute(con,"PRAGMA trusted_schema=OFF")
  .safe(DBI::dbBegin(con),"incremental-file","Could not begin fixture initialization.")
  DBI::dbExecute(con,paste("PRAGMA application_id =",.inc_file_magic))
  DBI::dbExecute(con,paste("PRAGMA user_version =",.inc_file_schema))
  .inc_initialize(con)
  .inc_write_checkpoint(con,.inc_empty_state())
  tryCatch(DBI::dbCommit(con),error=function(e)
    .abort_etl("incremental-outcome-unknown","Fixture initialization outcome unknown; do not overwrite or auto-retry. Inspect owned checkpoint."))
  committed <- TRUE
  .inc_file_paths(directory,path,expected=before)
  .inc_file_owned(con)
  .inc_checkpoint_impl(con,owned_guard=.inc_file_owned)
}

#' Inspect a persistent synthetic fixture ledger after reopening
#' @export
etl_incremental_file_checkpoint <- function(directory) {
  con <- .inc_file_open(directory)
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  .inc_checkpoint_impl(con,owned_guard=.inc_file_owned)
}

#' Plan or commit explicit synthetic metadata revision events to an owned fixture
#' @export
etl_incremental_file_events <- function(directory,events,source_scope,dry_run=TRUE,
                                        expected_checkpoint=NULL,max_events=100L) {
  con <- .inc_file_open(directory)
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  .inc_events_impl(con,events,source_scope,dry_run,expected_checkpoint,max_events,owned_guard=.inc_file_owned)
}
