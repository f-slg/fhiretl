test_that("transaction plan stays offline, validates version, URL and If-Match", {
  base <- "https://example.invalid/fhir"
  transaction <- '{"resourceType":"Bundle","type":"transaction","entry":[{"fullUrl":"https://example.invalid/fhir/Patient/demo","resource":{"resourceType":"Patient","id":"demo"},"request":{"method":"PUT","url":"Patient/demo","ifMatch":"W/\\"1\\""}}]}'
  p <- etl_transaction_preview(transaction, base)
  expect_identical(p$status, "dry-run")
  expect_equal(p$post_attempts, 0)
  expect_error(etl_transaction_preview(transaction, base, execute = TRUE), "loopback")
  expect_error(etl_transaction_preview(transaction, "http://example.invalid/fhir"), "HTTPS")
  expect_error(etl_transaction_preview(transaction, base, target_fhir_version = "R5"), "Only FHIR R4")
  expect_error(etl_transaction_preview(sub('"ifMatch":', '"unexpected":', transaction, fixed = TRUE), base), "If-Match")
  expect_error(etl_transaction_preview(sub('"PUT"', '"POST"', transaction, fixed = TRUE), base), "PUT")
  expect_error(etl_transaction_preview(sub('"Patient/demo"', '"Patient/other"', transaction, fixed = TRUE), base), "identity PUT")
  expect_error(etl_transaction_preview(sub('"id":', ' "idExtra":', transaction, fixed = TRUE), base), "identity")
  expect_error(etl_transaction_preview(sub('"entry":', '"entryExtra":', transaction, fixed = TRUE), base), "transaction")
  expect_error(etl_transaction_preview(sub('"id":"demo"', '"id":"demo","id":"other"', transaction, fixed = TRUE), base), "unique")
})

test_that("paths and URLs are never interpreted as JSON input", {
  path <- tempfile()
  writeLines('{"resourceType":"Bundle","type":"transaction"}', path)
  on.exit(unlink(path), add = TRUE)
  expect_error(etl_transaction_preview(path, "https://example.invalid/fhir"), "literal object")
  expect_error(etl_transaction_preview("https://example.invalid/fake", "https://example.invalid/fhir"),
               "literal object")
})
