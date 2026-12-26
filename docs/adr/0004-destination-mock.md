# ADR 0004 — Experimental destination loopback transport

Only review and synthetic loopback HTTP execution are supported. An HTTPS
root can be reviewed offline, but live transport is hard blocked, as are
credentials, redirects, non-loopback HTTP and unsupported FHIR releases.
The supplied transaction JSON is never reserialized; each PUT requires a
known R4 type, stable ID, target-local fullUrl, explicit weak If-Match version
and either the exact resource path or one percent-encoded identifier search.
This is NOT blanket idempotency: conditional update, precondition support,
zero/multiple-match behavior and transaction atomicity require HAPI and
independent server tests. A request digest denotes the reviewed bytes, not a
server idempotency token. No conditional creation, deletes or blind updates.

Execution first checks R4 CapabilityStatement for transaction, resource update,
versioned-update and conditionalUpdate if applicable. Metadata GET retries at
most once after transient response; POST never retries. A transport error,
unexpected response or identity mismatch is uncertain and requires external
reconciliation. Transaction-response entry count and order, statuses, identity
locations and OperationOutcome severity counts are inspected; no raw response
body, locations, diagnostics or identifiers in report. A known rejection with
OperationOutcome is classified for review. No checkpoint is advanced.

The temporary Python loopback fixture proves these client mechanics only;
it is not an implementation of FHIR or a clinical validator. In a future
authorized HAPI sandbox, validate actual transaction rollback/conditional
updates, ETags/returned resource history, profiles and terminology, then
integrate fhirviews client with explicit safe transport and scoped OAuth. A
live production endpoint remains blocked. Sources:
https://hl7.org/fhir/R4/bundle.html and https://hl7.org/fhir/R4/http.html.

Execution additionally requires an explicit fixture environment flag, an
allowlisted minimal synthetic demo Patient resource, fixed mock version and
synthetic conditional identifier, plus a dedicated fixture sentinel response
header before POST. A loopback address could otherwise be a real local server
or a tunnel. The mock sentinel is a test gate, not cryptographic authentication.
Paths and URLs are rejected as JSON input before parsing. Literal response
text that is not a JSON object is treated as uncertain, never dereferenced.
Future integration delegates FHIR transport to fhirviews only after confirming
its exact tested API and retry semantics; this mock transport is not a
permanent competing FHIR client.

Protocol lookups use exact field names. Conditional PUT must decode to exactly
one nonblank system/value pair also present once in the resource.identifier
array; malformed percent escapes or ambiguous/missing identifiers fail closed.
The mock transport bounds response parsing only after download; real deployment
must enforce transport-level response-byte and decompression limits in addition
to validated server behavior.
