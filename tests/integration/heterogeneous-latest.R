# Synthetic disposable loopback services only. No FHIR writes/network transport.
library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_HETEROGENEOUS_QA")=="1",Sys.getenv("GITHUB_ACTIONS")=="true")
mode <- commandArgs(trailingOnly=TRUE)
stopifnot(length(mode)==1L,mode %in% c("postgres","mysql","mongo"))
pins <- c(fhirviews="8c5f4805699398f66080965fe4de7cf87510d8de",
          fhirbuild="5d9c4b6a7c03db4170782bd53c7e37a344498c77")
core <- "af19c2e66c9910ada47d05b273dc464cea5b518f"
for (pkg in names(pins)) stopifnot(identical(packageDescription(pkg)[["RemoteSha"]],pins[[pkg]]))
stopifnot(identical(packageDescription("fhircore")[["RemoteSha"]],core))
drivers <- c(RPostgres="1.5.0",RMariaDB="1.4.0",mongolite="4.1.0")
driver <- c(postgres="RPostgres",mysql="RMariaDB",mongo="mongolite")[[mode]]
stopifnot(identical(as.character(packageVersion(driver)),drivers[[driver]]))
constants <- list(status="final","code.text"="synthetic measurement","valueQuantity.unit"="kg")
mapping <- function(id="id",big=TRUE) {
  fields <- c(id=id,"valueQuantity.value"="weight",effectiveDateTime="time_utc")
  if (big) fields <- c(fields,"identifier[0].value"="big")
  fhirbuild::build_mapping("Observation",fields=fields,constants=constants)
}
check_bundle <- function(x,ids,lexemes) {
  stopifnot(x$manifest$target_fhir_version=="4.0.1",x$manifest$resources==2L,
    x$manifest$source_rows==2L,x$batches==2L,
    all(vapply(lexemes,function(z) grepl(z,x$bundle_json,fixed=TRUE),logical(1))))
  raw <- jsonlite::parse_json(x$bundle_json,simplifyVector=FALSE)
  stopifnot(identical(raw[["resourceType",exact=TRUE]],"Bundle"),
    identical(raw[["type",exact=TRUE]],"collection"), length(raw[["entry",exact=TRUE]])==2L)
  resources <- fhirviews::fhir_resources_strict(x$bundle_json,source="text")
  stopifnot(length(resources)==2L,
    setequal(vapply(resources,function(z) z[["id",exact=TRUE]],character(1)),ids),
    all(vapply(resources,function(z) identical(z[["resourceType",exact=TRUE]],"Observation"),logical(1))))
  v <- list(resourceType="ViewDefinition",name="qa_heterogeneous",status="active",
    resource="Observation",select=list(list(column=list(
      list(name="resource_id",path="getResourceKey()",type="id"),
      list(name="obs_status",path="status",type="code")))))
  projected <- fhirviews::view_run(resources,v)
  stopifnot(nrow(projected)==2L,setequal(projected$resource_id,ids),all(projected$obs_status=="final"))
  invisible(TRUE)
}
refuse <- function(label,x) {
  err <- tryCatch(force(x),error=identity)
  stopifnot(inherits(err,"fhiretl_error"))
  pattern <- switch(label,row_limit="row limit",bare_double="wrapper",
    projected_null_or_missing="Missing or null",missing_weight="Missing or null",NULL)
  if (!is.null(pattern)) stopifnot(grepl(pattern,conditionMessage(err),ignore.case=TRUE))
  if (label=="null_required_identity") stopifnot(err$phase %in% c("callback","preview"))
  cat("HETEROGENEOUS_REFUSAL", mode,label,"phase",err$phase,"PASS\n")
  invisible(err)
}
postgres_case <- function() {
  con <- DBI::dbConnect(RPostgres::Postgres(),host="127.0.0.1",port=5432L,
      user="postgres",password="synthetic-only",dbname="postgres")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  version <- DBI::dbGetQuery(con,"SHOW server_version")[[1L]][[1L]]
  stopifnot(startsWith(version,"16.8"))
  DBI::dbExecute(con,"CREATE TEMP TABLE fictional(id text PRIMARY KEY,big bigint,weight numeric(22,2),event_time timestamptz(3),note text)")
  DBI::dbExecute(con,paste0("INSERT INTO fictional VALUES ",
    "('demo-o0',1,1.00,'2026-01-01 00:00:00Z','excluded'),",
    "('demo-o1',9007199254740993,72.00,'2026-01-02 01:00:00.123+01',NULL),",
    "('demo-o2',9223372036854775807,9007199254740993.01,'2026-01-03 02:00:00.456+02','synthetic')"))
  DBI::dbExecute(con,"BEGIN READ ONLY")
  q <- paste0("SELECT id,big::text AS big,weight::text AS weight,",
    "to_char(event_time AT TIME ZONE 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"') AS time_utc,note ",
    "FROM fictional WHERE id >= $1 ORDER BY id")
  seen <- list()
  read <- etl_stream_dbi(con,q,params=list("demo-o1"),batch_size=1L,max_rows=2L,
    dry_run=FALSE,callback=function(data,n) seen[[n]] <<- data)
  stopifnot(read$rows==2L,read$batches==2L,
    identical(seen[[1L]]$big,"9007199254740993"),identical(seen[[2L]]$big,"9223372036854775807"),
    identical(seen[[1L]]$weight,"72.00"),identical(seen[[2L]]$weight,"9007199254740993.01"),
    identical(seen[[1L]]$time_utc,"2026-01-02T00:00:00.123Z"),
    identical(seen[[2L]]$time_utc,"2026-01-03T00:00:00.456Z"),
    is.na(seen[[1L]]$note),identical(seen[[2L]]$note,"synthetic"))
  m <- mapping()
  a <- etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=1L,max_rows=2L,
     dry_run=FALSE,expected_engine_shas=pins,include_bundle=TRUE)
  check_bundle(a,c("demo-o1","demo-o2"),c("9007199254740993","9223372036854775807","72.00",
    "9007199254740993.01","2026-01-02T00:00:00.123Z","2026-01-03T00:00:00.456Z"))
  b <- etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=2L,max_rows=2L,
     dry_run=FALSE,expected_engine_shas=pins,previous=a$manifest)
  stopifnot(b$reconciliation=="identical")
  cat("HETEROGENEOUS_POSITIVE",mode,"exact output, strict JSON, local view, replay PASS\n")
  refuse("row_limit",etl_preview_fhir(con,q,m,params=list("demo-o1"),max_rows=1L,
    dry_run=FALSE,expected_engine_shas=pins))
  null_q <- sub("SELECT id,","SELECT NULL::text AS id,",q,fixed=TRUE)
  refuse("null_required_identity",etl_preview_fhir(con,null_q,m,params=list("demo-o1"),
    max_rows=2L,dry_run=FALSE,expected_engine_shas=pins))
  stopifnot(as.character(DBI::dbGetQuery(con,"SELECT COUNT(*) AS n FROM fictional")$n)=="3")
  DBI::dbExecute(con,"ROLLBACK")
  cat("HETEROGENEOUS_PASS PostgreSQL",version,drivers[[driver]],"2/3 source rows, signed BIGINT exact decimal UTC null read identity strict-wire local-view replay PASS\n")
}
mysql_case <- function() {
  con <- DBI::dbConnect(RMariaDB::MariaDB(),host="127.0.0.1",port=3306L,
       user="fixture",password="synthetic-only",dbname="fixture")
  on.exit(DBI::dbDisconnect(con),add=TRUE)
  version <- DBI::dbGetQuery(con,"SELECT VERSION() AS version")$version
  stopifnot(startsWith(version,"8.4.5"),!grepl("MariaDB",version,fixed=TRUE))
  DBI::dbExecute(con,"SET time_zone = '+00:00'")
  DBI::dbExecute(con,"CREATE TABLE fictional(id VARCHAR(20) PRIMARY KEY,big BIGINT UNSIGNED,weight DECIMAL(22,2),event_time TIMESTAMP(3),note VARCHAR(32))")
  DBI::dbExecute(con,paste0("INSERT INTO fictional VALUES ",
    "('demo-o0',1,1.00,'2026-01-01 00:00:00.000','excluded'),",
    "('demo-o1',9007199254740993,72.00,'2026-01-02 00:00:00.123',NULL),",
    "('demo-o2',18446744073709551615,9007199254740993.01,'2026-01-03 00:00:00.456','synthetic')"))
  DBI::dbExecute(con,"START TRANSACTION READ ONLY")
  q <- paste0("SELECT id,CAST(big AS CHAR) AS big,CAST(weight AS CHAR) AS weight,",
    "CONCAT(DATE_FORMAT(event_time,'%Y-%m-%dT%H:%i:%s.'),LEFT(DATE_FORMAT(event_time,'%f'),3),'Z') AS time_utc,note ",
    "FROM fictional WHERE id >= ? ORDER BY id")
  seen <- list()
  read <- etl_stream_dbi(con,q,params=list("demo-o1"),batch_size=1L,max_rows=2L,
    dry_run=FALSE,callback=function(data,n) seen[[n]] <<- data)
  stopifnot(read$rows==2L,read$batches==2L,
    identical(seen[[1L]]$big,"9007199254740993"),identical(seen[[2L]]$big,"18446744073709551615"),
    identical(seen[[1L]]$weight,"72.00"),identical(seen[[2L]]$weight,"9007199254740993.01"),
    identical(seen[[1L]]$time_utc,"2026-01-02T00:00:00.123Z"),
    identical(seen[[2L]]$time_utc,"2026-01-03T00:00:00.456Z"),
    is.na(seen[[1L]]$note),identical(seen[[2L]]$note,"synthetic"))
  m <- mapping()
  a <- etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=1L,max_rows=2L,
     dry_run=FALSE,expected_engine_shas=pins,include_bundle=TRUE)
  check_bundle(a,c("demo-o1","demo-o2"),c("9007199254740993","18446744073709551615","72.00",
    "9007199254740993.01","2026-01-02T00:00:00.123Z","2026-01-03T00:00:00.456Z"))
  b <- etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=2L,max_rows=2L,
     dry_run=FALSE,expected_engine_shas=pins,previous=a$manifest)
  stopifnot(b$reconciliation=="identical")
  cat("HETEROGENEOUS_POSITIVE",mode,"exact output, strict JSON, local view, replay PASS\n")
  refuse("row_limit",etl_preview_fhir(con,q,m,params=list("demo-o1"),max_rows=1L,
    dry_run=FALSE,expected_engine_shas=pins))
  null_q <- sub("SELECT id,","SELECT CAST(NULL AS CHAR) AS id,",q,fixed=TRUE)
  refuse("null_required_identity",etl_preview_fhir(con,null_q,m,params=list("demo-o1"),
    max_rows=2L,dry_run=FALSE,expected_engine_shas=pins))
  stopifnot(as.character(DBI::dbGetQuery(con,"SELECT COUNT(*) AS n FROM fictional")$n)=="3")
  DBI::dbExecute(con,"ROLLBACK")
  cat("HETEROGENEOUS_PASS MySQL Community",version,drivers[[driver]],"2/3 source rows, unsigned BIGINT exact decimal UTC null read identity strict-wire local-view replay PASS\n")
}
mongo_case <- function() {
  m <- mongolite::mongo("fictional",db="fixture",url="mongodb://127.0.0.1:27017")
  on.exit(m$disconnect(),add=TRUE)
  version <- m$run('{"buildInfo":1}')$version
  stopifnot(identical(version,"7.0.16"))
  # Explicit Extended JSON; Decimal128 never converted to R double for assembly.
  m$insert(c(
    '{"_id":{"$oid":"1234567890abcdef12345678"},"weight":{"$numberDecimal":"72.00"},"time_utc":{"$date":"2026-01-02T00:00:00.123Z"},"note":null}',
    '{"_id":{"$oid":"1234567890abcdef12345679"},"weight":{"$numberDecimal":"9007199254740993.01"},"time_utc":{"$date":"2026-01-03T00:00:00.456Z"},"note":"synthetic"}'))
  cols <- c("_id"="oid",weight="decimal",time_utc="date")
  map <- mapping("_id",FALSE)
  a <- etl_preview_mongo(m,cols,map,batch_size=1L,max_rows=2L,dry_run=FALSE,include_bundle=TRUE,expected_engine_shas=pins)
  check_bundle(a,c("1234567890abcdef12345678","1234567890abcdef12345679"),
    c("72.00","9007199254740993.01","2026-01-02T00:00:00.123Z","2026-01-03T00:00:00.456Z"))
  stopifnot(!grepl('"note"',a$bundle_json,fixed=TRUE))
  b <- etl_preview_mongo(m,cols,map,batch_size=2L,max_rows=2L,dry_run=FALSE,expected_engine_shas=pins,previous=a$manifest)
  stopifnot(b$reconciliation=="identical",m$count()==2L)
  cat("HETEROGENEOUS_POSITIVE",mode,"exact output, strict JSON, local view, replay PASS\n")
  refuse("row_limit",etl_preview_mongo(m,cols,map,max_rows=1L,dry_run=FALSE,expected_engine_shas=pins))
  refuse("projected_null_or_missing",etl_preview_mongo(m,c(cols,note="text"),map,max_rows=2L,dry_run=FALSE,expected_engine_shas=pins))
  invalid <- mongolite::mongo("invalid",db="fixture",url="mongodb://127.0.0.1:27017")
  on.exit(invalid$disconnect(),add=TRUE)
  invalid$insert(c(
    '{"_id":{"$oid":"1234567890abcdef12345680"},"weight":72.00,"time_utc":{"$date":"2026-01-02T00:00:00.123Z"}}',
    '{"_id":{"$oid":"1234567890abcdef12345681"},"time_utc":{"$date":"2026-01-02T00:00:00.123Z"}}'))
  refuse("bare_double",etl_preview_mongo(invalid,cols,map,query='{"_id":{"$oid":"1234567890abcdef12345680"}}',
    max_rows=1L,dry_run=FALSE,expected_engine_shas=pins))
  refuse("missing_weight",etl_preview_mongo(invalid,cols,map,query='{"_id":{"$oid":"1234567890abcdef12345681"}}',
    max_rows=1L,dry_run=FALSE,expected_engine_shas=pins))
  stopifnot(m$count()==2L)
  cat("HETEROGENEOUS_PASS MongoDB",version,drivers[[driver]],"ObjectId Decimal128 UTC null/missing and bare Double refusal strict-wire local-view replay PASS\n")
}
switch(mode,postgres=postgres_case(),mysql=mysql_case(),mongo=mongo_case())
