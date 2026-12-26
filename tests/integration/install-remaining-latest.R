engine <- Sys.getenv("FHIRETL_QA_ENGINE")
stopifnot(engine %in% c("mariadb","clickhouse","h2"))
extra <- switch(engine,mariadb="RMariaDB",clickhouse="odbc",h2=c("rJava","RJDBC"))
install.packages(c("remotes","DBI","digest","jsonlite","RSQLite","xml2",extra))
if (engine=="mariadb") stopifnot(identical(as.character(packageVersion("RMariaDB")),"1.4.0"))
if (engine=="clickhouse") stopifnot(identical(as.character(packageVersion("odbc")),"1.7.2"))
if (engine=="h2") for (p in names(c(DBI="1.4.0",rJava="1.0-18",RJDBC="0.2-10"))) {
 versions <- c(DBI="1.4.0",rJava="1.0-18",RJDBC="0.2-10")
 if (!identical(packageDescription(p)[["Version"]],versions[[p]]))
   remotes::install_version(p,version=versions[[p]],upgrade="never")
 stopifnot(identical(packageDescription(p)[["Version"]],versions[[p]]))
}
pins <- c(fhirviews=Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"),fhircore=Sys.getenv("FHIRETL_EXPECT_FHIRCORE_SHA"),fhirbuild=Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"))
for (p in names(pins)) {
 remotes::install_github(paste0("f-slg/",p),ref=pins[[p]],dependencies=NA,upgrade="never",build_vignettes=FALSE,auth_token=Sys.getenv("GITHUB_PAT"))
 stopifnot(identical(packageDescription(p)[["RemoteSha"]],pins[[p]]))
 cat("Exact candidate",p,pins[[p]],as.character(packageVersion(p)),"\n")
}
