
# CRAN preflight — development candidate, no submission

Reference: [CRAN Repository Policy](https://cran.r-project.org/web/packages/policies.html)
(source ownership, package dependencies and version policy, size, portable
checks and examples, external resource use). The candidate has a single
maintainer in Authors@R, MIT + LICENSE, synthetic fixtures and factual resource
names attributed in inst/extdata/r4-resource-types-143.SOURCES.md. Confirm all
rights, contributor consent, author contact and package naming before release.

## What this lane verifies

- Source tarball built by R CMD build, size and SHA-256 logged; no artifact
  upload or formal submission. Verify no executable binary/JAR, database, CI,
  Docker or integration scripts are included. .Rbuildignore excludes external
  labs, docs and development-only materials. No WHO examples or licensed
  terminology packages distributed.
- R CMD check --as-cran --no-manual with exact staged GitHub dependencies
  (fhirviews 672ada2, fhircore 05c2a73, fhirbuild aaf806d), current R,
  optional driver packages available; no Docker services, external databases or
  HAPI during the package checks. Online CRAN incoming remote checks disabled
  for this preflight; not a replacement for final submission checks.
- A separate release-dependency fallback lane deliberately uses fhirviews
  0.5.1 from CRAN with fhirbuild absent, optional tests conditional; any missing
  Suggests information/NOTE is an explicit release blocker, not a passing CRAN verdict.
- H2 integration and database/HTTP labs are separate CI evidence, never run
  during package check. No JAR downloaded by package installation/use.
  RJDBC/rJava remain optional dependencies; changing default driver strategy
  is not needed for SQLite.

## Remaining before a formal submission

1. Publish/stabilize fhirbuild and any needed upstream dependencies on an
   approved standard repository, or revise optional feature packaging with
   CRAN guidance. Current version 0.1.0.9000 and pinned upstream development
   versions are staged evidence, not a release candidate suitable for CRAN.
   fhirviews >= 0.5.1 is the analytic package dependency; optional construction
   tests must not silently depend on unreleased features.
2. Choose a final version and validate current CRAN dependency releases, complete
   cross-platform R release and R-devel checks, manual/PDF check, adequate
   example coverage, license review and maintainer approval. No winbuilder
   upload or submission performed.
3. Resolve any --as-cran notes, including initial submission metadata and
   dependency availability, fully verify package name history against CRAN
   and Bioconductor, final tarball and submission checklist. No claims of
   acceptance or clinical certification.

Initial staged and fallback check at 105d642 had no errors or warnings,
two NOTEs (development version and missing Pandoc). Pandoc is added to
remove the avoidable documentation check NOTE. The fallback explicitly
reported fhirbuild unavailable (INFO), no runtime failure. Source tarballs
were approximately 37 kB and passed the contents guard; no uploads.
