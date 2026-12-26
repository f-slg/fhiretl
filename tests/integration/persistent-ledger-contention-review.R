# Actual cross-process contention & read-only alias probe; only disposable synthetic fixtures.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_PERSISTENT_SYNTHETIC")=="1")
args <- commandArgs(TRUE); mode <- args[[1]]; directory <- args[[2]]; control <- args[[3]]
mk <- function(k,n) {
 v <- paste0("v-",n)
 data.frame(event_id=paste0("evt-",k,"-",n),resource_id=paste0("demo-",k),sequence=as.character(n),
 version=v,previous_version=if(n==1L)"" else paste0("v-",n-1L),operation="record",
 payload=as.character(jsonlite::toJSON(list(resourceType="Patient",id=paste0("demo-",k),
    meta=list(versionId=v),active=TRUE),auto_unbox=TRUE)),stringsAsFactors=FALSE)
}
cp <- function() etl_incremental_file_checkpoint(directory)
apply <- function(e) {
 p <- etl_incremental_file_events(directory,e,"demo-contention")
 etl_incremental_file_events(directory,e,"demo-contention",dry_run=FALSE,expected_checkpoint=p$checkpoint_before)
}
ns <- asNamespace("fhiretl")
internal <- function(n)get(n,ns,inherits=FALSE)
refuse <- function(expr,pattern) {
 err <- tryCatch(force(expr),error=identity)
 stopifnot(inherits(err,"fhiretl_error"),grepl(pattern,conditionMessage(err),ignore.case=TRUE))
}
initial <- file.path(control,"initial.rds")
if(mode=="init") {
 etl_incremental_file_create(directory)
 x <- do.call(rbind,lapply(1:10,function(k)rbind(mk(k,1L),mk(k,2L))))
 r <- apply(x)
 stopifnot(r$accepted==20L,cp()$events==20L,cp()$keys==10L)
 saveRDS(cp(),initial)
 cat("CONTENTION_INIT PASS 20 events, 10 scoped keys\n")
} else if(mode=="writer") {
 con <- internal(".inc_file_open")(directory)
 DBI::dbBegin(con)
 old <- internal(".inc_reader")(con)
 stopifnot(identical(internal(".inc_state_sha")(old$state),readRDS(initial)$checkpoint))
 x <- internal(".inc_event_input")(mk(1,3L),"demo-contention",100L)
 p <- internal(".inc_plan")(old$state,x)
 stopifnot(length(p$accepted)==1L)
 internal(".inc_write")(con,p,old$initialized)
 stopifnot(nrow(internal(".inc_reader")(con)$state$events)==21L)
 writeLines("writer-staged-21",file.path(control,"ready"))
 cat("CONTENTION_WRITER_HELD actual uncommitted event/head/checkpoint\n");flush.console()
 released <- FALSE
 for(i in seq_len(150L)) {
   if(file.exists(file.path(control,"release"))) {released<-TRUE;break}
   Sys.sleep(0.2)
 }
 if(!released) stop("coordinator did not release writer")
 DBI::dbCommit(con);DBI::dbDisconnect(con)
 stopifnot(cp()$events==21L)
 cat("CONTENTION_WRITER_COMMITTED 21\n")
} else if(mode=="contender") {
 old <- readRDS(initial)
 start <- proc.time()[["elapsed"]]
 e <- tryCatch(etl_incremental_file_events(directory,mk(2,3L),"demo-contention",
   dry_run=FALSE,expected_checkpoint=old$checkpoint),error=identity)
 elapsed <- proc.time()[["elapsed"]]-start
 stopifnot(inherits(e,"error"),elapsed<5)
 # Record only diagnostic class/phase, not raw DB error text.
 cat("CONTENTION_SECOND_REFUSED elapsed_s=",format(elapsed,digits=4),
   " fhiretl_error=",inherits(e,"fhiretl_error")," phase=",if(is.null(e$phase))"driver" else e$phase,"\n",sep="")
 visible <- tryCatch(cp(),error=identity)
 if(inherits(visible,"error")) {
   cat("CONTENTION_READ_DURING_WRITER blocked; verify after writer release\n")
 } else {
   stopifnot(identical(visible,old))
   cat("CONTENTION_READ_DURING_WRITER exact old checkpoint\n")
 }
} else if(mode=="after") {
 old <- readRDS(initial); now <- cp()
 stopifnot(now$events==21L,now$keys==10L,now$quarantined==0L,!identical(now$checkpoint,old$checkpoint))
 refuse(etl_incremental_file_events(directory,mk(2,3L),"demo-contention",dry_run=FALSE,
   expected_checkpoint=old$checkpoint),"Checkpoint changed")
 r <- apply(mk(2,3L))
 stopifnot(r$accepted==1L,cp()$events==22L,apply(mk(2,3L))$status=="unchanged")
 cat("CONTENTION_REOPEN PASS 21 after first commit; failed contender no partial change; stale plan refused, new plan commits22, replay unchanged\n")
} else if(mode=="alias") {
 original <- file.path(directory,"ledger.sqlite")
 alias_dir <- paste0(directory,"A")
 stopifnot(dir.create(alias_dir,mode="0700"),file.link(original,file.path(alias_dir,"ledger.sqlite")))
 alias <- file.path(alias_dir,"ledger.sqlite")
 stat <- function(p) system2("stat",c("--format=%d:%i:%h",shQuote(p)),stdout=TRUE)
 stat1 <- stat(original); stat2 <- stat(alias)
 stopifnot(identical(stat1,stat2),grepl(":2$",stat1),identical(Sys.readlink(alias),""))
 # No ledger publication is ever attempted via the alias. This is a public
 # checkpoint read (SQLite opens RW as implemented, but performs no event write).
 result <- tryCatch(etl_incremental_file_checkpoint(alias_dir),error=identity)
 if(inherits(result,"error")) {
   cat("HARDLINK_ALIAS_REFUSED phase=",if(is.null(result$phase))"driver" else result$phase,"\n",sep="")
 } else {
   stopifnot(identical(result,cp()))
   cat("HARDLINK_ALIAS_ACCEPTED actual link_count=2 and same checkpoint; path guard does not check hardlinks; no alias write\n")
 }
 unlink(alias);unlink(alias_dir,recursive=TRUE)
 stopifnot(grepl(":1$",stat(original)),cp()$events==22L)
} else if(mode=="tamper") {
 for(kind in c("head","foreign-table")) {
   d <- paste0(directory,if(kind=="head")"T" else "S")
   etl_incremental_file_create(d)
   e <- mk(1,1L);p <- etl_incremental_file_events(d,e,"demo-contention")
   etl_incremental_file_events(d,e,"demo-contention",dry_run=FALSE,expected_checkpoint=p$checkpoint_before)
   con <- DBI::dbConnect(RSQLite::SQLite(),file.path(d,"ledger.sqlite"))
   if(kind=="head") DBI::dbExecute(con,"UPDATE _fhiretl_inc_heads SET sequence='999'")
   else DBI::dbExecute(con,"CREATE TABLE unexpected_fixture (x TEXT)")
   DBI::dbDisconnect(con)
   refuse(etl_incremental_file_checkpoint(d),if(kind=="head")"integrity" else "Unexpected fixture database objects")
 }
 cat("ADVERSARIAL_TAMPER PASS same-shape head mutation with unchanged checkpoint and unexpected table refused\n")
} else stop("unknown mode")
