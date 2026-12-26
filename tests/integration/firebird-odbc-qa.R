library(fhiretl)
stopifnot(Sys.getenv("GITHUB_ACTIONS")=="true",Sys.getenv("FHIRETL_FIREBIRD_ODBC_QA")=="1",
  identical(as.character(packageVersion("odbc")),"1.7.2"))
pins<-c(fhirviews=Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),fhirbuild=Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
for(p in names(pins)) stopifnot(identical(packageDescription(p)[["RemoteSha"]],pins[[p]]))
stopifnot(identical(packageDescription("fhircore")[["RemoteSha"]],Sys.getenv("FHIRETL_EXPECT_FHIRCORE_SHA")))
driver<-Sys.getenv("FIREBIRD_ODBC_DRIVER");client<-Sys.getenv("FIREBIRD_CLIENT")
stopifnot(file.exists(driver),file.exists(client),
  identical(digest::digest(file=driver,algo="sha256"),Sys.getenv("FIREBIRD_ODBC_SHA")),
  identical(digest::digest(file=client,algo="sha256"),Sys.getenv("FIREBIRD_CLIENT_SHA")))
con <- DBI::dbConnect(odbc::odbc(),Driver=driver,
  DBNAME="127.0.0.1/13050:/var/lib/firebird/data/fixture.fdb",
  CLIENT=client,UID="FIXTURE_READER",PWD="synthetic-reader-only",
  CHARSET="UTF8",DIALECT="3",READONLY="Y",TIMEOUT="10")
