# fhiretl 0.0.0.9000 (development)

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
