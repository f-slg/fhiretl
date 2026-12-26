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

## Exact observed results

- [Stable ordinary preflight 51994879703](https://github.com/f-slg/fhiretl/actions/runs/51994879703), exact source `b07a3085ea22d09f749ba41f4b1524056eaba839`: R4.6.2 Linux, optional DuckDB2.0.1 installed, staged core a93e042/build5daf912 without RemoteSha and published fhirviews0.5.1. R CMD check --as-cran --no-manual passed 0 errors, 0 warnings, 1 NOTE solely development version components 0.2.0.9001. Ordinary package assertions 2,089, 0 failures, warnings or skips. File test scripts excluded from tarball and not counted as skips; file API dry-run verified only. Tarball 48,694 bytes SHA-256 `587dbadcad81846acf251c845bb2b51c416b759c837b8d0edf6dbc5169a21c09`. Initial workflow name YAML parse failure had no test job; corrected above without package changes.
- [Strict candidate opt-in run 51994783039](https://github.com/f-slg/fhiretl/actions/runs/51994783039), exact code `0a05c5ce3067e5179b40900a5edb519069d89b4c`: strict fhirviews48e607453a0512864ef0a8245976af014c448962, same exact proposed core/build pins, optional DuckDB2.0.1. Actual 2 CSV synthetic Patient and 2 Parquet Observation resources, 18 refusals, deterministic replay/source-changed and redacted dry-run. All 143 ordinary R4 common-element projections/replay, 3 special separate paths/refusals, 2 abstract and unknown refusal. 14 file-plan and 261 registry assertions without failures/warnings/skips. Stable workflow correction only on successor, not package code change.

No production data/server/Dux/Helios, no new engine count, no archive downloads or large artifact uploads. No clinical validation, no claim of CRAN submission or final acceptance. Exact upstream proposals must be published or final dependency route reviewed first.
