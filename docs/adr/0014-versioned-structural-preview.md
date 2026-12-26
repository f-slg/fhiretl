# ADR 0014 — version-specific offline DBI structural preview

The R4 generic fhirbuild mapping and SQL-on-FHIR analytics paths are unchanged.
New `etl_preview_structural()` requires an explicit exact release (R4B 4.3.0
or R5 5.0.0), trusted synthetic demo source scope, exact fhirviews/fhirbuild/core
commit pins, locally provided shared core model bytes, explicit field-to-column
mapping. The package never fetches models. The CI-only lane obtains official
base model archives pinned by fhircore, verifies digest before bounded extraction,
and deletes archives. No real records or downloaded resource fixtures.

Only synthetic Patient and Observation supported. Common fields are id,
active/gender/birthDate; observation id/status/code.text and one selected
valueString/valueBoolean/valueInteger. R5 additionally allows subject.reference
and effectiveDateTime; not supported for this R4B path. All source columns
explicit text. Boolean conversion exact true/false; integer exact signed 32-bit
lexical grammar; no decimal or inferred mapping/normalization. No R4 mapping
reuse. Existing row and payload limits applied before source accumulation.
The exact fhirbuild shared structural API handles model-specific cardinality,
selected type and code checks; no profile, clinical or general FHIR validation.

Scope hash and target version distinguish identity keys, not global equivalence.
Source hash is serialized mapped text projection, not original database wire.
Replay compares exact scope/model/mapping/version, then identities/content/
projection and engine digests. No cross-release replay or semantic conversion,
references are not resolved. Offline resource JSON opt-in only, no FHIR server
transport or SQL-on-FHIR for R4B/R5. Other releases (DSTU2, STU3, R6 snapshot)
remain closed in this ETL adapter until independently tested. The upstream
fhirbuild structural model has broader experimental field gates, not equivalent
to ETL route support or a guarantee of complete resource types.
