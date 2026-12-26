# Proposed CRAN packaging 0.2.0 — not submitted

Source base is unified PR18. This branch proposes a stable version number for
local preflight only, without release/tag or CRAN submission. Current exact
staged chain is not a CRAN dependency set. Do not install GitHub code implicitly.

| Package | Requirement | Release-mode exact tested API target | Availability |
|---|---|---|---|
| fhirviews | Imports >= 0.5.1 | 0.5.1 | CRAN published |
| fhirbuild | Suggests >= 0.2.0 | 0.2.0 | proposed; not CRAN published |
| fhircore | Suggests >= 0.1.0 | 0.1.0 | proposed; not CRAN published |
| DBI, digest, jsonlite, methods | Imports | declared APIs | standard R/CRAN |
| RSQLite, mongolite, httr2, RJDBC, rJava, testthat | Suggests | optional tests/adapters | CRAN |

H2 JAR/Java runtime and ClickHouse ODBC or enterprise driver installation are
not bundled; drivers and external services are not involved in package checks.
No Remotes field, no package-install network hooks. Release-mode structural
preview explicitly opts in to exact stable API versions and a trusted manifest
SHA-256; no Git install metadata is required. Candidate mode remains unchanged
and rejects omitted/mismatching SHA. Model identity is checked before source
reads, via fhirbuild/fhircore exact model gate and caller-supplied fingerprint.
Distribution authenticity is outside this version contract. All records must be
synthetic and approved; demo- scope does not provide anonymization.

Preflight commands once upstream proposed exact stable source tarballs exist:
```sh
# isolated R library, no GitHub installs in package build/check
mkdir -p "$PWD/staged-library"
export R_LIBS_USER="$PWD/staged-library"
R CMD INSTALL /path/to/fhircore_0.1.0.tar.gz
R CMD INSTALL /path/to/fhirbuild_0.2.0.tar.gz
R CMD build --no-build-vignettes .
R CMD check --as-cran --no-manual fhiretl_0.2.0.tar.gz
```
Install regular declared CRAN dependencies in the isolated library beforehand.
Verify source tarballs and their exact Git origin separately; no CRAN submission
until upstream availability and independent maintainer review. A fallback local
check can deliberately omit unpublished Suggests using _R_CHECK_FORCE_SUGGESTS_=false,
but that is not a final CRAN-ready verdict.

Exact staged source pins for this CI: fhircore a93e04227ff6086804ff158f37e9ba713858b098; fhirbuild 93669206fe3fd81553fe9380875f462c0dca56ce. Built as source tarballs in the isolated runner before checking fhiretl, not via GitHub installs. The small separate R5 fixture exercises exact released version capabilities without RemoteSha and explicit model mismatch refusal.

## Exact successful preflight

[Run 51987499325](https://github.com/f-slg/fhiretl/actions/runs/51987499325), tested source `1774c8abcad3852a88ecb7f8a9a4c909715db5fe`: staged upstream proposed tarballs, CRAN fhirviews 0.5.1, R CMD check --as-cran --no-manual Status OK (0 errors, 0 warnings, 0 notes; incoming remote checks disabled). The source tarball was 42,455 bytes, SHA-256 `bb0039e50c97fa88ad8e5cbdbee562eac750c66ea315811f89d18ae58dfa2fa4`, contents audit passed. No assets uploaded.

Separate R5 structural regression installed the exact built tarball with no RemoteSha metadata: two synthetic Patients, exact fields/readback/replay, pinned official model fingerprint, refusal of wrong model and candidate SHA mismatch. This is local structure assembly, not clinical or semantic validation. Other release-mode model paths are still only covered by previous exact candidate tests until explicitly rerun on the stable source chain. All upstream proposals remain unpublished on CRAN, so final availability, cross-platform/devel, manual and full incoming checks remain required. No publication or submission.

## Strict ingestion follow-up

PR20 stages latest integrated fhirbuild 5daf912fe55df48e7f20b7c8cda103540d83495c with the same exact core a93e042 and CRAN fhirviews 0.5.1. See [strict NDJSON ADR](adr/0016-strict-ndjson-input.md). No change to the release structural adapter. Its R5 archive step encountered DNS failure on the first follow-up run; model download remains outside the final ingestion preflight. Prior PR19 R5 actual proof and upstream exact fhirbuild release tests remain separate evidence.

## Final exact evidence

Tested source `28c54a7c30345c650e18927e180d521fd59e1a1d`, after test pin correction and removing external model-download dependency from the focused ingestion lane:

- [Staged proposed 0.2.0 preflight 51990195381](https://github.com/f-slg/fhiretl/actions/runs/51990195381): R CMD check --as-cran --no-manual Status OK (0/0/0; incoming remote checks disabled). Exact staged fhircore 0.1.0 a93e04227ff6086804ff158f37e9ba713858b098, fhirbuild 0.2.0 5daf912fe55df48e7f20b7c8cda103540d83495c, CRAN fhirviews 0.5.1. Source tarball 44,072 bytes SHA-256 `1c5014f1b4abc45164c92e610ba5f57bff6dc08f894e7767d909ff4ac16449ae`; no assets uploaded.
- 15 adversarial inputs refused with zero database tables/checkpoint; all 6 valid controls accepted. Plain/gzip NUL, root/nested/escaped duplicate names, invalid UTF-8, literal-path, malformed, unknown/special/abstract refusal. Valid Unicode escapes, repeated values, CRLF, final line without LF, gzip and known nonmatching type accepted.
- [Exact candidate R4 gate 51990195167](https://github.com/f-slg/fhiretl/actions/runs/51990195167): same core/build pins with fhirviews candidate 672ada20e29a878cd34ea05a5efcc4d6674c1f09, 143 typed projections/replay, 3 explicit special paths/refusals, 2 abstract/unknown refusal, 75 SQLite assertions without skips, warnings or errors.

The earlier R5 model archive DNS failure is not a pass; R5 structural release adapter was actually tested on PR19 exact source, without runtime change in this branch. Latest upstream fhirbuild exact release gate is separately evidenced. No clinical, production, formal CRAN approval or published upstream dependency claim.
