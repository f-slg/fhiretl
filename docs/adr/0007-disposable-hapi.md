# ADR 0007 — Test-only real HAPI interoperability

Independent synthetic CI experiment. Reuses the digest-pinned HAPI image and
workflow pattern from fhirviews PR 49 exact SHA
672ada20e29a878cd34ea05a5efcc4d6674c1f09
(data-raw/probar-hapi.sh, hapi-image.txt and ciclo-servidor.R).
The job creates a new Docker container, binds a random port to literal loopback,
uses a random marker label, verifies its container identity/image/label/port
before connecting and immediately before writes, and removes only that exact
container and volumes. No host data bind mounts, user credentials, external
FHIR server, financial account or large artifacts. Only generated data.

The small graph is constructed with pinned fhirbuild, submitted using pinned
fhirviews public fhir_upload(..., type="transaction", method="PUT"), then read
back via fhir_read and tested for IDs, reference, decimal value and lexical
scale. Server-origin Observation JSON goes through local fhiretl SQLite
analytics and deterministic replay. Base invalid Patient gender is validated
on the isolated server without writing it. This is one synthetic happy path
and one base validation case, not broad clinical/profile certification or
institutional readiness. The PR5 mock-only execution barrier is unchanged.
No general live destination or automatic retry/checkpoint semantics are
introduced. The HAPI script is CI-only and not a package export.

The pinned public fhir_validate returns valid=NA on HTTP errors; the negative
case therefore asserts an actual HTTP 400/422 and fatal/error OperationOutcome,
not the absence of TRUE or a misleading false validity flag.
