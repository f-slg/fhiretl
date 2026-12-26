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
