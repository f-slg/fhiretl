library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_MONGO_TEST") == "1")
m <- mongolite::mongo("fictional_budget", db = "fixture", url = "mongodb://127.0.0.1:27017")
tryCatch({
  m$insert(data.frame(id = c("demo-a", "demo-b"), marker = rep(paste(rep("x", 200), collapse = ""), 2)))
  map <- fhirbuild::build_mapping("Patient", fields = c(id = "id"))
  cols <- c(id = "text", marker = "text")
  limits <- c(field = 1000, document = 1000, batch = 1000, total = 1000)
  expected <- c(fhirbuild = Sys.getenv("FHIRETL_EXPECT_FHIRBUILD_SHA"),
                fhirviews = Sys.getenv("FHIRETL_EXPECT_FHIRVIEWS_SHA"))
  run <- function(limits, batch_size = 2L) etl_preview_mongo(m, cols, map,
        batch_size = batch_size, dry_run = FALSE, byte_limits = limits, expected_engine_shas = expected)
  for (kind in c("field", "document", "batch", "total")) {
    lim <- limits
    lim[[kind]] <- if (kind %in% c("field", "document")) 100 else 300
    res <- tryCatch(run(lim, if (kind == "total") 1L else 2L), error = identity)
    stopifnot(inherits(res, "fhiretl_error"), res$phase == "budget")
  }
  result <- run(limits)
  stopifnot(result$manifest$resources == 2, result$source_payload_bytes > 400)
  stopifnot(m$count() == 2)
  cat("MongoDB oversized field/document/batch/total all fail closed; exact SHA pin and bounded retry: PASS\n")
}, finally = m$disconnect())
