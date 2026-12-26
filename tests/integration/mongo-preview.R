library(fhiretl)
stopifnot(Sys.getenv("FHIRETL_MONGO_TEST") == "1")
m <- mongolite::mongo("fictional", db = "fixture", url = "mongodb://127.0.0.1:27017")
m$insert(c(
  '{"_id":{"$oid":"1234567890abcdef12345678"},"weight":{"$numberDecimal":"72.00"},"time":{"$date":"2026-01-01T00:00:00.123Z"},"ignored":"not-projected"}',
  '{"_id":{"$oid":"1234567890abcdef12345679"},"weight":{"$numberDecimal":"73.20"},"time":{"$date":"2026-01-02T00:00:00.456Z"}}'))
mapping <- fhirbuild::build_mapping("Observation",
  fields = c(id = "_id", "valueQuantity.value" = "weight", effectiveDateTime = "time"),
  constants = list(status = "final", "code.coding[0].system" = "http://loinc.org",
                   "code.coding[0].code" = "29463-7", "valueQuantity.unit" = "kg"))
cols <- c("_id" = "oid", weight = "decimal", time = "date")
plan <- etl_preview_mongo(m, cols, mapping)
stopifnot(plan$status == "dry-run")
a <- etl_preview_mongo(m, cols, mapping, batch_size = 1L, max_rows = 2L,
                      dry_run = FALSE, include_bundle = TRUE)
stopifnot(a$manifest$resources == 2, a$batches == 2L,
          grepl("72.00", a$bundle_json, fixed = TRUE),
          grepl("73.20", a$bundle_json, fixed = TRUE),
          grepl("1234567890abcdef12345678", a$bundle_json, fixed = TRUE),
          grepl("2026-01-01T00:00:00.123Z", a$bundle_json, fixed = TRUE),
          !grepl("not-projected", a$bundle_json, fixed = TRUE))
b <- etl_preview_mongo(m, cols, mapping, batch_size = 2L, max_rows = 2L,
                      dry_run = FALSE, previous = a$manifest)
stopifnot(b$reconciliation == "identical")
err <- tryCatch(etl_preview_mongo(m, cols, mapping, max_rows = 1L, dry_run = FALSE),
                error = identity)
stopifnot(inherits(err, "fhiretl_error"))
# Numeric Double without a Decimal128 wrapper is rejected, not coerced.
m$insert('{"_id":{"$oid":"1234567890abcdef12345680"},"weight":72.00,"time":{"$date":"2026-01-01T00:00:00Z"}}')
err <- tryCatch(etl_preview_mongo(m, cols, mapping, max_rows = 3L, dry_run = FALSE),
                error = identity)
stopifnot(inherits(err, "fhiretl_error"), grepl("wrapper", conditionMessage(err)))
cat("MongoDB", m$run('{"buildInfo":1}')$version, "mongolite", as.character(packageVersion("mongolite")),
    "ObjectId, Decimal128 scale, UTC date, projection, limits, replay and Double rejection: PASS\n")
m$disconnect()
