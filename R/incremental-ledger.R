# Experimental synthetic immutable event ledger. This is deliberately separate
# from etl_run() full-snapshot analytics and real CDC/clinical identity.
.inc_tables <- c(events = "_fhiretl_inc_events", heads = "_fhiretl_inc_heads",
                 quarantine = "_fhiretl_inc_quarantine", checkpoint = "_fhiretl_inc_checkpoint")
.inc_fields <- list(events = c("event_sha","key_sha","sequence","version_sha","previous_sha","content_sha","fingerprint"),
  heads = c("key_sha","event_sha","sequence","version_sha","content_sha","fingerprint"),
  quarantine = c("quarantine_sha","event_sha","key_sha","fingerprint","reason"),
  checkpoint = c("contract","state_sha"))
.inc_contract <- "synthetic-incremental-ledger-v1"
.inc_total_cap <- 1000L
.inc_hash <- function(x) digest::digest(enc2utf8(as.character(x)),algo="sha256",serialize=FALSE)
.inc_json <- function(x) as.character(jsonlite::toJSON(x,auto_unbox=TRUE, null="null",digits=NA, dataframe="rows"))
.inc_empty <- function(fields) as.data.frame(stats::setNames(rep(list(character()),length(fields)),fields),
                                            stringsAsFactors=FALSE)
.inc_conn <- function(con) {
  if (!inherits(con,"SQLiteConnection") || !DBI::dbIsValid(con) ||
      !identical(DBI::dbGetInfo(con)$dbname,":memory:"))
    .abort_etl("incremental","Only a dedicated in-memory synthetic RSQLite connection is supported.")
}
.inc_order <- function(tab) {
  if (!nrow(tab)) return(tab)
  tab <- tab[order(tab[[1L]],method="radix"),,drop=FALSE]
  rownames(tab) <- NULL
  tab
}
.inc_state_sha <- function(s) .inc_hash(.inc_json(list(contract=.inc_contract,
  events=.inc_order(s$events),heads=.inc_order(s$heads),quarantine=.inc_order(s$quarantine))))
.inc_empty_state <- function() lapply(.inc_fields[c("events","heads","quarantine")],.inc_empty)
.inc_sql_ident <- function(con, x) as.character(DBI::dbQuoteIdentifier(con,x))
.inc_reader <- function(con) {
  names_db <- tolower(DBI::dbListTables(con))
  found <- unname(.inc_tables) %in% names_db
  if (!any(found)) return(list(initialized=FALSE,state=.inc_empty_state()))
  if (!all(found)) .abort_etl("incremental","Reserved ledger tables are incomplete; refusing repair.")
  # No triggers, views or alternate schema accepted for the synthetic ledger.
  for (nm in names(.inc_tables)) {
    table <- .inc_tables[[nm]]
    info <- DBI::dbGetQuery(con,"SELECT type FROM sqlite_master WHERE lower(name)=?",params=list(table))
    trigger <- DBI::dbGetQuery(con,"SELECT COUNT(*) AS n FROM sqlite_master WHERE type='trigger' AND lower(tbl_name)=?",params=list(table))
    if (nrow(info)!=1L || !identical(info$type,"table") || trigger$n[[1L]]!=0)
      .abort_etl("incremental","Unexpected reserved ledger schema or trigger.")
    schema <- DBI::dbGetQuery(con,paste0("PRAGMA table_info(",.inc_sql_ident(con,table),")"))
    fields <- .inc_fields[[nm]]
    if (!identical(schema$name,fields) || !all(schema$type=="TEXT") ||
        !all(schema$notnull==1L) || !identical(as.integer(schema$pk),c(1L,rep(0L,length(fields)-1L))))
      .abort_etl("incremental","Reserved ledger schema is incompatible.")
  }
  state <- lapply(names(.inc_fields)[1:3],function(nm) {
    tab <- DBI::dbGetQuery(con,paste("SELECT * FROM",.inc_sql_ident(con,.inc_tables[[nm]]),"LIMIT",.inc_total_cap+1L))
    if (nrow(tab)>.inc_total_cap || !all(vapply(tab,is.character,logical(1))) || anyNA(tab) || anyDuplicated(tab[[1L]]))
      .abort_etl("incremental","Ledger exceeds bounds or contains incompatible metadata.")
    .inc_order(tab)
  })
  names(state) <- names(.inc_fields)[1:3]
  cp <- DBI::dbGetQuery(con,paste("SELECT * FROM",.inc_sql_ident(con,.inc_tables[["checkpoint"]]),"LIMIT 2"))
  if (nrow(cp)!=1L || !identical(cp$contract,.inc_contract) ||
      !identical(cp$state_sha,.inc_state_sha(state)))
    .abort_etl("incremental","Ledger/checkpoint integrity mismatch; refusing automatic repair.")
  list(initialized=TRUE,state=state)
}
.inc_initialize <- function(con) {
  for(nm in names(.inc_tables)) {
    fields <- .inc_fields[[nm]]
    decl <- paste0(vapply(fields,function(x) .inc_sql_ident(con,x),"")," TEXT NOT NULL")
    decl[[1L]] <- paste(decl[[1L]],"PRIMARY KEY")
    DBI::dbExecute(con,paste0("CREATE TABLE ",.inc_sql_ident(con,.inc_tables[[nm]])," (",paste(decl,collapse=","),")"))
  }
}
.inc_scalar <- function(x, re) is.character(x) && length(x)==1L && !is.na(x) &&
  validUTF8(x) && grepl(re,x,perl=TRUE)
