# Stable 0.2.0 explicit corrective fhirviews 0.6.0 release preflight

Observed [CI run 52005368896](https://github.com/f-slg/fhiretl/actions/runs/52005368896), job 160794981262, exact tested runtime commit `c64693403fb1b0ef24b8477452f0848738b9a37e`, based on proposed stable candidate `28c54a7c30345c650e18927e180d521fd59e1a1d`. Documentation-only after CI.

## Exact contract and limits

The existing `etl_preview_structural(..., engine_mode="release")` requires the complete explicit version vector. Baseline remains `c(fhirviews="0.5.1", fhirbuild="0.2.0", fhircore="0.1.0")`. Only one additional exact version vector is accepted: `c(fhirviews="0.6.0", fhirbuild="0.2.0", fhircore="0.1.0")`. Neither engine mode nor default is widened. Unknown versions, including 0.6.0.9000, are rejected. Candidate SHA and ordinary release versions may not be mixed; release execution verifies installed exact versions and ordinary metadata without a recorded RemoteSha/GithubSHA1. Existing explicit model manifest pin, shared model byte fingerprint, reference/mapping/source scope and synthetic input safety gates unchanged. Versions are tested API contracts, **not cryptographic installed package authenticity**.

No Firebird or other development experiment included. No new conversion, clinical validation, profile/terminology, production or FHIR server functionality. Structural preview remains the explicit synthetic Patient/Observation subset with approved version-specific fields; R4 separate generic mapping path.

## Actual verified ordinary source installations

- Corrective fhirviews 0.6.0: `364106e780db7719f5d8e84be09b21ceddd60be9`
- fhircore 0.1.0: `af19c2e66c9910ada47d05b273dc464cea5b518f`
- fhirbuild 0.2.0: `5daf912fe55df48e7f20b7c8cda103540d83495c`
- fhiretl 0.2.0: tested source pin above; ordinary tarball 44,342 bytes, SHA256 `9dccb59ef2b62c086df28f42d1e134830bfe0d144e50bfe7e1be5c6ad309cbdf`.

All source tarballs built and installed normally, no RemoteSha/GithubSHA1, checked no integration harness/tools or native/source archives in ETL tarball. The prior published fhirviews 0.5.1 was installed separately from its official package route and tested in a separate library order with the same ordinary core/build/ETL installations, not an emulated version or substituted dependency.

Exact R5 official model archive SHA256 `74b27cd1bfce9e80eaceac431edf230b0945a443564fbf5512f82e5fa50a80d4`, extracted only selected bounded local StructureDefinition metadata outside ordinary check, archive deleted; manifest SHA256 `f5f9b92e2c9556f82891795bf0d18b870019a4e296ea8b3d456efd440f95b2e1`. All source build/install, both lane smoke tests and R CMD check ran under verified OS network isolation (loopback-only, no routes), no external service, no remote incoming checks, no model downloads inside package/check.

## Results

| Gate | fhirviews 0.6.0 | fhirviews 0.5.1 |
|---|---|---|
| Actual ordinary source dependency lane | PASS | PASS |
| R5 structural, 2 synthetic Patients, exact model manifest and booleans | PASS | PASS |
| R5 same-manifest repeat identical | PASS | PASS |
| Wrong model pin/refusal before SQL; candidate SHA refusal | PASS | PASS |
| Wrong installed reviewed version, unreviewed development version refusal | PASS | PASS |
| R4 separate Patient preview 2 resources | PASS | PASS |
| Linux R CMD check --as-cran --no-manual | 0 errors / 0 warnings / 1 note | Not rerun in this lane |

The one NOTE is offline inability to verify current time; no other package errors/warnings. Testthat package check reported OK. No platform matrix or PDF manual performed in this experiment. Prior preflights remain separate exact-pin evidence.

This candidate is suitable for a controlled source freeze only after integrating a matching fhirstack gate and rerunning the entire exact proposed source set. No CRAN submission, main merge, tag, publication, clinical certification, package-name reservation or trademark authorization.
