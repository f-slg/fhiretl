# ADR 0013 — actual mixed R4 ETL coverage (bounded common fields)

Three independent exact catalogues agree: fhircore observed R4 catalogue
(148 names, including 143 ordinary row resources, 3 special payloads, 2 abstract
types), fhirviews PR49 mapping registry and fhiretl frozen row registry.
The dedicated test uses installed exact revisions. One synthetic mixed NDJSON
file contains each ordinary type once, with common id/meta.versionId/tag;
isolated Patient containment and Observation relative reference are also added.
Each type uses its own typed ViewDefinition, projects one row from the full
143-resource input, verifies typed content digest and replays unchanged.
The contained Organization is not promoted to an independent top-level row.
The generic fhirbuild mapping declaration is checked per type, not claimed to
construct a clinically valid minimal object. The intentionally omitted meta.tag
is reported as unmapped using the core loss-report contract.

Generic row ETL now rejects Bundle, Binary, Parameters, abstract and unknown
resource names rather than quietly flattening/skipping them. Separate synthetic
special-payload tests use fhirviews' explicit Bundle construction and manual
caller selection of one entry, and Binary/Parameters wire-preserving read/write
without decoding real payloads. fhircore fingerprints literal bytes. No
arbitrary binary data, transport or server writes. Special row constructors
must be rejected, not treated as ordinary types.

The generated CSV reports actual per-type mapping declaration, projection,
replay and metadata digests plus special handling status; clinical validation
is not attempted and mandatory domain fields may be absent. Independently,
fhirviews QA exact 852da610 run 51982356761 covered 135 normalized examples
and 8 synthetic missing row types; that is separate constructor evidence,
not fhiretl clinical validation. No HL7 examples are copied into this fixture
or repository. No WHO/Ecuador implementation guide conformance.
