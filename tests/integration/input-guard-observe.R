library(fhiretl)
stopifnot(as.character(packageVersion("fhirviews")) == "0.5.1")
mode <- Sys.getenv("FHIRETL_INPUT_GUARD_MODE", "enforce")
v <- system.file("extdata","patients-view.json",package="fhiretl")
obs <- list(resourceType="ViewDefinition", status="active", resource="Observation",
  select=list(list(column=list(list(name="id",path="id",type="id"),
    list(name="value",path="value.ofType(Quantity).value",type="decimal")))))
patient <- '{"resourceType":"Patient","id":"DEMO-P","gender":"female"}'
cases <- list(
 duplicate_id = '{"resourceType":"Patient","id":"DEMO-P","id":"DEMO-Q","gender":"female"}',
 duplicate_gender = '{"resourceType":"Patient","id":"DEMO-P","gender":"female","gender":"male"}',
 duplicate_type = '{"resourceType":"Patient","resourceType":"Observation","id":"DEMO-P"}',
 duplicate_nested = '{"resourceType":"Observation","id":"DEMO-O","status":"final","code":{"text":"synthetic"},"valueQuantity":{"value":12.50,"value":99.50}}',
 duplicate_escaped = '{"resourceType":"Patient","id":"DEMO-P","i\\u0064":"DEMO-Q"}',
 duplicate_array_object = '{"resourceType":"Patient","id":"DEMO-P","name":[{"family":"a","family":"b"}]}',
 unknown = '{"resourceType":"NotFHIR","id":"DEMO-X"}',
 nul_suffix = c(charToRaw(patient), as.raw(0), charToRaw("junk\n")),
 nul_gzip = c(charToRaw(patient), as.raw(0), charToRaw("junk\n")),
 nul_mid = c(charToRaw('{"resourceType":"Patient","id":"DEMO'), as.raw(0), charToRaw('-P"}\n')),
 abstract = '{"resourceType":"DomainResource","id":"DEMO-X"}',
 special = '{"resourceType":"Parameters","parameter":[]}',
 malformed = '{"resourceType":"Patient"',
 path_string = '"https://example.invalid/no.ndjson"',
 invalid_utf8 = c(charToRaw('{"resourceType":"Patient","id":"DEMO-P","name":[{"family":"'),as.raw(255),charToRaw('"}]}\n')),
 valid_lookalike = '{"resourceType":"Patient","id":"DEMO-P","name":[{"family":"id","given":["id","id"]},{"family":"id","given":["id"]}]}',
 valid_unicode_control = '{"resourceType":"Patient","id":"DEMO-P","name":[{"family":"line\\nfeed\\t\\u2028caf\\u00e9"}]}',
 valid_crlf = paste0(patient,"\r\n"),
 valid_no_final_lf = patient,
 valid_gzip = paste0(patient,"\n"),
 valid_known_nonmatching = '{"resourceType":"Observation","id":"DEMO-O"}')
valid <- startsWith(names(cases),"valid_")
for (k in seq_along(cases)) {
  nm <- names(cases)[k]
  compressed <- grepl("gzip",nm)
  f <- tempfile(fileext=if (compressed) ".ndjson.gz" else ".ndjson")
  h <- if (compressed) gzfile(f,"wb") else file(f,"wb")
  bytes <- cases[[k]]
  if (is.character(bytes)) bytes <- charToRaw(bytes)
  writeBin(bytes,h);close(h)
  con <- DBI::dbConnect(RSQLite::SQLite(),":memory:")
  result <- tryCatch(etl_run(f, if (nm=="duplicate_nested") obs else v, con,"test_input"), error=identity)
  accepted <- !inherits(result,"error")
  checkpoint <- !is.null(etl_checkpoint(con,"test_input"))
  tables <- DBI::dbListTables(con)
  cat(sprintf("INPUT_GUARD %s accepted=%s checkpoint=%s tables=%d\n",nm,accepted,checkpoint,length(tables)))
  if (!accepted) stopifnot(!checkpoint, length(tables)==0L)
  DBI::dbDisconnect(con);unlink(f)
  if (mode=="enforce") stopifnot(accepted==valid[k], checkpoint==valid[k])
}
