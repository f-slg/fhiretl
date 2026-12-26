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
