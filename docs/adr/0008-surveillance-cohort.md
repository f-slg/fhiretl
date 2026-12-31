# ADR 0008 — synthetic R4 surveillance / immunization cohort

A separate small CI-only experiment reuses the digest-pinned HAPI 8.12.0
container and exact upstream fhirbuild/fhirviews pins. Synthetic marker-bound
Patient (3), Encounter, Observation, DiagnosticReport and Immunization (2)
form a linked graph, uploaded once via public fhirviews transaction. All eight
resources are read back and IDs, references and UTC dates checked. Server
bytes then pass through fhiretl typed SQLite views with snapshot replay.

The notification Observation is a synthetic evidence signal, not a confirmed
case, reportable diagnosis or incidence numerator; DiagnosticReport and
Encounter are separate linked resources, not independent cases. The fictional
eligible cohort is defined independently as three people. One has completed
Immunization, one has not-done, one has no dose record (unknown). The illustrative
completed/eligible is 1/3, not 1/2; not-done is not administered and absent
dose record does not establish non-vaccination. This is not a clinical quality
measure, epidemiological method validation, profile or country policy.

Two positive base validation examples and two negative lexical/base examples
are evaluated separately using fhirviews public validate. HTTP 2xx and valid TRUE
mean server-reported valid; 2xx fatal/error with valid FALSE means invalid;
HTTP 400/422 with fatal/error is server rejection, not a determinate valid flag.
Any other result is not validated. No production or external FHIR endpoint,
no user data, no credential, no new exported live transport and no artifacts.

No WHO or Ecuador implementation guide is loaded or validated. WHO DAK SRV
https://smart.who.int/dak-srv/ is a separate workflow/dictionary reference;
WHO immunization IG https://smart.who.int/immunizations/v1.0.0/artifacts.html
is a possible external validation gate, not national policy or normative clinical
instruction. No WHO example, terminology package or licensed content is copied
into this MIT fixture. This is base R4 only.
