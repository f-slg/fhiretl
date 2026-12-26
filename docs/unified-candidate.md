# Unified development candidate

Development version 0.2.0.9000, incorporating without cherry-pick conflicts:
- H2 candidate #13 a5da6fbd8c5dba15381561ade302aa22c915c141 (actual embedded H2 test run 51981138416).
- Staged/fallback CRAN preflight #14 0c0c47d5cdce7e9d1dfbe0292087627bea5c737b (51982243122).
- R4 coverage #15 10d612863686b366b1339629f10be89c957b7810 (tested code c9cd9dd846fbae7e2110a38d4d47f779f98feb4f; run 51983119195).
- R4B/R5 structural #16 679a3a8a7926eb7d6f28bc66baafb3bd082eb6be (51984352544).
- DSTU2/STU3/R6 structural #17 6955f2da41edd56b2ed0c9def7f6827508d82a21 (51984841511).

These are exact ancestor results, not claims of rerunning all laboratories on
the new head. GitHub comparison establishes a linear ancestor chain.
All the above runs can be found under https://github.com/f-slg/fhiretl/actions.
The unified lane builds a guarded source tarball, runs staged R CMD check
--as-cran --no-manual (no incoming remote check), then installs the exact tarball
and runs the mixed 143 ordinary-type R4 test and SQLite/structural input guards.
The large model-download, HAPI, and database-engine lanes remain independently
scoped experiments. No upload, paid resources, production data or credentials.

Exact staged engine pins:
- fhirviews 672ada20e29a878cd34ea05a5efcc4d6674c1f09
- fhirbuild aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3
- fhircore 05c2a73b8d82678a2fbaabf9ca66baee63d4e351

The README release matrix distinguishes 143 R4 common-element projections from
the five other restricted two-resource structural samples. DSTU1 refused.
No final release version, clinical conformance or submission has been authorized.
