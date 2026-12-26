# ADR 0006 — preview payload budgets and optional exact engine handshake

Both offline preview adapters enforce configurable positive byte bounds for
individual field, row/document, batch and total **before retaining sources**
for global graph construction. Defaults are 1 MiB field, 2 MiB row/document,
8 MiB batch and 64 MiB total. DBI metric uses UTF-8 text byte counts and fixed
primitive storage widths; no scalar coercion and no arbitrary list/matrix/factor
columns. Mongo measures raw Extended JSON UTF-8 document, batch and total bytes,
and decoded scalar field text. Returned source_payload_bytes tracks the
respective metric. Limits fail closed; no partial manifest or destination write.

These are payload budgets, not strict heap limits. The driver fetches a batch
before package checks; a single oversized row or driver prefetch may allocate
more memory first. Data frame overhead, R strings, BSON wrappers, mapping
constants, graph and output JSON are not included in source payload metric.
A byte-limited streaming driver and external staging are needed before large
institutional workloads. Query/filter is trusted input and a least-privilege
source role is required. Mongo relaxed Extended JSON wrappers can collide with
literal BSON subdocuments with dollar-prefixed keys: this candidate checks the
wrapper shape, not BSON type provenance; future server-side projection/type
metadata checks must resolve that ambiguity before production.

The preview checks required fhirbuild public exports before a source read.
Callers can specify exact 40-digit fhirbuild/fhirviews Git SHA(s), each validated
against installed package metadata before execution. Without pins the supported
API is checked, not claimed semantically identical across versions; a dry-run
only validates pin syntax. CI uses exact pinned upstream commits. This is not
cryptographic package verification. Cross-facility identity mapping remains
deferred: trusted source namespace + exact FHIR version + resource logical
identity and version (fhircore scoped identity contract), with cross-source
ambiguity quarantined and explicit 1-to-many/many-to-one reconciliation.
