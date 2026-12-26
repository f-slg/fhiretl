# R4 resource-name snapshot

Only standard FHIR R4 resource type names, no instance data or schema implementation.
The exact ordered set was derived from the recursos field in fhirviews'
generated R4 mapping registry:

- https://github.com/f-slg/fhirviews/blob/672ada20e29a878cd34ea05a5efcc4d6674c1f09/inst/schema/mapeo-r4.json
- HL7 FHIR R4 4.0.1 (https://hl7.org/fhir/R4/)
- Upstream schema source: https://hl7.org/fhir/R4/definitions.json.zip
- SHA-256 as recorded by fhirviews: ecd74b1d57d86869992b4171e490d1a3fcebb8877110756b73f7be0f7159f534
- FHIR copyright and licensing: https://hl7.org/fhir/R4/license.html

The registry contains 143 concrete types; it excludes Bundle, Binary,
Parameters, and the abstract types Resource and DomainResource. The tests
independently generate synthetic skeletal objects, not clinical resources or
complete resource/profile conformance fixtures.
