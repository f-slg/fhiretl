# Multi-process synthetic fixture test; no production/clinical data.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_PERSISTENT_SYNTHETIC")=="1")
a <- commandArgs(TRUE); mode <- a[[1]]; directory <- a[[2]]; control <- a[[3]]
mk <- function(k,n,version=paste0("v-",n),prev=if(n==1L)"" else paste0("v-",n-1L),
               event=paste0("evt-",k,"-",n),op="record",active=TRUE) {
  data.frame(event_id=event,resource_id=paste0("demo-",k),sequence=as.character(n),
    version=version,previous_version=prev,operation=op,
    payload=if(op=="delete") "" else as.character(jsonlite::toJSON(list(resourceType="Patient",
      id=paste0("demo-",k),meta=list(versionId=version),active=active),auto_unbox=TRUE)),stringsAsFactors=FALSE)
}
events <- do.call(rbind,lapply(1:20,function(i)rbind(mk(i,1L),mk(i,2L,active=FALSE))))
apply <- function(x,scope="demo-file") {
 p <- etl_incremental_file_events(directory,x,scope)
 etl_incremental_file_events(directory,x,scope,dry_run=FALSE,expected_checkpoint=p$checkpoint_before)
}
cp <- function() etl_incremental_file_checkpoint(directory)
refuse <- function(expr,pattern) {
 err <- tryCatch(force(expr),error=identity)
 stopifnot(inherits(err,"fhiretl_error"),grepl(pattern,conditionMessage(err),ignore.case=TRUE))
}
savecp <- function(n) saveRDS(cp(),file.path(control,n))
getcp <- function(n) readRDS(file.path(control,n))
ns <- asNamespace("fhiretl")
internal <- function(n)get(n,ns,inherits=FALSE)
if (mode=="create") {
  empty <- etl_incremental_file_create(directory)
  stopifnot(empty$initialized,empty$events==0L,empty$keys==0L)
  refuse(etl_incremental_file_create(directory),"overwrite")
  first <- apply(events[nrow(events):1L,])
  stopifnot(first$status=="committed",first$accepted==40L,cp()$events==40L,cp()$keys==20L)
  savecp("initial.rds")
  cat("PERSISTENT_CREATE_40 PASS 40 events, 20 distinct scoped keys\n")
} else if (mode=="reopen") {
  stopifnot(identical(cp(),getcp("initial.rds")))
  replay <- apply(events)
  stopifnot(replay$status=="unchanged",replay$replayed==40L,identical(cp(),getcp("initial.rds")))
  bad <- rbind(mk(1,2L,active=TRUE),mk(2,1L,version="v-old",event="evt-stale"),
    mk(3,4L,event="evt-gap"),mk(4,3L,op="delete"))
  q <- apply(bad)
  stopifnot(q$quarantined==4L,q$accepted==0L,setequal(q$quarantine$reason,
    c("event_id_conflict","stale_or_conflicting_sequence","sequence_gap","delete_unsupported")),
    cp()$events==40L,cp()$keys==20L,cp()$quarantined==4L)
  rr <- apply(bad[4:1,]);stopifnot(rr$status=="unchanged",rr$quarantine_replayed==4L)
  savecp("before-crash.rds")
  con <- internal(".inc_file_open")(directory)
  tabs <- DBI::dbListTables(con)
  vals <- unlist(lapply(tabs,function(t)DBI::dbReadTable(con,t)),use.names=FALSE)
  stopifnot(!any(grepl("demo-|evt-|Patient|resourceType",vals)))
  DBI::dbDisconnect(con)
  cat("PERSISTENT_REOPEN PASS exact prior checkpoint, 40 replay, 4 conflict/stale/gap/delete quarantine, no raw payload\n")
} else if (mode=="interrupt") {
  # Actual separate process holds a real transaction after event/head and
  # checkpoint staging, signals test coordinator, then is killed before COMMIT.
  con <- internal(".inc_file_open")(directory)
  DBI::dbBegin(con)
  old <- internal(".inc_reader")(con)
  stopifnot(identical(internal(".inc_state_sha")(old$state),getcp("before-crash.rds")$checkpoint))
  x <- internal(".inc_event_input")(mk(1,3L),"demo-file",100L)
  p <- internal(".inc_plan")(old$state,x)
  stopifnot(length(p$accepted)==1L)
  internal(".inc_write")(con,p,old$initialized)
  staged <- internal(".inc_reader")(con)
  stopifnot(nrow(staged$state$events)==41L,
    !identical(internal(".inc_state_sha")(staged$state),getcp("before-crash.rds")$checkpoint))
  writeLines("staged-41-before-commit",file.path(control,"ready"))
  cat("PERSISTENT_STAGED_BEFORE_COMMIT 41 rows in uncommitted transaction\n")
  flush.console();Sys.sleep(120)
  stop("coordinator did not interrupt before commit")
} else if (mode=="recover") {
  current <- cp()
  stopifnot(identical(current,getcp("before-crash.rds")),current$events==40L)
  p <- apply(mk(1,3L))
  stopifnot(p$status=="committed",p$accepted==1L,cp()$events==41L)
  savecp("before-lost.rds")
  cat("PERSISTENT_KILL_RECOVERY PASS actual reopened pre-COMMIT state preserved; safe new plan publishes revision\n")
} else if (mode=="lost-ack") {
  prior <- getcp("before-lost.rds")
  p <- etl_incremental_file_events(directory,mk(1,4L),"demo-file")
  stopifnot(identical(prior$checkpoint,p$checkpoint_before))
  result <- etl_incremental_file_events(directory,mk(1,4L),"demo-file",dry_run=FALSE,expected_checkpoint=p$checkpoint_before)
  stopifnot(result$status=="committed",result$accepted==1L)
  # Actual local transaction has committed and connection closed, response lost
  # to coordinator; no receipt printed. Nonzero process status simulates loss.
  quit(save="no",status=88L,runLast=FALSE)
} else if (mode=="reconcile") {
  before <- getcp("before-lost.rds")
  now <- cp()
  stopifnot(now$events==42L,now$keys==20L,now$quarantined==4L,!identical(now$checkpoint,before$checkpoint))
  refuse(etl_incremental_file_events(directory,mk(1,4L),"demo-file",dry_run=FALSE,expected_checkpoint=before$checkpoint),"Checkpoint changed")
  p <- apply(mk(1,4L))
  stopifnot(p$status=="unchanged",p$replayed==1L,identical(cp(),now))
  cat("PERSISTENT_LOST_ACK_RECONCILED PASS actual durable checkpoint, stale retry refused, exact replay unchanged\n")
} else if (mode=="guards") {
  # Each tamper case owns its own freshly created synthetic directory.
  for (kind in c("magic","schema","content","symlink-file","symlink-directory","unexpected-file")) {
    dir <- paste0(directory,match(kind,c("magic","schema","content","symlink-file","symlink-directory","unexpected-file")))
    if (kind=="symlink-directory") {
      stopifnot(file.symlink(directory,dir))
      refuse(etl_incremental_file_checkpoint(dir),"Symbolic")
      unlink(dir)
      next
    }
    etl_incremental_file_create(dir)
    if (kind=="symlink-file") {
      p <- file.path(dir,"ledger.sqlite")
      stopifnot(file.rename(p,file.path(control,"symlink-target.sqlite")),file.symlink(file.path(control,"symlink-target.sqlite"),p))
      refuse(etl_incremental_file_checkpoint(dir),"Symbolic")
    } else if (kind=="unexpected-file") {
      writeLines("synthetic",file.path(dir,"extra"))
      refuse(etl_incremental_file_checkpoint(dir),"Unexpected fixture directory")
    } else {
      con <- DBI::dbConnect(RSQLite::SQLite(),file.path(dir,"ledger.sqlite"))
      if (kind=="magic") DBI::dbExecute(con,"PRAGMA application_id=0")
      else if (kind=="schema") DBI::dbExecute(con,"ALTER TABLE _fhiretl_inc_heads ADD COLUMN unexpected TEXT")
      else DBI::dbExecute(con,"UPDATE _fhiretl_inc_checkpoint SET state_sha='changed'")
      DBI::dbDisconnect(con)
      refuse(etl_incremental_file_checkpoint(dir),switch(kind,magic="ownership",schema="schema",content="integrity"))
    }
  }
  refuse(etl_incremental_file_create("/tmp/../tmp/fhiretl-synthetic-ledger-123456789"),"dedicated")
  refuse(etl_incremental_file_checkpoint("https://example.invalid/ledger.sqlite"),"dedicated")
  Sys.unsetenv("FHIRETL_PERSISTENT_SYNTHETIC")
  refuse(etl_incremental_file_checkpoint(directory),"opt-in")
  cat("PERSISTENT_GUARDS PASS ownership magic/schema/checkpoint, links, unexpected files, traversal/URL and opt-in\n")
} else stop("unknown mode")
