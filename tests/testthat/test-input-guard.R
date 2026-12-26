test_that("raw scanner rejects NUL and duplicate object keys before checkpoint", {
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  view <- system.file("extdata","patients-view.json",package="fhiretl")
  good <- '{"resourceType":"Patient","id":"DEMO-P","gender":"female"}'
  bad <- list(
    charToRaw('{"resourceType":"Patient","id":"DEMO-P","i\\u0064":"DEMO-Q"}'),
    charToRaw('{"resourceType":"Patient","id":"DEMO-P","name":[{"family":"a","family":"b"}]}'),
    c(charToRaw(good),as.raw(0),charToRaw("junk\n")),
    c(charToRaw('{"resourceType":"Patient","id":"DEMO'),as.raw(0),charToRaw('-P"}\n')),
    c(charToRaw('{"resourceType":"Patient","id":"'),as.raw(255),charToRaw('"}\n')))
  for (compressed in c(FALSE,TRUE)) for (bytes in bad) {
    f <- tempfile(fileext=if (compressed) ".ndjson.gz" else ".ndjson")
    h <- if (compressed) gzfile(f,"wb") else file(f,"wb")
    writeBin(bytes,h);close(h)
    err <- tryCatch(etl_run(f,view,con,"input_guard"),error=identity)
    unlink(f)
    expect_s3_class(err,"fhiretl_error")
    expect_identical(err$phase,"input")
    expect_equal(err$line,1)
    expect_length(DBI::dbListTables(con),0)
    expect_null(etl_checkpoint(con,"input_guard"))
  }
  for (compressed in c(FALSE,TRUE)) {
    f <- tempfile(fileext=if (compressed) ".ndjson.gz" else ".ndjson")
    h <- if (compressed) gzfile(f,"wb") else file(f,"wb")
    text <- paste0(good,"\r\n", '{"resourceType":"Patient","id":"DEMO-Q","name":[{"family":"id","given":["id","id"]},{"family":"caf\\u00e9\\t"}]}')
    writeBin(charToRaw(text),h);close(h)
    result <- etl_run(f,view,con,"input_guard",replace=TRUE,batch_size=1L)
    expect_identical(result$status,"committed")
    expect_equal(result$manifest$resources,2)
    expect_identical(result$manifest$input_contract,"ndjson-r4-literal-unique-utf8-v1")
    expect_identical(etl_run(f,view,con,"input_guard",replace=TRUE,batch_size=1L)$status,"unchanged")
    unlink(f)
  }
})

test_that("scanner chunk boundary and decompressed line cap are explicit", {
  f <- tempfile(fileext=".ndjson.gz")
  on.exit(unlink(f),add=TRUE)
  h <- gzfile(f,"wb")
  writeBin(charToRaw("abc\r\ndef\nlonger"),h);close(h)
  got <- character()
  fhiretl:::.scan_ndjson(f,function(txt,line) got <<- c(got,txt),1L,
    max_line_bytes=6L,chunk_bytes=2L)
  expect_identical(got,c("abc\r","def","longer"))
  err <- tryCatch(fhiretl:::.scan_ndjson(f,function(txt,line) NULL,1L,
    max_line_bytes=5L,chunk_bytes=2L),error=identity)
  expect_s3_class(err,"fhiretl_error")
  expect_equal(err$line,3)
  expect_match(conditionMessage(err),"byte limit")
})
