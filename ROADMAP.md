# Engineering roadmap

This roadmap describes acceptance gates, not delivered features.
Prioritize correctness and independently reproducible measurements over
feature count. No changes to fhirviews are required for this preview.

| Milestone | Planned capabilities | Acceptance evidence |
|---|---|---|
| 0.1 local snapshot stability | SQLite typed staging, manifest and explicit replacement | R CMD check on three OSes; synthetic failure injection covering read, stage, reconcile and commit; immutable inputs and concurrent writer behavior documented; independent user reproduces example. |
| 0.2 durable extraction | Local snapshot store, checkpoint/resume by immutable partition, manifest versioning, gzip/Parquet, SQLite and DuckDB adapters | Transaction or write-once partition across each adapter; interrupted runs never publish partial outputs; replay matches full fresh pipeline; hashes and counts measured. |
| 0.3 FHIR sources | R4 REST paging with stable watermark and overlap, Bulk Data export and download via fhirviews | Local HAPI plus synthetic Bulk Data fixture; pagination duplicates, expired exports, deleted resources, throttling, partial failures; retry caps and no credential leakage. Explicit security model. |
| 0.4 incremental destination contracts | Stable resource identity/history, configurable declared row keys, version-aware upsert, tombstones, rejected/unknown events | Differential test full rebuild vs incremental over generated event sequences; uncertain identity never silently collapsed; deletion propagation tested. |
| 0.5 observability and governance | Structured events, persisted lineage, schema drift approval, redacted diagnostics, quarantine and counts | Reconciliation checks accepted/rejected/skipped rows and resources with reason; logs contain no clinical payload by default; verify configurable access and retention controls. |
| 0.6 bidirectional orchestration | Synthetic DBI source and fhirbuild map integration, explicit dry-run, FHIR transaction write option | Confirmed resource/profile processing, referential integrity, conditional-create/update and rollback/error behavior against local HAPI; no remote writes enabled by default. |
| 1.0 evidence and dissemination | Stable API, versioned manifests, benchmark harness, independently reviewed deployment guidance | Compare equal workloads and schema/rows with established tools on pinned versions, report throughput, memory, storage and recovery, disclose limitations; public documentation and external pilot. |

Potential benchmark comparators (different deployment scales): [Google FHIR Data
Pipes](https://github.com/ohs-foundation/fhir-data-pipes), [Pathling](https://pathling.csiro.au/),
[FlatQuack](https://github.com/gotdan/flatquack), [FHIR4DS](https://github.com/fhir4ds/fhir4ds).
They are comparison references, not claims of superiority. Reuse SQL on FHIR
ViewDefinitions for output equivalence where supported. A conformance report
for the underlying fhirviews engine does not certify this orchestration layer.

### Minimum benchmark design

- Generated mixed FHIR resources, including incomplete fields, repeated
  elements and UTF-8 text; publish seed, generator and input hashes.
- Same input files, ViewDefinition, emitted row semantics and output type
  across tools; compare counts and deterministic normalized row hashes first.
- Cold/warm startup distinguished; median and dispersion over at least five
  independent repetitions; document hardware, R and dependency versions.
- Measure wall time, peak RSS, output bytes and failure recovery time.
- Report cases inapplicable to a comparator, rather than filling a score
  with a zero or asserting universal superiority.
