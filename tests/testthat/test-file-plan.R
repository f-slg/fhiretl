test_that("file preview planning does not execute optional DuckDB or read payload", {
  f <- tempfile(fileext=".csv")
  on.exit(unlink(f),add=TRUE)
  # The dry-run does not parse CSV content, open a driver or run SQL.
  writeLines(c("this is deliberately not a CSV header","synthetic"),f)
  plan <- etl_preview_file(f,NULL,c(id="id"))
  expect_identical(plan$status,"dry-run")
  expect_identical(plan$format,"csv")
  expect_identical(plan$target_fhir_version,"4.0.1")
  expect_equal(plan$physical_bytes, file.info(f)$size)
  expect_match(plan$projection_sha256,"^[a-f0-9]{64}$")
  expect_false(any(grepl(f,unlist(plan),fixed=TRUE)))
  expect_error(etl_preview_file("https://example.invalid/private.csv",NULL,c(id="id")),
               class="fhiretl_error")
  expect_error(etl_preview_file(paste0(f,"*"),NULL,c(id="id")),class="fhiretl_error")
  expect_error(etl_preview_file(f,NULL,c(id="id"),max_file_bytes=1L),"byte limit")
  expect_error(etl_preview_file(f,NULL,c(id="id"),max_rows=100001L),"row bounds")
  expect_error(etl_preview_file(f,NULL,c(id="id",ID="other")),"unique output")
  expect_error(etl_preview_file(f,NULL,c(id="id"),utc_columns="unknown"),"UTC output subset")
  expect_error(etl_preview_file(f,NULL,c(id="id"),dry_run=NA),"preview mode")
  expect_error(etl_preview_file(f,NULL,c(id="id"),expected_engine_shas=c(fhirviews="invalid")),
               "40 hexadecimal")
})

test_that("Windows paths with r or n after a backslash are not refused", {
  skip_on_os(c("mac","linux","solaris"))
  d <- file.path(tempfile("files-"),"runner","notes")
  dir.create(d,recursive=TRUE)
  on.exit(unlink(dirname(dirname(d)),recursive=TRUE),add=TRUE)
  f <- file.path(d,"new.csv")
  writeLines("id",f)
  plan <- etl_preview_file(gsub("/","\\",f,fixed=TRUE),NULL,c(id="id"))
  expect_identical(plan$status,"dry-run")
})
