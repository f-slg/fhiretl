library(fhiretl)
stopifnot(Sys.getenv("GITHUB_ACTIONS")=="true", Sys.getenv("FHIRETL_DEVICE_QA")=="1")
pins<-c(fhirviews=Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),fhirbuild=Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
for(p in names(pins)) stopifnot(identical(packageDescription(p)[["RemoteSha"]],pins[[p]]))
stopifnot(identical(packageDescription("fhircore")[["RemoteSha"]],Sys.getenv("FHIRETL_EXPECT_FHIRCORE_SHA")))
con<-DBI::dbConnect(RSQLite::SQLite(),":memory:")
target<-DBI::dbConnect(RSQLite::SQLite(),":memory:")
path<-tempfile(fileext=".ndjson")
tryCatch({
  # An invented dimensionless test signal, no medical measurements, patient,
  # clinical terminology or wearable. Deliberately insert out of order.
  rows<-data.frame(id=c("demo-s03","demo-s01","demo-s02"),
    observed_at=c("2026-01-01T00:00:02.000Z","2026-01-01T00:00:00.000Z","2026-01-01T00:00:01.000Z"),
    value=c("72.00","9007199254740993.01","72.010"),
    source=c("demo-device-a","demo-device-a","demo-device-a"),
    unit=c("test-unit","test-unit","test-unit"),stringsAsFactors=FALSE)
  DBI::dbWriteTable(con,"samples",rows)
  query<-"SELECT id, observed_at, value, source, unit FROM samples WHERE source = ? ORDER BY observed_at, id"
  params<-list("demo-device-a")
  limits<-c(field=128,document=512,batch=1024,total=2048)
  m<-fhirbuild::build_mapping("Observation",fields=c(id="id",
    effectiveDateTime="observed_at","valueQuantity.value"="value","valueQuantity.unit"="unit",
    "identifier[0].value"="source"),constants=list(status="final","code.text"="Synthetic device signal"))
  a<-etl_preview_fhir(con,query,m,params=params,batch_size=1L,max_rows=3L,dry_run=FALSE,
    include_bundle=TRUE,byte_limits=limits,expected_engine_shas=pins)
  stopifnot(a$manifest$source_rows==3L,a$manifest$resources==3L,a$batches==3L,
    all(vapply(rows$value,function(v) grepl(v,a$bundle_json,fixed=TRUE),logical(1))))
  b<-etl_preview_fhir(con,query,m,params=params,batch_size=3L,max_rows=3L,dry_run=FALSE,
    previous=a$manifest,byte_limits=limits,expected_engine_shas=pins)
  stopifnot(b$reconciliation=="identical")
  # Preserve source lexemes in independent mixed-resource fixture, not a
  # generalized telemetry parser or a claim of fhirbuild graph serialization.
  chunks<-list()
  stream<-etl_stream_dbi(con,query,params=params,batch_size=1L,max_rows=3L,dry_run=FALSE,
    callback=function(d,n) chunks[[n]]<<-d)
  ordered<-do.call(rbind,chunks)
  stopifnot(stream$rows==3L,identical(ordered$id,c("demo-s01","demo-s02","demo-s03")),
    identical(ordered$value,c("9007199254740993.01","72.010","72.00")),
    identical(ordered$observed_at,sort(rows$observed_at)),all(ordered$unit=="test-unit"))
  j<-function(x) as.character(jsonlite::toJSON(x,auto_unbox=TRUE))
  device<-'{"resourceType":"Device","id":"demo-device-a","status":"active","type":{"text":"Synthetic test device"}}'
  metric<-'{"resourceType":"DeviceMetric","id":"demo-metric-a","type":{"text":"Synthetic signal"},"unit":{"text":"test-unit"},"source":{"reference":"Device/demo-device-a"},"category":"measurement"}'
  obs<-vapply(seq_len(nrow(ordered)),function(i) {
    r<-ordered[i,]
    stopifnot(grepl("^[0-9]+\\.[0-9]+$",r$value),grepl("^2026-01-01T00:00:[0-9]{2}\\.000Z$",r$observed_at),
      identical(r$source,"demo-device-a"),identical(r$unit,"test-unit"))
    paste0('{"resourceType":"Observation","id":',j(r$id),',"status":"final","code":{"text":"Synthetic signal"},',
      '"subject":{"reference":"Device/demo-device-a"},"device":{"reference":"DeviceMetric/demo-metric-a"},',
      '"identifier":[{"system":"https://example.invalid/synthetic-sample","value":',j(r$id),'}],',
      '"effectiveDateTime":',j(r$observed_at),',"valueQuantity":{"value":',r$value,',"unit":',j(r$unit),'}}')
  },character(1))
  raw_lines<-c(device,metric,obs)
  writeLines(raw_lines,path,useBytes=TRUE)
  resources<-unlist(lapply(raw_lines,function(line) fhirviews::fhir_resources_strict(line,source="text")),recursive=FALSE)
  keys<-vapply(resources,function(r) paste0(r$resourceType,"/",r$id),character(1))
  stopifnot(length(keys)==5L,!anyDuplicated(keys),
    identical(resources[[2]]$source$reference,keys[1]),
    all(vapply(resources[3:5],function(r) identical(r$subject$reference,keys[1]) &&
      identical(r$device$reference,keys[2]) && identical(r$valueQuantity$unit,"test-unit"),logical(1))))
  cat("DEVICE_MIXED_GRAPH_PASS 1 Device 1 DeviceMetric 3 Observation; lexical wire and local reference checks only\n")
  view<-function(type,columns) list(resourceType="ViewDefinition",name=paste0("qa_",tolower(type)),
    status="active",resource=type,select=list(list(column=c(list(list(name="id",path="getResourceKey()",type="id")),columns))))
  vobs<-view("Observation",list(list(name="observed_at",path="effectiveDateTime",type="dateTime"),
    list(name="reading",path="valueQuantity.value",type="decimal"),list(name="units",path="valueQuantity.unit",type="string")))
  vdev<-view("Device",list(list(name="state",path="status",type="code")))
  vmet<-view("DeviceMetric",list(list(name="category",path="category",type="code")))
  for(spec in list(list("telemetry",vobs,3L),list("devices",vdev,1L),list("metrics",vmet,1L))) {
    result<-etl_run(path,spec[[2]],target,spec[[1]],batch_size=2L)
    stopifnot(result$status=="committed",result$manifest$resources==5L,result$manifest$rows==spec[[3]],
      identical(result$manifest$source_sha256,unname(digest::digest(file=path,algo="sha256"))),
      etl_run(path,spec[[2]],target,spec[[1]],batch_size=2L)$status=="unchanged")
  }
  tab<-DBI::dbGetQuery(target,"SELECT * FROM telemetry ORDER BY observed_at")
  stopifnot(nrow(tab)==3L,all(tab$units=="test-unit"),identical(tab$id,ordered$id),
    all(vapply(rows$value,function(v) any(grepl(paste0('"value":',v,',"unit"'),obs,fixed=TRUE)),logical(1))))
  cat("DEVICE_ETL_PASS 5 input resources; 3+1+1 local typed projections and replay; REAL is not exact decimal archive\n")
  refuse<-function(label,expr) {
    error<-tryCatch(force(expr),error=identity)
    stopifnot(inherits(error,"fhiretl_error"))
    cat("DEVICE_REFUSAL",label,error$phase,"PASS\n")
  }
  refuse("row_bound",etl_preview_fhir(con,query,m,params=params,max_rows=2L,dry_run=FALSE,expected_engine_shas=pins))
  refuse("byte_bound",etl_preview_fhir(con,query,m,params=params,max_rows=3L,dry_run=FALSE,
    byte_limits=c(field=4,document=128,batch=256,total=512),expected_engine_shas=pins))
  DBI::dbAppendTable(con,"samples",rows[1,])
  refuse("duplicate_sample_id",etl_preview_fhir(con,query,m,params=params,max_rows=4L,dry_run=FALSE,expected_engine_shas=pins))
  DBI::dbExecute(con,"DELETE FROM samples WHERE rowid=(SELECT MAX(rowid) FROM samples)")
  literal<-etl_stream_dbi(con,query,params=list("demo-device-a' OR '1'='1"),max_rows=3L,dry_run=FALSE,
    callback=function(d,n) stop("unexpected row"))
  stopifnot(literal$rows==0L)
  # Malformed duplicate keys must not replace committed state.
  original<-etl_checkpoint(target,"telemetry")
  writeLines(c(raw_lines,'{"resourceType":"Observation","id":"x","id":"y"}'),path,useBytes=TRUE)
  refuse("duplicate_member",etl_run(path,vobs,target,"telemetry",replace=TRUE,batch_size=2L))
  stopifnot(identical(etl_checkpoint(target,"telemetry")$run_id,original$run_id),identical(DBI::dbGetQuery(target,"SELECT * FROM telemetry ORDER BY observed_at"),tab))
  cat("DEVICE_QA_PASS source counts/order/decimal/UTC, local graph references, manifests, 4 refusal cases, literal isolation; no clinical or profile validation\n")
},finally={unlink(path);DBI::dbDisconnect(target);DBI::dbDisconnect(con)})
