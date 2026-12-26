library(fhiretl)
args <- commandArgs(TRUE); mode <- args[[1]]; directory <- args[[2]]
stopifnot(Sys.getenv("FHIRETL_PERSISTENT_SYNTHETIC")=="1")
fail <- function(pattern) {
 e <- tryCatch(etl_incremental_file_checkpoint(directory),error=identity)
 stopifnot(inherits(e,"fhiretl_error"),grepl(pattern,conditionMessage(e),ignore.case=TRUE))
}
if(mode=="journal") {
 path <- file.path(directory,"ledger.sqlite-journal")
 stopifnot(file.exists(path),identical(system2("/usr/bin/stat",c("--format=%h","--",shQuote(path)),stdout=TRUE),"2"))
 fail("Hard links")
 stopifnot(file.exists(path)) # refused before SQLite open/recovery
 cat("HOT_JOURNAL_HARDLINK_REFUSED actual nlink=2; no journal recovery while linked\n")
} else if(mode=="owner-create") {
 cp <- etl_incremental_file_create(directory)
 stopifnot(cp$initialized,cp$events==0L)
 path <- file.path(directory,"ledger.sqlite")
 meta <- get(".inc_file_stat",asNamespace("fhiretl"))(path,system2("/usr/bin/id","-u",stdout=TRUE),"file")
 stopifnot(meta$links=="1")
 cat("NORMAL_PRIVATE_OWNER_AND_SINGLE_LINK PASS\n")
} else if(mode=="owner") {
 path <- file.path(directory,"ledger.sqlite")
 uid <- system2("/usr/bin/id","-u",stdout=TRUE)
 owner <- system2("/usr/bin/stat",c("--format=%u","--",shQuote(path)),stdout=TRUE)
 stopifnot(!identical(uid,owner))
 fail("effective UID ownership")
 cat("ACTUAL_FILE_OWNER_MISMATCH_REFUSED foreign numeric UID\n")
} else if(mode=="owner-dir") {
 uid <- system2("/usr/bin/id","-u",stdout=TRUE)
 owner <- system2("/usr/bin/stat",c("--format=%u","--",shQuote(directory)),stdout=TRUE)
 stopifnot(!identical(uid,owner))
 fail("effective UID ownership")
 cat("ACTUAL_DIRECTORY_OWNER_MISMATCH_REFUSED foreign numeric UID\n")
} else stop("unknown mode")
