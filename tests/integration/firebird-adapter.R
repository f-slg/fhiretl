library(fhiretl)
stopifnot(Sys.getenv("GITHUB_ACTIONS")=="true",Sys.getenv("FHIRETL_FIREBIRD_LOCAL_FIXTURE")=="1")
pins <- c(fhirviews=Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),fhirbuild=Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
for (p in names(pins)) stopifnot(identical(packageDescription(p)[["RemoteSha"]],pins[[p]]))
stopifnot(identical(packageDescription("fhircore")[["RemoteSha"]],Sys.getenv("FHIRETL_EXPECT_FHIRCORE_SHA")))
jar <- Sys.getenv("JAYBIRD_JAR")
stopifnot(identical(digest::digest(file=jar,algo="sha256"),"c0186747e4d56c6083095b722a6da2ae513735c9e6f53c17e48a42f4c4a12158"))
drv <- RJDBC::JDBC("org.firebirdsql.jdbc.FBDriver",classPath=jar,identifier.quote='"')
con <- DBI::dbConnect(drv,"jdbc:firebirdsql://127.0.0.1:13050//var/lib/firebird/data/fixture.fdb","FIXTURE_READER","synthetic-reader-only")
tryCatch({
 jc <- methods::slot(con,"jc")
 rJava::.jcall(jc,"V","setReadOnly",TRUE)
 q <- 'SELECT ID AS "id",CAST(BIG_VALUE AS VARCHAR(64)) AS "big",CAST(QTY AS VARCHAR(64)) AS "weight",CAST(EVENT_DATE AS VARCHAR(10)) AS "event_date",NOTE AS "note" FROM SYNTHETIC WHERE ID >= ? ORDER BY ID'
 strategy <- "firebird-rjdbc-local-fixture"
 params <- list("demo-o1")
 plan <- etl_stream_dbi(con,q,params,max_rows=2L,strategy=strategy)
 stopifnot(plan$status=="dry-run",plan$source_binding$strategy==strategy,
   plan$source_binding$connection_read_only,
   identical(plan$source_binding$driver_sha256,"c0186747e4d56c6083095b722a6da2ae513735c9e6f53c17e48a42f4c4a12158"),
   !any(grepl("jdbc:firebird|FIXTURE_READER|demo-o1|/var/lib",unlist(plan))))
 chunks <- list()
 stream <- etl_stream_dbi(con,q,params,max_rows=2L,batch_size=1L,dry_run=FALSE,
     strategy=strategy,callback=function(d,n) chunks[[n]] <<- d)
 rows <- do.call(rbind,chunks)
 stopifnot(stream$rows==2L,stream$batches==2L,identical(stream$source_binding,plan$source_binding),
   identical(rows$id,c("demo-o1","demo-o2")),
   identical(rows$big,c("9007199254740993","9223372036854775807")),
   identical(rows$weight,c("72.00","9007199254740993.01")),
   identical(rows$event_date,c("2026-01-02","2026-01-03")),is.na(rows$note[[1L]]),
   identical(rows$note[[2L]],"synthetic"))
 mapping<-fhirbuild::build_mapping("Observation",fields=c(id="id","identifier[0].value"="big",
   "valueQuantity.value"="weight",effectiveDateTime="event_date"),constants=list(status="final","code.text"="synthetic"))
 out<-etl_preview_fhir(con,q,mapping,params,max_rows=2L,batch_size=1L,dry_run=FALSE,
   strategy=strategy,expected_engine_shas=pins,include_bundle=TRUE)
 stopifnot(out$manifest$resources==2L,out$manifest$target_fhir_version=="4.0.1",out$batches==2L,
   identical(out$manifest$source_binding,plan$source_binding),
   all(vapply(c("9007199254740993","9223372036854775807","72.00","9007199254740993.01",
       "2026-01-02","2026-01-03"),function(x) grepl(x,out$bundle_json,fixed=TRUE),logical(1))))
 rs<-fhirviews::fhir_resources_strict(out$bundle_json,source="text")
 stopifnot(length(rs)==2L,setequal(vapply(rs,function(x)x[["id",exact=TRUE]],character(1)),rows$id))
 v<-list(resourceType="ViewDefinition",name="qa_firebird",status="active",resource="Observation",
  select=list(list(column=list(list(name="resource_id",path="getResourceKey()",type="id"),
    list(name="obs_status",path="status",type="code")))))
 tab<-fhirviews::view_run(rs,v)
 stopifnot(nrow(tab)==2L,setequal(tab$resource_id,rows$id),all(tab$obs_status=="final"))
 replay<-etl_preview_fhir(con,q,mapping,params,max_rows=2L,batch_size=2L,dry_run=FALSE,
  strategy=strategy,expected_engine_shas=pins,previous=out$manifest)
 stopifnot(replay$reconciliation=="identical")
 cat("FIREBIRD_ADAPTER_POSITIVE two Observation exact integer decimal date and NULL source, strict wire local view replay PASS\n")
 refuse<-function(label,x,pattern=NULL) {
  err<-tryCatch(force(x),error=identity)
  stopifnot(inherits(err,"fhiretl_error"))
  if(!is.null(pattern)) stopifnot(grepl(pattern,conditionMessage(err),ignore.case=TRUE))
  cat("FIREBIRD_ADAPTER_REFUSAL",label,"phase",err$phase,"PASS\n")
 }
 refuse("row_limit",etl_preview_fhir(con,q,mapping,params,max_rows=1L,dry_run=FALSE,strategy=strategy,expected_engine_shas=pins),"row limit")
 refuse("field_budget",etl_preview_fhir(con,q,mapping,params,max_rows=2L,dry_run=FALSE,strategy=strategy,expected_engine_shas=pins,
   byte_limits=c(field=5,document=100,batch=100,total=100)),"field byte limit")
 refuse("fixed_query_guard",etl_stream_dbi(con,"SELECT ID FROM SYNTHETIC",params,max_rows=2L,strategy=strategy),"exact reviewed")
 refuse("wrong_param",etl_stream_dbi(con,q,list(1),max_rows=2L,strategy=strategy),"scalar text")
 refuse("hard_fixture_row_cap",etl_stream_dbi(con,q,params,max_rows=3L,strategy=strategy),"at most two")
 refuse("missing_engine_pins",etl_preview_fhir(con,q,mapping,params,max_rows=2L,dry_run=FALSE,strategy=strategy),"exact engine SHA")
 generic_callbacks<-0L
 refuse("generic_default_JDBC",etl_stream_dbi(con,q,params,max_rows=2L,dry_run=FALSE,
    callback=function(x,n) generic_callbacks<<-generic_callbacks+nrow(x)))
 stopifnot(generic_callbacks==0L)
 rJava::.jcall(jc,"V","setReadOnly",FALSE)
 refuse("read_only_flag",etl_stream_dbi(con,q,params,max_rows=2L,strategy=strategy),"read-only connection")
 rJava::.jcall(jc,"V","setReadOnly",TRUE)
 denied<-tryCatch(DBI::dbExecute(con,"INSERT INTO SYNTHETIC VALUES ('forbidden',1,1.00,DATE '2026-01-01',NULL)"),error=identity)
 stopifnot(inherits(denied,"error"))
 literal<-etl_stream_dbi(con,q,list("zz' OR '1'='1"),max_rows=2L,dry_run=FALSE,strategy=strategy,
   callback=function(x,n) stop("literal matched"))
 stopifnot(literal$rows==0L)
 recovery<-etl_preview_fhir(con,q,mapping,params,max_rows=2L,dry_run=FALSE,strategy=strategy,expected_engine_shas=pins)
 stopifnot(recovery$manifest$resources==2L)
 cat("FIREBIRD_ADAPTER_PASS exact guarded fixture, eight refusals, denied INSERT, literal isolation and recovery PASS\n")
},finally=DBI::dbDisconnect(con))
