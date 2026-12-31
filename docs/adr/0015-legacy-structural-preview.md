# ADR 0015 — restricted DSTU2, STU3 and R6 snapshot source previews

Extends the separate version-aware offline synthetic path from the verified
R4B/R5 draft using exact official model manifests and shared fhircore/fhirbuild
structural APIs. DSTU2 1.0.2 Patient common fields and Observation valueString/
comments and legacy status; STU3 3.0.2 Patient common fields and Observation
valueBoolean/comment; R6 **6.0.0-snapshot1 experimental ballot** Patient common
fields and Observation selected integer/organizer/statusReason and appended
status. No inference of legacy references or cross-version mapping; nonallowed
fields fail closed. Exact same model/source scope and field mapping replay,
bounded reads, no source writes, no server transport or SQL-on-FHIR for these
releases. DSTU1 is metadata/inspector-only in fhirbuild and deliberately
rejected by ETL. R4 generic preview remains separate.

The CI downloads official exact base model tarballs pinned in fhircore and
verifies bytes before bounded extraction; no instance fixture/real data,
archive bundling or artifact uploads. Tests use new synthetic SQLite rows
(two Patient and two Observation per release), version-specific fields,
row/byte limit rejects, invalid status and legacy reference field rejection.
These are narrow structural samples, not full release/element/profile coverage,
clinical validity or semantic conversion.
