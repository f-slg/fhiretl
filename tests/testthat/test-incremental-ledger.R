mk_event <- function(k, seq, version=paste0("v-",seq), prev=if(seq==1) "" else paste0("v-",seq-1),
                     event=paste0("evt-",k,"-",seq), op="record", active=TRUE) {
  data.frame(event_id=event,resource_id=paste0("demo-",k),sequence=as.character(seq),
    version=version,previous_version=prev,operation=op,
    payload=if(op=="delete") "" else as.character(jsonlite::toJSON(list(resourceType="Patient",id=paste0("demo-",k),
      meta=list(versionId=version),active=active),auto_unbox=TRUE)),
    stringsAsFactors=FALSE)
}
inc_apply <- function(con,x,scope="demo-fixture") {
  p <- etl_incremental_events(con,x,scope)
  etl_incremental_events(con,x,scope,dry_run=FALSE,expected_checkpoint=p$checkpoint_before)
}

test_that("bounded 40 events, deterministic reorder, scoped identity and replay", {
  skip_if_not_installed("RSQLite")
  a <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  b <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit({DBI::dbDisconnect(a);DBI::dbDisconnect(b)},add=TRUE)
  x <- do.call(rbind,lapply(1:20,function(i)rbind(mk_event(i,1),mk_event(i,2,active=FALSE))))
  plan <- etl_incremental_events(a,x,"demo-fixture")
  expect_equal(plan$accepted,40L)
  expect_false(etl_incremental_checkpoint(a)$initialized)
  expect_length(DBI::dbListTables(a),0L)
  expect_error(etl_incremental_events(a,x,"demo-fixture",dry_run=FALSE),"explicit dry-run checkpoint")
  p <- inc_apply(a,x[nrow(x):1,])
  q <- inc_apply(b,x)
  expect_identical(p$checkpoint_after,q$checkpoint_after)
  expect_identical(p$checkpoint_after,plan$checkpoint_after)
  expect_identical(p$status,"committed")
  cp <- etl_incremental_checkpoint(a)
  expect_equal(cp$events,40L);expect_equal(cp$keys,20L);expect_equal(cp$quarantined,0L)
  replay <- inc_apply(a,rbind(x,x[1,]))
  expect_identical(replay$status,"unchanged")
  expect_equal(replay$replayed,40L);expect_equal(replay$unique_events,40L)
  expect_identical(etl_incremental_checkpoint(a),cp)
  expect_error(etl_incremental_events(a,x,"demo-fixture",dry_run=FALSE,expected_checkpoint=plan$checkpoint_before),"Checkpoint changed")
  # Same synthetic resource and event ids in another explicitly scoped source
  # do not merge. No clinical matching is implied.
  scoped <- inc_apply(a,x[1:2,],"demo-other")
  expect_equal(scoped$accepted,2L)
  expect_equal(etl_incremental_checkpoint(a)$keys,21L)
  expect_false(scoped$resource_payloads_stored)
  all_meta <- unlist(lapply(DBI::dbListTables(a),function(t)DBI::dbReadTable(a,t)),use.names=FALSE)
  expect_false(any(grepl("demo-|evt-|resourceType|Patient",all_meta)))
  cat("INCREMENTAL_SYNTHETIC_40 PASS deterministic reversed delivery, 40 replay, scope isolation\n")
})

test_that("stale/conflicting/ambiguous revisions and delete are deterministic quarantine", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  seed <- do.call(rbind,lapply(1:10,function(i)rbind(mk_event(i,1),mk_event(i,2))))
  inc_apply(con,seed)
  conflict <- mk_event(1,2,active=FALSE) # existing event id, different bytes
  stale <- mk_event(2,1,version="v-stale",event="evt-stale")
  gap <- mk_event(3,4,event="evt-gap")
  badprev <- mk_event(4,3,prev="v-wrong")
  delete <- mk_event(5,3,op="delete")
  reused <- mk_event(6,3,version="v-1")
  # Two explicit events claim the same successor sequence; neither wins.
  ambig1 <- mk_event(7,3,event="evt-ambig-a")
  ambig2 <- mk_event(7,3,event="evt-ambig-b",version="v-alt")
  # Overlapping groups: A/B same event id, B/C same resource sequence.
  a <- mk_event(8,3,event="evt-overlap")
  b <- mk_event(9,3,event="evt-overlap")
  c <- mk_event(9,3,event="evt-overlap-c",version="v-alt")
  bad <- rbind(conflict,stale,gap,badprev,delete,reused,ambig1,ambig2,a,b,c)
  q <- inc_apply(con,bad)
  expect_equal(q$accepted,0L);expect_equal(q$quarantined,11L)
  expect_setequal(q$quarantine$reason,c("event_id_conflict","stale_or_conflicting_sequence","sequence_gap",
    "predecessor_mismatch","delete_unsupported","version_reused","ambiguous_sequence"))
  expect_equal(etl_incremental_checkpoint(con)$events,20L)
  expect_equal(etl_incremental_checkpoint(con)$keys,10L)
  expect_false(any(grepl("demo-|evt-|Patient|resourceType",unlist(q$quarantine))))
  again <- inc_apply(con,bad[nrow(bad):1,])
  expect_identical(again$status,"unchanged")
  expect_equal(again$quarantine_replayed,11L)
  # Gap fills, but old quarantined exact event cannot silently promote itself.
  expect_equal(inc_apply(con,mk_event(3,3))$accepted,1L)
  expect_equal(inc_apply(con,gap)$quarantine_replayed,1L)
  expect_equal(inc_apply(con,mk_event(3,4,event="evt-reviewed-replacement"))$accepted,1L)
  # Missing events are not deletes; explicit delete remains quarantined.
  expect_equal(etl_incremental_checkpoint(con)$keys,10L)
  cat("INCREMENTAL_REFUSALS PASS stale, gap, explicit delete, ambiguity, version reuse, quarantine replay\n")
})

