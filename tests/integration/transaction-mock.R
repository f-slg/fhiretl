library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_MOCK_DESTINATION") == "1")
root <- "http://127.0.0.1:8765"
run <- function(path, conditional = FALSE, execute = TRUE, extra_root = FALSE) {
  base <- paste0(root, "/", path)
  url <- if (conditional) "Patient?identifier=https%3A%2F%2Fexample.invalid%2Fids%7Cdemo" else "Patient/demo"
  resource <- list(resourceType = "Patient", id = "demo")
  if (conditional) resource$identifier <- list(list(system = "https://example.invalid/ids", value = "demo"))
  bundle_obj <- list(resourceType = "Bundle", type = "transaction",
    entry = list(list(fullUrl = paste0(base, "/Patient/demo"),
      resource = resource,
      request = list(method = "PUT", url = url, ifMatch = 'W/"1"'))))
  if (extra_root) bundle_obj$text <- list(div = 'SYNTHETIC_SECRET')
  bundle <- jsonlite::toJSON(bundle_obj, auto_unbox = TRUE)
  etl_transaction_preview(bundle, base, execute = execute)
}
stopifnot(run("dry", execute = FALSE)$status == "dry-run")
extra <- tryCatch(run("extraneous", extra_root = TRUE), error = identity)
stopifnot(inherits(extra, "fhiretl_error"))
a <- run("ok")
stopifnot(a$status == "mock-reconciled", a$post_attempts == 1L,
          a$entries_response[[1]]$identity_matches,
          a$entries_response[[1]]$outcome_counts[["warning"]] == 1L,
          !grepl("SYNTHETIC_SECRET", paste(unlist(a), collapse = " ")))
stopifnot(run("conditional", conditional = TRUE)$status == "mock-reconciled")
stopifnot(run("unsupported")$status == "capability-blocked")
stopifnot(run("nosentinel")$status == "capability-blocked")
stopifnot(run("partialmeta")$status == "capability-blocked")
for (path in c("partialstatus", "partiallocation", "partialentry", "partialresponse"))
  stopifnot(run(path)$status == "uncertain-reconcile")
stopifnot(run("nonjson")$status == "uncertain-reconcile")
stopifnot(run("nocond", conditional = TRUE)$status == "capability-blocked")
stopifnot(run("retry")$metadata_attempts == 2L)
e <- run("reject")
stopifnot(e$status == "rejected-review", e$outcome_counts[["error"]] == 1L,
          !grepl("SYNTHETIC_SECRET", paste(unlist(e), collapse = " ")))
stopifnot(run("wrong")$status == "uncertain-reconcile")
stopifnot(run("ambiguous")$status == "uncertain-reconcile")
stopifnot(run("redirect")$status == "uncertain-reconcile")
stats <- httr2::resp_body_json(httr2::req_perform(httr2::request(paste0(root, "/stats"))))
stopifnot(all(unlist(stats$posts) == 1L), is.null(stats$posts[["/escaped"]]),
          is.null(stats$posts[["/dry"]]), is.null(stats$posts[["/extraneous"]]), is.null(stats$posts[["/unsupported"]]),
          is.null(stats$posts[["/nocond"]]), is.null(stats$posts[["/nosentinel"]]), is.null(stats$posts[["/partialmeta"]]), stats$metadata[["/retry"]] == 2L)
cat("Loopback HTTP mock: dry-run, capability gates, If-Match/conditional PUT, response identity, OperationOutcome redaction, GET retry and no POST retry/redirect: PASS\n")
