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
