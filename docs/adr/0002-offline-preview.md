# ADR 0002 – bounded DBI → fhirbuild preview

A DBI connection with read-only permissions, trusted SELECT, stable ordering and
explicit mapping are required. The default dry run sends no SQL. Explicit read
mode fetches batches, retains them as fhirbuild source groups, and constructs one
bounded global graph. This avoids per-batch blind spots for duplicate identities
and graph checks. It is O(max_rows) memory, not unbounded input or a sink.

Reconciliation is over unique resource identity set and exact collection JSON,
which preserves decimal scale; engine identities are recorded separately. A
previous manifest is a snapshot comparison, not a checkpoint or proof of server
delivery. The caller must protect digests as sensitive metadata. No raw rows in
manifest; JSON opt-in only. No endpoint, credential, server write or network FHIR
operation. Future multi-table graph, source checkpoints, transactional HAPI
handoff, remote reconciliation and further drivers remain separate gates.

Pinned integration: fhirviews 672ada20e29a878cd34ea05a5efcc4d6674c1f09,
fhirbuild 0b63846e376386d972b1b949d51a46e2ad242637; isolated PostgreSQL 16.8.