.inc_event_input <- function(events,scope,max_events) {
  fields <- c("event_id","resource_id","sequence","version","previous_version","operation","payload")
  if (!.inc_scalar(scope,"^demo-[A-Za-z0-9._-]{1,48}\\z") ||
      !is.numeric(max_events)||length(max_events)!=1L||is.na(max_events)||!is.finite(max_events)||
      max_events!=floor(max_events)||max_events<1||max_events>100L ||
      !is.data.frame(events)||!identical(names(events),fields)||nrow(events)>max_events||
      !all(vapply(events,is.character,logical(1)))||anyNA(events))
    .abort_etl("incremental","Use exact bounded synthetic event columns, text values and demo source scope.")
  if (sum(nchar(events$payload,type="bytes"))>1024L*1024L)
    .abort_etl("incremental","Synthetic batch payload byte bound exceeded.")
  rows <- lapply(seq_len(nrow(events)),function(i){
    e <- as.list(events[i,,drop=FALSE])
    if (!.inc_scalar(e$event_id,"^evt-[A-Za-z0-9._-]{1,48}\\z")||
        !.inc_scalar(e$resource_id,"^demo-[A-Za-z0-9._-]{1,48}\\z")||
        !.inc_scalar(e$sequence,"^[1-9][0-9]{0,5}\\z")||
        !.inc_scalar(e$version,"^v-[A-Za-z0-9._-]{1,48}\\z")||
        !.inc_scalar(e$previous_version,"^(|v-[A-Za-z0-9._-]{1,48})\\z")||
        !e$operation %in% c("record","delete") ||
        !validUTF8(e$payload) || nchar(e$payload,type="bytes")>16384L)
      .abort_etl("incremental","Invalid bounded synthetic event identity, version, sequence or payload.")
    if (e$operation=="delete") {
      if (!identical(e$payload,"")) .abort_etl("incremental","Explicit delete event must not carry a resource payload.")
    } else {
      if (!startsWith(trimws(e$payload),"{")||(grepl("\r",e$payload,fixed=TRUE)||grepl("\n",e$payload,fixed=TRUE)))
        .abort_etl("incremental","Record payload must be one literal JSON resource object.")
      obj <- tryCatch(jsonlite::parse_json(e$payload,simplifyVector=FALSE),error=function(x)NULL)
      .assert_unique_json_members(obj,i,1L)
      # One minimal synthetic Patient shape only; never infer version, key,
      # clinical matching, reference or deletion semantics from payload.
      if (!is.list(obj)||!setequal(names(obj),c("resourceType","id","meta","active"))||
          !identical(obj[["resourceType",exact=TRUE]],"Patient")||
          !identical(obj[["id",exact=TRUE]],e$resource_id)||
          !is.list(obj[["meta",exact=TRUE]])||!identical(names(obj$meta),"versionId")||
          !identical(obj$meta[["versionId",exact=TRUE]],e$version)||
          !is.logical(obj$active)||length(obj$active)!=1L||is.na(obj$active))
        .abort_etl("incremental","Only exact minimal synthetic Patient id/meta.versionId/active record is supported.")
    }
    row <- list(event_sha=.inc_hash(.inc_json(list(scope=scope,event=e$event_id))),
      key_sha=.inc_hash(.inc_json(list(scope=scope,type="Patient",id=e$resource_id))),
      sequence=e$sequence,version_sha=.inc_hash(e$version),previous_sha=if(nzchar(e$previous_version)) .inc_hash(e$previous_version) else "",
      content_sha=.inc_hash(e$payload),operation=e$operation)
    row$fingerprint <- .inc_hash(.inc_json(row))
    as.data.frame(row,stringsAsFactors=FALSE)
  })
  if (!length(rows)) return(.inc_empty(c(.inc_fields$events,"operation")))
  do.call(rbind,rows)
}
.inc_plan <- function(s,input) {
  original <- s
  input <- input[!duplicated(input$fingerprint),,drop=FALSE]
  input <- input[order(input$key_sha,as.integer(input$sequence),input$fingerprint,method="radix"),,drop=FALSE]
  accepted <- list(); decisions <- list(); replay <- 0L; q_replay <- 0L
  pending <- rep(TRUE,nrow(input))
  reject <- function(i,reason) {
    e <- input[i,,drop=FALSE]
    q <- data.frame(quarantine_sha=.inc_hash(.inc_json(list(event=e$fingerprint,reason=reason))),
      event_sha=e$event_sha,key_sha=e$key_sha,fingerprint=e$fingerprint,reason=reason,stringsAsFactors=FALSE)
    if (!q$quarantine_sha %in% s$quarantine$quarantine_sha) s$quarantine <<- rbind(s$quarantine,q)
    decisions[[length(decisions)+1L]] <<- q
    pending[i] <<- FALSE
  }
  # A quarantined exact event cannot promote itself on retry. A distinct
  # reviewed replacement event can be supplied explicitly by the source.
  for(i in seq_len(nrow(input))) {
    e <- input[i,,drop=FALSE]
    old <- match(e$event_sha,s$events$event_sha)
    if (!is.na(old) && identical(e$fingerprint,s$events$fingerprint[[old]])) {
      replay <- replay+1L;pending[i] <- FALSE
    } else if (e$fingerprint %in% s$quarantine$fingerprint) {
      q_replay <- q_replay+1L;pending[i] <- FALSE
    }
  }
  # Compute all conflict flags on the same pending set. Overlapping groups
  # must not let a sibling escape after another group is rejected.
  keys <- list(input$event_sha,paste(input$key_sha,input$sequence,sep="|"),
               paste(input$key_sha,input$version_sha,sep="|"))
  reasons <- c("event_id_conflict","ambiguous_sequence","ambiguous_version")
  ix <- which(pending)
  flags <- rep("",nrow(input))
  for(k in seq_along(keys)) {
    conflict <- duplicated(keys[[k]][ix])|duplicated(keys[[k]][ix],fromLast=TRUE)
    hits <- ix[conflict]; hits <- hits[!nzchar(flags[hits])]
    flags[hits] <- reasons[[k]]
  }
  for(i in which(nzchar(flags))) reject(i,flags[[i]])
  for(i in which(pending)) {
    e <- input[i,,drop=FALSE]
    if (e$event_sha %in% s$events$event_sha) {reject(i,"event_id_conflict");next}
    if (e$operation=="delete") {reject(i,"delete_unsupported");next}
    seen <- s$events$key_sha==e$key_sha & s$events$version_sha==e$version_sha
    if (any(seen)) {reject(i,"version_reused");next}
    h <- match(e$key_sha,s$heads$key_sha)
    if (is.na(h)) {
      if (e$sequence!="1"||nzchar(e$previous_sha)) {reject(i,"missing_predecessor");next}
    } else {
      n <- as.integer(e$sequence); old <- as.integer(s$heads$sequence[[h]])
      if (n<=old) {reject(i,"stale_or_conflicting_sequence");next}
      if (n!=old+1L) {reject(i,"sequence_gap");next}
      if (!identical(e$previous_sha,s$heads$version_sha[[h]])) {reject(i,"predecessor_mismatch");next}
    }
    if (e$version_sha==e$previous_sha) {reject(i,"version_reused");next}
    event <- e[, .inc_fields$events,drop=FALSE]
    head <- e[, .inc_fields$heads,drop=FALSE]
    prior <- if(is.na(h)) NULL else s$heads[h,,drop=FALSE]
    s$events <- rbind(s$events,event)
    if (is.na(h)) s$heads <- rbind(s$heads,head) else s$heads[h,] <- head
    accepted[[length(accepted)+1L]] <- list(event=event,head=head,prior=prior)
  }
  if (any(vapply(s,nrow,integer(1))>.inc_total_cap))
    .abort_etl("incremental","Synthetic ledger capacity exceeded; refusing partial publication.")
  list(state=s,original=original,accepted=accepted,quarantine=if(length(decisions)) do.call(rbind,decisions) else .inc_empty(.inc_fields$quarantine),
       replay=replay,quarantine_replay=q_replay)
}
.inc_insert <- function(con, nm, row) {
  if (!nrow(row)) return(invisible(NULL))
  if (!isTRUE(as.numeric(DBI::dbAppendTable(con,.inc_tables[[nm]],row))==nrow(row)))
    .abort_etl("incremental","Ledger insert count mismatch.")
}
.inc_write_checkpoint <- function(con, state) {
  cp <- data.frame(contract=.inc_contract,state_sha=.inc_state_sha(state),stringsAsFactors=FALSE)
  DBI::dbExecute(con,paste("DELETE FROM",.inc_sql_ident(con,.inc_tables[["checkpoint"]])))
  .inc_insert(con,"checkpoint",cp)
}
.inc_write <- function(con,p,initialized) {
  if (!initialized) .inc_initialize(con)
  for (a in p$accepted) {
    .inc_insert(con,"events",a$event)
    if (is.null(a$prior)) .inc_insert(con,"heads",a$head) else {
      table <- .inc_sql_ident(con,.inc_tables[["heads"]])
      n <- DBI::dbExecute(con,paste0("UPDATE ",table," SET event_sha=?, sequence=?, version_sha=?, content_sha=?, fingerprint=? WHERE key_sha=? AND fingerprint=?"),
        params=as.list(c(unlist(a$head[.inc_fields$heads[-1L]],use.names=FALSE),a$prior$key_sha,a$prior$fingerprint)))
      if (!isTRUE(as.numeric(n)==1)) .abort_etl("incremental","Guarded revision update did not match predecessor.")
    }
  }
  qs <- p$state$quarantine[!p$state$quarantine$quarantine_sha %in% p$original$quarantine$quarantine_sha,,drop=FALSE]
  .inc_insert(con,"quarantine",qs)
  .inc_write_checkpoint(con,p$state)
  actual <- .inc_reader(con)
  if (!identical(.inc_state_sha(actual$state),.inc_state_sha(p$state)))
    .abort_etl("incremental","Ledger reconciliation failed before commit.")
}