tryCatch({
  server<-DBI::dbGetQuery(con,"SELECT RDB$GET_CONTEXT('SYSTEM','ENGINE_VERSION') AS version, CURRENT_USER AS reader FROM RDB$DATABASE")
  cat("FIREBIRD_ODBC_SERVER",as.character(server[[1]][[1]]),as.character(server[[2]][[1]]),"R odbc",as.character(packageVersion("odbc")),"\n")
  stopifnot(startsWith(as.character(server[[1]][[1]]),"5.0.4"),trimws(as.character(server[[2]][[1]]))=="FIXTURE_READER")
  q<-'SELECT ID AS "id",CAST(BIG_VALUE AS VARCHAR(64)) AS "big",CAST(QTY AS VARCHAR(64)) AS "weight",CAST(EVENT_DATE AS VARCHAR(10)) AS "event_date",NOTE AS "note" FROM SYNTHETIC WHERE ID >= ? ORDER BY ID'
  chunks<-list()
  read<-etl_stream_dbi(con,q,params=list("demo-o1"),batch_size=1L,max_rows=2L,dry_run=FALSE,
    callback=function(d,n) chunks[[n]]<<-d)
  rows<-do.call(rbind,chunks)
  stopifnot(read$rows==2L,read$batches==2L,is.null(read$source_binding),
    identical(rows$id,c("demo-o1","demo-o2")),
    identical(rows$big,c("9007199254740993","9223372036854775807")),
    identical(rows$weight,c("72.00","9007199254740993.01")),
    identical(rows$event_date,c("2026-01-02","2026-01-03")),is.na(rows$note[[1L]]),
    identical(rows$note[[2L]],"synthetic"))
  # A second reviewed query shape with an independent bound predicate proves
  # this is existing DBI prepare/bind, not the fixed RJDBC fixture strategy.
  one<-list()
  equal_q<-'SELECT ID AS "id",NOTE AS "note" FROM SYNTHETIC WHERE ID = ? ORDER BY ID'
  second<-etl_stream_dbi(con,equal_q,params=list("demo-o2"),max_rows=1L,dry_run=FALSE,
    callback=function(d,n) one[[n]]<<-d)
  stopifnot(second$rows==1L,identical(one[[1L]]$id,"demo-o2"),identical(one[[1L]]$note,"synthetic"))
  literal<-etl_stream_dbi(con,equal_q,params=list("demo-o1' OR '1'='1"),max_rows=1L,dry_run=FALSE,
    callback=function(d,n) stop("literal matched"))
  stopifnot(literal$rows==0L)
  cat("FIREBIRD_ODBC_BIND_PASS two query shapes, exact BIGINT DECIMAL DATE NULL, literal parameter isolation\n")
  m<-fhirbuild::build_mapping("Observation",fields=c(id="id","identifier[0].value"="big",
    "valueQuantity.value"="weight",effectiveDateTime="event_date"),constants=list(status="final","code.text"="synthetic"))
  a<-etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=1L,max_rows=2L,dry_run=FALSE,
    include_bundle=TRUE,expected_engine_shas=pins)
  stopifnot(a$manifest$resources==2L,a$manifest$source_rows==2L,a$batches==2L,
    is.null(a$manifest$source_binding),
    all(vapply(c("9007199254740993","9223372036854775807","72.00","9007199254740993.01",
      "2026-01-02","2026-01-03"),function(x) grepl(x,a$bundle_json,fixed=TRUE),logical(1))))
  rs<-fhirviews::fhir_resources_strict(a$bundle_json,source="text")
  stopifnot(length(rs)==2L,setequal(vapply(rs,function(x)x[["id",exact=TRUE]],character(1)),rows$id))
  v<-list(resourceType="ViewDefinition",name="qa_firebird_odbc",status="active",resource="Observation",
   select=list(list(column=list(list(name="resource_id",path="getResourceKey()",type="id"),
      list(name="obs_status",path="status",type="code")))))
  tab<-fhirviews::view_run(rs,v)
  stopifnot(nrow(tab)==2L,setequal(tab$resource_id,rows$id),all(tab$obs_status=="final"))
  b<-etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=2L,max_rows=2L,dry_run=FALSE,
    previous=a$manifest,expected_engine_shas=pins)
  stopifnot(b$reconciliation=="identical")
  cat("FIREBIRD_ODBC_POSITIVE two Observation exact wire, strict shape/local view, identical replay\n")
  refuse<-function(label,x,pattern=NULL) {
    err<-tryCatch(force(x),error=identity)
    stopifnot(inherits(err,"fhiretl_error"))
    if(!is.null(pattern)) stopifnot(grepl(pattern,conditionMessage(err),ignore.case=TRUE))
    cat("FIREBIRD_ODBC_REFUSAL",label,"phase",err$phase,"PASS\n")
  }
  refuse("row_limit",etl_preview_fhir(con,q,m,params=list("demo-o1"),max_rows=1L,dry_run=FALSE,
    expected_engine_shas=pins),"row limit")
  refuse("field_budget",etl_preview_fhir(con,q,m,params=list("demo-o1"),max_rows=2L,dry_run=FALSE,
    expected_engine_shas=pins,byte_limits=c(field=5,document=100,batch=100,total=100)),"field byte limit")
  null_q<-sub('SELECT ID AS "id"','SELECT CAST(NULL AS VARCHAR(20)) AS "id"',q,fixed=TRUE)
  refuse("null_required_identity",etl_preview_fhir(con,null_q,m,params=list("demo-o1"),max_rows=2L,
    dry_run=FALSE,expected_engine_shas=pins))
  denied<-tryCatch(DBI::dbExecute(con,"INSERT INTO SYNTHETIC VALUES ('forbidden',1,1.00,DATE '2026-01-01',NULL)"),error=identity)
  stopifnot(inherits(denied,"error"),as.character(DBI::dbGetQuery(con,"SELECT COUNT(*) AS N FROM SYNTHETIC")[[1L]])=="2")
  recovered<-etl_preview_fhir(con,q,m,params=list("demo-o1"),max_rows=2L,dry_run=FALSE,expected_engine_shas=pins)
  stopifnot(recovered$manifest$resources==2L)
  cat("FIREBIRD_ODBC_PASS actual official rc3 ODBC existing DBI bind, 2 Observation, 3 refusals, denied write, recovery; no production or generic JDBC claim\n")
},finally=DBI::dbDisconnect(con))
