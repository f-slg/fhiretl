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
