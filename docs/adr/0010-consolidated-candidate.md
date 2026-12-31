# ADR 0010 — Consolidate verified development candidates

The candidate is based on exact PR10 head 385125d9dcca64ee25d2b4105e73b3f96eee09ff,
whose ancestor PR7 head 182bf872ccfc0873a0d487384e7444d93c758f78 already contains
the typed digest, literal parsing, mock-only transport, byte budget and engine
handshake. Experiment PR8 and PR9 derive from PR7 and change only CI, lab scripts
and documentation; their exact scripts and ADRs are included without importing
new conflicting runtime APIs. New DESCRIPTION version 0.1.0.9000 distinguishes
this candidate.

Upstream pins remain fhirviews 672ada20e29a878cd34ea05a5efcc4d6674c1f09
and fhirbuild 0b63846e376386d972b1b949d51a46e2ad242637. Do not switch to another
same-version fhirbuild candidate until compatibility is independently tested.

One consolidated candidate CI job rechecks R CMD check, PostgreSQL, DuckDB,
MariaDB, MySQL, MongoDB and the synthetic loopback mock with disposable
services. Prior scale and HAPI runs remain evidence at their exact commits;
they are not automatically rerun on this branch. Historical branch-specific
workflows remain for the prior drafts. No artifacts, cache or paid services.
No production destination/API enabled and no merge authorized.

Pending gates: public dependency release and cross-platform consolidated
test, strict transport-level byte limits, role-protected source and checkpoints,
canonical BSON type metadata, multi-institution trusted identities, remote
transaction authorization and uncertain-result reconciliation, independent
profile/terminology validation and fair benchmarking.


## Dependency regression update

Upgrade to exact consolidated fhirbuild aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3 (0.2.0.9000),
install exact optional fhircore 05c2a73b8d82678a2fbaabf9ca66baee63d4e351 (0.0.0.9000), retain
fhirviews 672ada20e29a878cd34ea05a5efcc4d6674c1f09. No shared version
assumptions. Historical HAPI/source evidence remains on original pins. The
light dependency regression checks package and actual PostgreSQL, including
registry and mock gates; full source matrix is opt-in to avoid duplicate large
runs. ClickHouse source integration and docs from exact 993a7ff382f08ec0511007030ab2afe81e57c379
are copied as previous dedicated ODBC synthetic evidence (not a new package
check, no prepared binding claim); H2 remains planned. The registry is static,
not a universal DB driver or execution permission.

H2/RJDBC native prepared-at-send characterization passed separately at run
51979315804, but direct fhiretl DBI binding failed before callback; H2 stays
planned until a dedicated strategy is developed and tested. No new H2 driver
or runtime code copied into this candidate.
