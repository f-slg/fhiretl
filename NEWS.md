# fhiretl 0.0.0.9000 (development)

- Prevent snapshot replacement from deleting dependent rows through a SQLite
  foreign key to the destination or checkpoint table. Check declared column
  types even on empty tables and refuse
  temporary objects that shadow managed names. Detect generated columns,
  guard dependent SQL views, verify checkpoint writes and hash rows in
  explicit rowid order even when SQLite reverses unordered scans.
- Identify the installed JavaScript evaluator by SHA-256 when available.
  A development version number alone can cover different reference rules.
- Reject repeated JSON keys, raw or escaped NUL, unpaired surrogates and
  invalid UTF-8 before projection, including in gzip files. The new input
  policy limits each decompressed line to 16 MiB and nesting to 128 levels.
  Existing snapshots need one explicit replacement.
- Add `server` to `etl_run()` to scope reference keys to one source with a
  server-aware fhirviews. Record the scope hash and timezone. Roll back
  ambiguous multi-server joins reported by the engine without a scope.
- Store a SHA-256 of the loaded rows in the checkpoint (`content_sha256`) and
  compare it on every run, so rows edited by hand are no longer reported as
  "unchanged". Snapshots made before this change need `replace = TRUE` once.
- Replace a table that is used by an SQL view; it failed before.
- Do not open input lines that are file paths or URLs.
- Reject lines with data after a NUL byte; that data was dropped in silence.
- Read UTF-8 files in sessions with any locale.
- Include the session time zone in the run identity, because dates without a
  zone are compared in it. Snapshots made before this change
  need `replace = TRUE` once.

- Introduce a local NDJSON-to-SQLite snapshot pipeline, using strict
  SQL on FHIR ViewDefinition evaluation from fhirviews.
- Stage rows and publish the managed destination and its manifest within
  one transaction; identical current snapshots return unchanged.
- Refuse unmanaged destinations and require explicit replacement permission.
- Record ordered source SHA-256s, view identity, version, counts and commit time.
- Include synthetic fixtures, failure/retry tests and CI matrix configuration.
- Bulk Data, incremental sync, quarantine routing and other destinations are planned.
