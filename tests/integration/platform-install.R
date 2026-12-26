options(install.packages.check.source="no")
mode <- Sys.getenv("FHIRETL_PLATFORM_MODE")
is_minimum <- identical(mode,"minimum")
mandatory <- c("remotes","DBI","digest","jsonlite","RSQLite","testthat","xml2",
               "cli","httr2","rlang","V8")
install.packages(mandatory)
stopifnot(all(vapply(mandatory,requireNamespace,logical(1),quietly=TRUE)))
if (!is_minimum) {
  for (pkg in c("mongolite","duckdb","rJava","RJDBC")) {
    # On Windows/macOS prefer available R binaries, never force an expensive source build.
    try(install.packages(pkg,type="binary"),silent=TRUE)
  }
}
optional <- c("mongolite","duckdb","rJava","RJDBC")
for (pkg in optional)
  cat("PLATFORM_OPTIONAL",pkg,if (requireNamespace(pkg,quietly=TRUE)) as.character(packageVersion(pkg)) else "unavailable","\n")
try(install.packages("fhirviews"),silent=TRUE)
if (!requireNamespace("fhirviews",quietly=TRUE) ||
    !identical(as.character(packageVersion("fhirviews")),"0.5.1"))
  remotes::install_version("fhirviews",version="0.5.1",upgrade="never",dependencies=NA)
stopifnot(identical(as.character(packageVersion("fhirviews")),"0.5.1"))
cat("PLATFORM_R",R.version.string,"\n")
