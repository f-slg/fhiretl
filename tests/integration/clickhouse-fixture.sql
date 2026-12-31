-- Data and credentials below are fictional and only used by disposable public CI.
CREATE DATABASE fixture;
CREATE TABLE fixture.fictional
  (id String, big UInt64, large_decimal Decimal(22,2), weight Decimal(8,2), event_date Date)
  ENGINE=MergeTree ORDER BY id;
INSERT INTO fixture.fictional
  SELECT 'demo-o0', toUInt64('1'), toDecimal128('1.00',2), toDecimal32('1.00',2), toDate('2026-01-14')
  UNION ALL SELECT 'demo-o1', toUInt64('9007199254740993'), toDecimal128('9007199254740993.01',2), toDecimal32('72.00',2), toDate('2026-01-15')
  UNION ALL SELECT 'demo-o2', toUInt64('18446744073709551615'), toDecimal128('9007199254740995.02',2), toDecimal32('73.20',2), toDate('2026-01-16');
CREATE ROLE fhiretl_fixture_read;
GRANT SELECT ON fixture.fictional TO fhiretl_fixture_read;
CREATE USER fixture_reader IDENTIFIED WITH sha256_password BY 'synthetic-reader-only'
  SETTINGS readonly=2, max_result_rows=1000, max_result_bytes=1048576,
  result_overflow_mode='throw', max_execution_time=10;
GRANT fhiretl_fixture_read TO fixture_reader;
SET DEFAULT ROLE fhiretl_fixture_read TO fixture_reader;
