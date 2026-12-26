test_that("document projection retains only explicit supported BSON values", {
  columns <- c("_id" = "oid", amount = "decimal", time = "date")
  good <- '{"_id":{"$oid":"1234567890abcdef12345678"},"amount":{"$numberDecimal":"72.00"},"time":{"$date":"2026-01-01T00:00:00.123Z"}}'
  d <- fhiretl:::.mongo_frame(good, columns)
  expect_identical(d[["_id"]], "1234567890abcdef12345678")
  expect_identical(d$amount, "72.00")
  expect_identical(d$time, "2026-01-01T00:00:00.123Z")
  expect_error(fhiretl:::.mongo_frame('{"amount":72.00}', c(amount = "decimal")), "wrapper")
  expect_error(fhiretl:::.mongo_frame('{"amount":{"$numberDecimal":"NaN"}}', c(amount = "decimal")), "finite")
  expect_error(fhiretl:::.mongo_frame('{"amount":null}', c(amount = "decimal")), "Missing or null")
  expect_error(fhiretl:::.mongo_frame('{}', c(amount = "decimal")), "object|Missing")
  expect_error(fhiretl:::.mongo_frame('{"amount":[1,2]}', c(amount = "decimal")), "wrapper")
})
