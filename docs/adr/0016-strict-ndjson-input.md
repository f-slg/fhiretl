# Strict NDJSON input guard

Before changes, exact latest proposed release runtime 2971e1026a0a600413e395e97d4636d91347da27
[observation run 51989333333](https://github.com/f-slg/fhiretl/actions/runs/51989333333)
reproduced 6 duplicate decoded key cases and raw NUL in plain/gzip accepted
and committed, while NotFHIR and invalid UTF-8 were already refused. Valid
duplicate-looking values, Unicode escapes, CRLF, no final LF and gzip were
accepted.

The strict guard scans decompressed raw bytes in 64 KiB chunks, caps a single
physical line at 16 MiB, rejects raw NUL and invalid UTF-8 before text reading,
rejects repeated decoded object member names (including nested array objects),
and retains the known ordinary R4 catalogue and special/abstract refusals.
Escaped names are checked after JSON decoding. Blank lines, CRLF and a missing
final LF remain accepted. Depth greater than 128 is refused. No claim of full
FHIR validation, heap/driver bounds or protection from concurrent source-file
mutation: immutable authorized local source files remain required. The
checkpoint snapshot identity now binds the strict input contract; previous
snapshot IDs differ and require explicit atomic replacement. The SQLite REAL
binary64 analytic contract is unchanged; no lexical decimal rewriting occurs.

Only synthetic fixtures, no external endpoint/PHI.

First guard run 51989777012 passed R CMD check (Status OK, including the new package tests), but its optional subsequent external R5 archive step failed DNS. That unrelated model-download step is kept separate from final focused NDJSON validation; the earlier PR19 R5 release regression succeeded on exact prior package code. The first R4 gate 51989777018 stopped on stale hard-coded dependency pins before resource checks; corrected to the same exact latest core/build pins used by its installer.

## Final exact evidence

Tested source `28c54a7c30345c650e18927e180d521fd59e1a1d`, after test pin correction and removing external model-download dependency from the focused ingestion lane:

- [Staged proposed 0.2.0 preflight 51990195381](https://github.com/f-slg/fhiretl/actions/runs/51990195381): R CMD check --as-cran --no-manual Status OK (0/0/0; incoming remote checks disabled). Exact staged fhircore 0.1.0 a93e04227ff6086804ff158f37e9ba713858b098, fhirbuild 0.2.0 5daf912fe55df48e7f20b7c8cda103540d83495c, CRAN fhirviews 0.5.1. Source tarball 44,072 bytes SHA-256 `1c5014f1b4abc45164c92e610ba5f57bff6dc08f894e7767d909ff4ac16449ae`; no assets uploaded.
- 15 adversarial inputs refused with zero database tables/checkpoint; all 6 valid controls accepted. Plain/gzip NUL, root/nested/escaped duplicate names, invalid UTF-8, literal-path, malformed, unknown/special/abstract refusal. Valid Unicode escapes, repeated values, CRLF, final line without LF, gzip and known nonmatching type accepted.
- [Exact candidate R4 gate 51990195167](https://github.com/f-slg/fhiretl/actions/runs/51990195167): same core/build pins with fhirviews candidate 672ada20e29a878cd34ea05a5efcc4d6674c1f09, 143 typed projections/replay, 3 explicit special paths/refusals, 2 abstract/unknown refusal, 75 SQLite assertions without skips, warnings or errors.

The earlier R5 model archive DNS failure is not a pass; R5 structural release adapter was actually tested on PR19 exact source, without runtime change in this branch. Latest upstream fhirbuild exact release gate is separately evidenced. No clinical, production, formal CRAN approval or published upstream dependency claim.
