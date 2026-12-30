# fhiretl 0.0.0.9000 (development)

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