# A narrow transaction boundary enables exact synthetic fault-injection tests.
.inc_commit <- function(con) DBI::dbCommit(con)

#' Read only the synthetic incremental ledger checkpoint
#' @export
etl_incremental_checkpoint <- function(con) {
  .inc_conn(con)
  .inc_checkpoint_impl(con)
}
.inc_checkpoint_impl <- function(con,owned_guard=NULL) {
  .safe(DBI::dbBegin(con),"incremental","Could not begin checkpoint read; use a connection with no active transaction.")
  on.exit(try(DBI::dbRollback(con),silent=TRUE),add=TRUE)
  if (!is.null(owned_guard)) owned_guard(con)
  r <- .safe(.inc_reader(con),"incremental","Could not verify synthetic ledger checkpoint.")
  list(contract=.inc_contract,initialized=r$initialized,checkpoint=.inc_state_sha(r$state),
       events=nrow(r$state$events),keys=nrow(r$state$heads),quarantined=nrow(r$state$quarantine))
}

#' Plan or explicitly publish a bounded synthetic incremental event ledger
#' @export
etl_incremental_events <- function(con,events,source_scope,dry_run=TRUE,
                                   expected_checkpoint=NULL,max_events=100L) {
  .inc_conn(con)
  .inc_events_impl(con,events,source_scope,dry_run,expected_checkpoint,max_events)
}
.inc_events_impl <- function(con,events,source_scope,dry_run,expected_checkpoint,max_events,owned_guard=NULL) {
  if (!is.logical(dry_run)||length(dry_run)!=1L||is.na(dry_run))
    .abort_etl("incremental","Select dry_run TRUE or FALSE.")
  input <- .inc_event_input(events,source_scope,max_events)
  if (!dry_run && !.inc_scalar(expected_checkpoint,"^[0-9a-f]{64}\\z"))
    .abort_etl("incremental","Commit requires the explicit dry-run checkpoint.")
  .safe(DBI::dbBegin(con),"incremental","Could not begin dedicated local transaction; use a connection with no active transaction.")
  committed <- FALSE
  on.exit(if(!committed) try(DBI::dbRollback(con),silent=TRUE),add=TRUE)
  if (!is.null(owned_guard)) owned_guard(con)
  r <- .safe(.inc_reader(con),"incremental","Could not verify existing ledger.")
  before <- .inc_state_sha(r$state)
  if (!is.null(expected_checkpoint)&&!identical(expected_checkpoint,before))
    .abort_etl("incremental","Checkpoint changed; inspect actual outcome and replan before retry.")
  p <- .inc_plan(r$state,input)
  after <- .inc_state_sha(p$state)
  result <- list(status=if(dry_run) "dry-run" else if(identical(before,after)) "unchanged" else "committed",
    contract=.inc_contract,checkpoint_before=before,checkpoint_after=after,
    input_events=nrow(events),unique_events=nrow(input[!duplicated(input$fingerprint),,drop=FALSE]),
    accepted=length(p$accepted),replayed=p$replay,quarantine_replayed=p$quarantine_replay,
    quarantined=nrow(p$quarantine),quarantine=p$quarantine,resource_payloads_stored=FALSE)
  if (dry_run) return(result)
  if (!identical(before,after)) .safe(.inc_write(con,p,r$initialized),"incremental","Synthetic ledger write failed before commit; rollback required.")
  # Never automatically retry commit or assert rollback when commit outcome
  # itself is unknown. Inspect checkpoint on a still-valid connection.
  tryCatch(.inc_commit(con),error=function(e)
    .abort_etl("incremental-outcome-unknown","Commit outcome unknown; do not retry automatically. Inspect the actual checkpoint."))
  committed <- TRUE
  result
}
