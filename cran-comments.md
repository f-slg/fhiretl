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

- Local Linux, R release, `R CMD check --as-cran` with fhirviews 0.5.1, 0.6.0
  and its development version.
- Pending for this source: Windows, macOS, R-devel and R 4.1.

## Outstanding gates

- fhircore 0.1.0 and fhirbuild 0.2.0 must be on CRAN first.
- Written HL7 permission for the use of "FHIR" in the package name.
- Maintainer approval of the final source package and repeated checks.