test_that("rollback after staging and unknown commit outcome do not duplicate", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  inc_apply(con,mk_event(1,1))
  cp <- etl_incremental_checkpoint(con)
  tabs <- DBI::dbListTables(con)
  before <- lapply(tabs,function(t) DBI::dbReadTable(con,t))
  e <- mk_event(1,2)
  plan <- etl_incremental_events(con,e,"demo-fixture")
  # Fault injection occurs after event/head stage but before checkpoint+commit.
  testthat::local_mocked_bindings(.inc_write_checkpoint=function(con,state)stop("synthetic-stage-fault"),.package="fhiretl")
  expect_error(etl_incremental_events(con,e,"demo-fixture",dry_run=FALSE,expected_checkpoint=plan$checkpoint_before),"write failed")
  expect_identical(etl_incremental_checkpoint(con),cp)
  expect_identical(lapply(tabs,function(t)DBI::dbReadTable(con,t)),before)
  cat("INCREMENTAL_ROLLBACK PASS prior event/head/checkpoint unchanged after partial stage\n")
})

test_that("unknown commit outcome is explicit and requires checkpoint reconciliation", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  e <- mk_event(1,1)
  p <- etl_incremental_events(con,e,"demo-fixture")
  testthat::local_mocked_bindings(.inc_commit=function(con){DBI::dbCommit(con);stop("synthetic-lost-ack")},.package="fhiretl")
  err <- tryCatch(etl_incremental_events(con,e,"demo-fixture",dry_run=FALSE,expected_checkpoint=p$checkpoint_before),error=identity)
  expect_s3_class(err,"fhiretl_error")
  expect_identical(err$phase,"incremental-outcome-unknown")
  actual <- etl_incremental_checkpoint(con)
  expect_identical(actual$checkpoint,p$checkpoint_after)
  expect_equal(actual$events,1L)
  expect_error(etl_incremental_events(con,e,"demo-fixture",dry_run=FALSE,expected_checkpoint=p$checkpoint_before),"Checkpoint changed")
  again <- etl_incremental_events(con,e,"demo-fixture")
  expect_equal(again$replayed,1L);expect_equal(again$accepted,0L)
  cat("INCREMENTAL_UNKNOWN_OUTCOME PASS read actual committed checkpoint, stale retry refused\n")
})

test_that("strict input, scope, connection and tamper gates preserve snapshot API", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  e <- mk_event(1,1)
  bad <- e;bad$payload <- '{"resourceType":"Patient","id":"demo-1","meta":{"versionId":"v-1","versionId":"v-2"},"active":true}'
  expect_error(etl_incremental_events(con,bad,"demo-fixture"),"Duplicate JSON")
  bad <- e;bad$payload <- '{"resourceType":"Bundle","id":"demo-1","meta":{"versionId":"v-1"},"active":true}'
  expect_error(etl_incremental_events(con,bad,"demo-fixture"),"minimal synthetic Patient")
  bad <- e;bad$payload <- '{"resourceType":"Patient","id":"demo-1","meta":{"versionId":"v-2"},"active":true}'
  expect_error(etl_incremental_events(con,bad,"demo-fixture"),"minimal synthetic Patient")
  bad <- e;bad$payload <- '{"resourceType":"Patient","id":"demo-1","meta":{"versionId":"v-1"},"active":true,"name":[]}'
  expect_error(etl_incremental_events(con,bad,"demo-fixture"),"minimal synthetic Patient")
  bad <- e;bad$version <- "";expect_error(etl_incremental_events(con,bad,"demo-fixture"),"Invalid bounded")
  bad <- e;bad$sequence <- "01";expect_error(etl_incremental_events(con,bad,"demo-fixture"),"Invalid bounded")
  expect_error(etl_incremental_events(con,e,"hospital"),"demo source scope")
  expect_error(etl_incremental_events(con,rbind(e,e),"demo-fixture",max_events=1L),"bounded")
  expect_length(DBI::dbListTables(con),0L)
  DBI::dbBegin(con)
  expect_error(etl_incremental_checkpoint(con),"no active transaction")
  DBI::dbRollback(con)
  file <- tempfile(fileext=".sqlite")
  other <- DBI::dbConnect(RSQLite::SQLite(),file)
  on.exit({DBI::dbDisconnect(other);unlink(file)},add=TRUE)
  expect_error(etl_incremental_events(other,e,"demo-fixture"),"in-memory")
  inc_apply(con,e)
  DBI::dbExecute(con,"UPDATE _fhiretl_inc_heads SET sequence='2'")
  expect_error(etl_incremental_checkpoint(con),"integrity mismatch")
  expect_error(etl_incremental_events(con,e,"demo-fixture"),"integrity mismatch")
  # Existing full snapshot API still separately operates on a fresh connection.
  snap <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  on.exit(DBI::dbDisconnect(snap),add=TRUE)
  files <- system.file("extdata","patients.ndjson",package="fhiretl")
  view <- system.file("extdata","patients-view.json",package="fhiretl")
  expect_identical(etl_run(files,view,snap,"patients")$status,"committed")
  expect_identical(etl_run(files,view,snap,"patients")$status,"unchanged")
  cat("INCREMENTAL_STRICT_BOUNDARIES PASS input, scope, connection, tamper and legacy snapshot\n")
})
