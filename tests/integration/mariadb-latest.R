library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_MARIADB_TEST")=="1",Sys.getenv("GITHUB_ACTIONS")=="true",
  identical(as.character(packageVersion("RMariaDB")),"1.4.0"))
pins <- c(fhirviews=Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),fhirbuild=Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
for (p in names(pins)) stopifnot(identical(packageDescription(p)[["RemoteSha"]],pins[[p]]))
stopifnot(identical(packageDescription("fhircore")[["RemoteSha"]],Sys.getenv("FHIRETL_EXPECT_FHIRCORE_SHA")))
con <- DBI::dbConnect(RMariaDB::MariaDB(),host="127.0.0.1",port=3307L,user="fixture",password="synthetic-only",dbname="fixture")
tryCatch({
 version <- DBI::dbGetQuery(con,"SELECT VERSION() AS version")$version
 stopifnot(startsWith(version,"11.4.5"),grepl("MariaDB",version,fixed=TRUE))
 DBI::dbExecute(con,"SET time_zone = '+00:00'")
 DBI::dbExecute(con,"CREATE TABLE fictional(id VARCHAR(20) PRIMARY KEY,big BIGINT,weight DECIMAL(22,2),dt TIMESTAMP(3),note VARCHAR(32))")
 DBI::dbExecute(con,paste0("INSERT INTO fictional VALUES ",
  "('demo-o0',1,1.00,'2026-01-01 00:00:00.000','excluded'),",
  "('demo-o1',9007199254740993,72.00,'2026-01-02 00:00:00.123',NULL),",
  "('demo-o2',9223372036854775807,9007199254740993.01,'2026-01-03 00:00:00.456','synthetic')"))
 DBI::dbExecute(con,"START TRANSACTION READ ONLY")
 q <- paste0("SELECT id,CAST(big AS CHAR) AS big,CAST(weight AS CHAR) AS weight,",
  "CONCAT(DATE_FORMAT(dt,'%Y-%m-%dT%H:%i:%s.'),LEFT(DATE_FORMAT(dt,'%f'),3),'Z') AS time_utc,note ",
  "FROM fictional WHERE id >= ? ORDER BY id")
 seen <- list()
 read <- etl_stream_dbi(con,q,params=list("demo-o1"),batch_size=1L,max_rows=2L,
  dry_run=FALSE,callback=function(x,n) seen[[n]] <<- x)
 stopifnot(read$rows==2L,read$batches==2L,
  identical(seen[[1L]]$big,"9007199254740993"),identical(seen[[2L]]$big,"9223372036854775807"),
  identical(seen[[1L]]$weight,"72.00"),identical(seen[[2L]]$weight,"9007199254740993.01"),
  identical(seen[[1L]]$time_utc,"2026-01-02T00:00:00.123Z"),
  identical(seen[[2L]]$time_utc,"2026-01-03T00:00:00.456Z"),
  is.na(seen[[1L]]$note),identical(seen[[2L]]$note,"synthetic"))
 m <- fhirbuild::build_mapping("Observation",fields=c(id="id","valueQuantity.value"="weight",
  "identifier[0].value"="big",effectiveDateTime="time_utc"),constants=list(status="final","code.text"="synthetic"))
 a <- etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=1L,max_rows=2L,
   dry_run=FALSE,expected_engine_shas=pins,include_bundle=TRUE)
 stopifnot(a$manifest$resources==2L,a$manifest$source_rows==2L,a$batches==2L,
  a$manifest$target_fhir_version=="4.0.1",
  all(vapply(c("9007199254740993","9223372036854775807","72.00","9007199254740993.01",
   "2026-01-02T00:00:00.123Z","2026-01-03T00:00:00.456Z"),
   function(x) grepl(x,a$bundle_json,fixed=TRUE),logical(1))))
 strict <- fhirviews::fhir_resources_strict(a$bundle_json,source="text")
 stopifnot(length(strict)==2L,setequal(vapply(strict,function(x)x[["id",exact=TRUE]],character(1)),c("demo-o1","demo-o2")))
 v <- list(resourceType="ViewDefinition",name="qa_mariadb",status="active",resource="Observation",
  select=list(list(column=list(list(name="resource_id",path="getResourceKey()",type="id"),
    list(name="obs_status",path="status",type="code")))))
 tab <- fhirviews::view_run(strict,v)
 stopifnot(nrow(tab)==2L,setequal(tab$resource_id,c("demo-o1","demo-o2")),all(tab$obs_status=="final"))
 b <- etl_preview_fhir(con,q,m,params=list("demo-o1"),batch_size=2L,max_rows=2L,
   dry_run=FALSE,expected_engine_shas=pins,previous=a$manifest)
 stopifnot(b$reconciliation=="identical")
 over <- tryCatch(etl_preview_fhir(con,q,m,params=list("demo-o1"),max_rows=1L,dry_run=FALSE,
   expected_engine_shas=pins),error=identity)
 stopifnot(inherits(over,"fhiretl_error"),grepl("row limit",conditionMessage(over)))
 nullq <- sub("SELECT id,","SELECT CAST(NULL AS CHAR) AS id,",q,fixed=TRUE)
 null <- tryCatch(etl_preview_fhir(con,nullq,m,params=list("demo-o1"),max_rows=2L,dry_run=FALSE,
   expected_engine_shas=pins),error=identity)
 stopifnot(inherits(null,"fhiretl_error"),null$phase %in% c("callback","preview"))
 stopifnot(as.character(DBI::dbGetQuery(con,"SELECT COUNT(*) AS n FROM fictional")$n)=="3")
 DBI::dbExecute(con,"ROLLBACK")
 cat("REMAINING_PASS MariaDB",version,"RMariaDB 1.4.0 2/3 source rows, signed BIGINT exact decimal UTC/null read, strict wire/local view, identical replay, row and null identity refusals PASS\n")
},finally=DBI::dbDisconnect(con))
