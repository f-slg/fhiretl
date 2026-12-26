# Development file-source staging preflight

Source is PR21 exact tested runtime 13cd2b4b2d8e78b2309a327552a3675203e1f163
plus documented head 2328639e72115ae1986a301bbcde0ccab904beb5. No runtime
adapter change in this staging branch. Version 0.2.0.9001 is a development
candidate, not a release.

- Ordinary source-package R CMD check --as-cran --no-manual on published
  fhirviews 0.5.1, exact locally built proposed fhircore 0.1.0
  a93e04227ff6086804ff158f37e9ba713858b098 and fhirbuild 0.2.0
  5daf912fe55df48e7f20b7c8cda103540d83495c. Optional DuckDB installed, but
  ordinary tests are dry-run only for the file adapter (no exact driver
  requirement or file source execution in ordinary check). No Docker or
  external services. Incoming remote check disabled for staging.
- Dedicated opt-in integration set FHIRETL_LOCAL_FILE_TEST=1, exact DuckDB
  2.0.1, fhirviews strict candidate
  48e607453a0512864ef0a8245976af014c448962, same exact upstream candidates
  with recorded Git metadata, executes actual local CSV/Parquet fixtures
  and mixed 143 ordinary R4 projection/replay. No massive tests or archive
  retrieval. Integration scripts and native artifacts are excluded from the
  source tarball via .Rbuildignore.
- No CRAN submission; proposed upstream releases still unavailable on CRAN,
  development version, cross-platform/manual and incoming checks pending.
  Exact DuckDB adapter constrains execution to tested version; package
  installation and dry-run do not require it or any auto-install hooks.
