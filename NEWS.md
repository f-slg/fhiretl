# fhiretl 0.0.0.9000 (development)

- Introduce a local NDJSON-to-SQLite snapshot pipeline, using strict
  SQL on FHIR ViewDefinition evaluation from fhirviews.
- Stage rows and publish the managed destination and its manifest within
  one transaction; identical current snapshots return unchanged.
- Refuse unmanaged destinations and require explicit replacement permission.
- Record ordered source SHA-256s, view identity, version, counts and commit time.
- Include synthetic fixtures, failure/retry tests and CI matrix configuration.
- Bulk Data, incremental sync, quarantine routing and other destinations are planned.

- Add a compatibility branch CI lane pinned to fhirviews PR #49 candidate
  672ada20e29a878cd34ea05a5efcc4d6674c1f09; keep CRAN dependency compatibility.
- Add a 143-type common-element projection/persistence smoke gate based on a
  frozen registry, mixed-resource reference/Quantity/filter test, and exact
  Git SHA provenance when available. No resource-level profile validation or
  complete element coverage is claimed.

- Introduce experimental etl_stream_dbi() with a no-SQL dry-run default,
  driver-bound scalar parameters, bounded DBI fetch and redacted failures.
  Add a SQLite synthetic test and a driver-specific FHIR destination ADR;
  other connectors and outbound FHIR delivery remain planned.
