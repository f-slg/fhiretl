# First-release preflight (proposed 0.2.0; NOT a submission)

Do not upload to CRAN before the maintainer approves the release and the
gates below are closed.

## Package and dependencies

Pure R. Imports: DBI, digest, fhirviews, jsonlite, methods. Suggests: fhirbuild,
fhircore, mongolite, httr2, RSQLite, RJDBC, rJava and testthat. No drivers are
bundled. Nothing is downloaded or sent during installation, examples or tests.

## Source

This version joins proposal `c646934` with the later corrections of `main`
listed in NEWS. The CI runs cited in `docs/` belong to that proposal and do not
cover this source.

## Test environments

- Local Linux, R release, `R CMD check --as-cran` with fhirviews 0.6.0 and with
  its development version: 1 NOTE (New submission; suggested packages fhirbuild
  and fhircore not on CRAN). `R CMD check --no-manual` with fhirviews 0.5.1: OK.
- Local Linux, R-devel (2026-12-29 r91195), `R CMD check --as-cran --no-manual`
  without network access, with fhirviews 0.6.0: Status OK. The CRAN incoming checks were disabled.
- GitHub Actions run 53015713843, R release on Ubuntu, Windows and macOS, and
  R 4.1 on Ubuntu: no errors or warnings; one job gave a NOTE because mongolite,
  RJDBC and rJava were not installed.
- Not covered: mongolite, RJDBC and rJava in any of these checks, and R-devel on
  Windows and macOS.

R-devel changes daily: repeat the checks on the final source package just before
submission.

## Outstanding gates

- fhircore 0.1.0 and fhirbuild 0.2.0 must be on CRAN first.
- Written HL7 permission for the use of "FHIR" in the package name.
- Maintainer approval of the final source package and repeated checks.
