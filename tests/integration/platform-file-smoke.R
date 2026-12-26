library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_LOCAL_FILE_TEST")=="1")
if (!requireNamespace("duckdb",quietly=TRUE) ||
    !identical(as.character(packageVersion("duckdb")),"2.0.1")) {
  cat("PLATFORM_FILE_SKIP exact optional DuckDB 2.0.1 unavailable; no file execution attempted\n")
  quit(save="no",status=0)
}
stopifnot(identical(as.character(packageVersion("fhirviews")),"0.5.1"),
          identical(as.character(packageVersion("fhirbuild")),"0.2.0"),
          identical(as.character(packageVersion("fhircore")),"0.1.0"))
dir <- tempfile("synthetic-files-");dir.create(dir)
csv <- file.path(dir,"patient.csv");pq <- file.path(dir,"obs.parquet")
writeLines(c("id,big,gender","demo-p1,9007199254740993,female","demo-p2,9007199254740994,male"),csv)
gen <- DBI::dbConnect(duckdb::duckdb(shared_home=FALSE),dbdir=":memory:")
tryCatch(DBI::dbExecute(gen,paste0("COPY (SELECT 'demo-o1' AS id, 72.00::DECIMAL(20,2) AS weight, 9007199254740993::BIGINT AS big, TIMESTAMPTZ '2026-01-02 01:00:00+01' AS dt UNION ALL SELECT 'demo-o2', 9007199254740993.01::DECIMAL(20,2), 9007199254740994::BIGINT, TIMESTAMPTZ '2026-01-03 02:00:00+02') TO ",DBI::dbQuoteString(gen,pq)," (FORMAT PARQUET)")),finally=DBI::dbDisconnect(gen,shutdown=TRUE))
mp<-fhirbuild::build_mapping("Patient",fields=c(id="id",gender="gender","identifier[0].value"="big"))
mo<-fhirbuild::build_mapping("Observation",fields=c(id="id","valueQuantity.value"="weight","identifier[0].value"="big",effectiveDateTime="dt"),
 constants=list(status="final","code.text"="synthetic"))
check<-function(path,mapping,projection,utc,expected) {
 before<-digest::digest(file=path,algo="sha256")
 a<-etl_preview_file(path,mapping,projection,utc,dry_run=FALSE,batch_size=1L,max_rows=2L,include_bundle=TRUE)
 stopifnot(a$manifest$resources==2L,a$manifest$target_fhir_version=="4.0.1",
    all(vapply(expected,function(x) grepl(x,a$bundle_json,fixed=TRUE),logical(1))),
    identical(a$manifest$file_source$source_sha256,before))
 b<-etl_preview_file(path,mapping,projection,utc,dry_run=FALSE,batch_size=2L,max_rows=2L,previous=a$manifest)
 stopifnot(b$reconciliation=="identical",identical(digest::digest(file=path,algo="sha256"),before))
 cat("PLATFORM_FILE_PASS",tools::file_ext(path),"2 synthetic resources exact replay\n")
}
tryCatch({
 check(csv,mp,c(id="id",gender="gender",big="big"),character(),c("9007199254740993","9007199254740994"))
 check(pq,mo,c(id="id",weight="weight",big="big",dt="dt"),"dt",c("72.00","9007199254740993.01","2026-01-02T00:00:00.000000Z"))
},finally=unlink(dir,recursive=TRUE))
