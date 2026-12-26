library(DBI)
library(duckdb)
stopifnot(as.character(packageVersion("duckdb"))=="2.0.1")
csv <- tempfile(fileext=".csv");pq <- tempfile(fileext=".parquet");other <- tempfile(fileext=".csv")
writeLines(c("id,weight,big,dt","DEMO-O,72.00,9007199254740993,2026-01-02T00:00:00Z"),csv)
writeLines(c("id","outside"),other)
gen <- dbConnect(duckdb(shared_home=FALSE),dbdir=":memory:")
dbExecute(gen,paste0("COPY (SELECT 'DEMO-O' AS id, 72.00::DECIMAL(8,2) AS weight, 9007199254740993::BIGINT AS big, TIMESTAMPTZ '2026-01-02 01:00:00+01' AS dt) TO ",dbQuoteString(gen,pq)," (FORMAT PARQUET)"))
dbDisconnect(gen,shutdown=TRUE)
for (path in c(csv,pq)) {
  setting <- as.character(jsonlite::toJSON(normalizePath(path),auto_unbox=FALSE))
  con <- dbConnect(duckdb(shared_home=FALSE,config=list(autoinstall_known_extensions="false",autoload_known_extensions="false",allow_community_extensions="false",temp_directory="",memory_limit="128MB",threads="1")),dbdir=":memory:")
  tryCatch({
    dbExecute(con,"SET TimeZone='UTC'")
    dbExecute(con,"SET allowed_paths = [ ? ]",params=list(normalizePath(path)))
    dbExecute(con,"SET enable_external_access=false")
    dbExecute(con,"SET lock_configuration=true")
    print(dbGetQuery(con,"SELECT current_setting('allowed_paths') AS p,current_setting('enable_external_access') AS a"))
    if (endsWith(path,".csv")) {
      query <- "SELECT id, CAST(weight AS VARCHAR) AS weight, CAST(big AS VARCHAR) AS big, dt FROM read_csv(?, header=true, delim=',', quote='\"', escape='\"', all_varchar=true, strict_mode=true, ignore_errors=false, null_padding=false, compression='none', skip=0) ORDER BY id"
      print(dbGetQuery(con,query,params=list(path)))
    } else {
      print(dbGetQuery(con,"SELECT name,type,num_children,converted_type,logical_type FROM parquet_schema(?)",params=list(path)))
      print(dbGetQuery(con,"DESCRIBE SELECT * FROM read_parquet(?)",params=list(path)))
      print(dbGetQuery(con,"SELECT id, CAST(weight AS VARCHAR) AS weight, CAST(big AS VARCHAR) AS big, strftime(dt,'%Y-%m-%dT%H:%M:%S.%fZ') AS dt FROM read_parquet(?)",params=list(path)))
    }
    refused <- tryCatch(dbGetQuery(con,"SELECT * FROM read_csv(?)",params=list(other)),error=identity)
    stopifnot(inherits(refused,"error"))
    cat("Local file bound read + other path refused:",tools::file_ext(path),"PASS\n")
  },finally=dbDisconnect(con,shutdown=TRUE))
}
unlink(c(csv,pq,other))
