stopifnot(Sys.getenv("GITHUB_ACTIONS")=="true",Sys.getenv("FHIRETL_FIREBIRD_TEST")=="1")
jar <- Sys.getenv("JAYBIRD_JAR")
sha <- Sys.getenv("JAYBIRD_SHA")
stopifnot(file.exists(jar),grepl("^[a-f0-9]{64}$",sha),
  identical(digest::digest(file=jar,algo="sha256"),sha),
  identical(packageDescription("DBI")[["Version"]],"1.4.0"),
  identical(packageDescription("RJDBC")[["Version"]],"0.2-10"),
  identical(packageDescription("rJava")[["Version"]],"1.0-18"))
drv <- RJDBC::JDBC("org.firebirdsql.jdbc.FBDriver",classPath=jar,identifier.quote='"')
con <- DBI::dbConnect(drv,"jdbc:firebirdsql://127.0.0.1:13050//var/lib/firebird/data/fixture.fdb","FIXTURE_READER","synthetic-reader-only")
tryCatch({
 jc <- methods::slot(con,"jc")
 rJava::.jcall(jc,"V","setReadOnly",TRUE)
 meta <- rJava::.jcall(jc,"Ljava/sql/DatabaseMetaData;","getMetaData")
 fields <- c(product="getDatabaseProductName",product_version="getDatabaseProductVersion",
    driver="getDriverName",driver_version="getDriverVersion",url="getURL",user="getUserName")
 vals <- vapply(fields,function(method) rJava::.jcall(meta,"S",method),character(1))
 print(vals)
 readonly <- rJava::.jcall(jc,"Z","isReadOnly")
 metadata_readonly <- rJava::.jcall(meta,"Z","isReadOnly")
 cat("FIREBIRD_METADATA_READONLY",readonly,metadata_readonly,"JVM",
    rJava::.jcall("java/lang/System","S","getProperty","java.runtime.version"),"\n")
 stopifnot(isTRUE(readonly))
 q <- 'SELECT ID AS "id",CAST(BIG_VALUE AS VARCHAR(64)) AS "big",CAST(QTY AS VARCHAR(64)) AS "weight",CAST(EVENT_DATE AS VARCHAR(10)) AS "event_date",NOTE AS "note" FROM SYNTHETIC WHERE ID >= ? ORDER BY ID'
 rs <- DBI::dbSendQuery(con,q,list=list("demo-o1"))
 rows <- tryCatch({
   a <- DBI::dbFetch(rs,n=1L,block=1L)
   completed1 <- DBI::dbHasCompleted(rs)
   b <- DBI::dbFetch(rs,n=1L,block=1L)
   completed2 <- DBI::dbHasCompleted(rs)
   cat("FIREBIRD_CURSOR",completed1,completed2,"\n")
   rbind(a,b)
 },finally=DBI::dbClearResult(rs))
 print(rows)
 stopifnot(identical(rows$id,c("demo-o1","demo-o2")),
   identical(rows$big,c("9007199254740993","9223372036854775807")),
   identical(rows$weight,c("72.00","9007199254740993.01")),
   identical(rows$event_date,c("2026-01-02","2026-01-03")),is.na(rows$note[[1L]]),
   identical(rows$note[[2L]],"synthetic"))
 denied <- tryCatch(DBI::dbExecute(con,"INSERT INTO SYNTHETIC VALUES ('forbidden',1,1.00,DATE '2026-01-01',NULL)"),error=identity)
 stopifnot(inherits(denied,"error"))
 cat("FIREBIRD_PROBE_PASS native prepare-at-send, exact typed text, date, NULL, read-only fixture denial\n")
 # Characterize generic prepare-after-send without enabling it as an adapter.
 generic <- tryCatch({
   x <- DBI::dbSendQuery(con,q)
   tryCatch(DBI::dbBind(x,list("demo-o1")),finally=DBI::dbClearResult(x))
 },error=identity)
 cat("FIREBIRD_GENERIC_PROBE_EXPECTED",if(inherits(generic,"error")) "refused" else "returned","\n")
},finally=DBI::dbDisconnect(con))
