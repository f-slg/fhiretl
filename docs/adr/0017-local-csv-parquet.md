# Experimental local CSV/Parquet source adapter

Exact optional DuckDB 2.0.1 driver, private in-memory connection, no Dux UI,
S3, remote files or production writes. One caller-specified local regular file,
canonical path and no URL/glob; bound read paths and bound single-file SQL
allowlist. Disable external access, extension autodownload/autoload,
community extensions, spill directory; lock settings. Probe exact capabilities
[51993170623](https://github.com/f-slg/fhiretl/actions/runs/51993170623)
verified bound allowlist, refusal of second local path, CSV/Parquet prepared
reads and exact DECIMAL/BIGINT/UTC casts without ICU extension. This is not
sandboxing an untrusted native library or guarantees about all memory.

Explicit unique ASCII projection, no caller SQL. CSV simple unquoted comma
header, strict UTF-8/NUL checks and exact VARCHAR parsing; duplicate/malformed
headers rejected, null projected field refused, explicitly declared Z datetime
columns validated. Parquet flat schema only, exact supported scalar types;
timestamps only UTC logical milliseconds/microseconds, native epoch conversion
avoids locale/ICU dependence; reject floating, nested, naive timestamps.
Physical file cap 16 MiB default/64 MiB hard cap; row/byte limits from existing
DBI preview; ordering can allocate before fetch and compressed physical bytes
do not bound decompressed memory. File bytes fingerprinted before and after
preview; immutable sources required. No implicit load or server destination.
Replay source format/projection and SHA tracked; same output but changed
source bytes is reported source-changed. No clinical or semantic validation.
Use only authorized synthetic files. Source verification is separate from new DB
engine count. See [DuckDB security](https://duckdb.org/docs/stable/operations_manual/securing_duckdb/overview),
[CSV reader](https://duckdb.org/docs/data/csv/overview),
[Parquet metadata](https://duckdb.org/docs/current/data/parquet/metadata).

## Changes when moved onto 0.2.0 (1 January 2027)

- CSV format detection is off (`auto_detect=false`, explicit columns,
  `comment=''`). With detection, DuckDB 2.0.1 took rows starting with `#` as
  comments: a file with three rows returned one, without any error. The
  runtimes below have this defect.
- Paths with `r` or `n` after a backslash (`C:\Users\runneradmin`) are accepted;
  they were refused as line breaks.
- Byte refusals of a CSV no longer mention NDJSON.
- The two integration scripts are now `tests/testthat/test-file-preview.R`. They
  run in the ordinary check where duckdb 2.0.1 is installed.

Commit `b9c6e30`, [CI 53169804460](https://github.com/f-slg/fhiretl/actions/runs/53169804460):
R-CMD-check without errors, warnings or notes on Windows, macOS and Linux with
duckdb 2.0.1. R 4.1 also passes, without duckdb and without these tests.

## Earlier evidence (draft #22, before those changes)

Exact verified runtime dd422a3d47d992d26ce29c87cd0d65b78bb2b417 [CI 51993576967](https://github.com/f-slg/fhiretl/actions/runs/51993576967): 2 Patient CSV + 2 Observation Parquet, exact integer/decimal/UTC text, replay, unchanged file hashes. 15 negative source/schema/limit cases refused; 75 existing SQLite and 62 strict NDJSON assertions all passed. The registry now counts these as two file-preview routes, not additional database engines. Subsequent gate adds source-changed replay, duplicate identity and raw-byte CSV regressions.

Final exact tested source `13cd2b4b2d8e78b2309a327552a3675203e1f163` [CI 51994081254](https://github.com/f-slg/fhiretl/actions/runs/51994081254) passed synthetic CSV and Parquet, 18 refusal cases including duplicate resource identity, raw NUL and invalid UTF-8 CSV, explicit null/invalid datetime/naive/double/nested schemas, local path/row/byte constraints. Reordered file bytes with same graph reported source-changed; redacted dry-run passed. 75 SQLite +62 strict NDJSON +261 registry assertions passed without warnings/errors/skips. Previous exact capability probe showed unrelated path refusal. Optional file route only, not additional DB engine, production destination or full CRAN preflight. No assets uploaded.
