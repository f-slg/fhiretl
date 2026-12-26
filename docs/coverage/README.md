# Observed all-R4 ETL coverage

Exact tested code commit c9cd9dd846fbae7e2110a38d4d47f779f98feb4f, GitHub Actions run https://github.com/f-slg/fhiretl/actions/runs/51983119195.

[Observed CSV](R4-ETL-OBSERVED-51983119195.csv) is copied verbatim from the
successful test stdout between the coverage delimiters, with GitHub log timestamp
prefixes removed. 143 ordinary row resources have synthetic common id/version
projection, typed digest and replay PASS, with known mapping declarations;
3 special resources have explicit payload path PASS and generic ETL/mapping
rejection. 2 abstract resource names and one unknown type are rejected in
separate assertions (not concrete CSV rows). All 146 records are synthetic,
clinical_validation=not_attempted. One contained and one relative reference
are tested; the intentionally omitted meta.tag is explicitly unmapped.
No complete element, clinical/profile, server or universal construction claim.

Exact upstream pins: fhirviews 672ada20e29a878cd34ea05a5efcc4d6674c1f09,
fhircore 05c2a73b8d82678a2fbaabf9ca66baee63d4e351, fhirbuild
aaf806d2fed32e33661aeb9c75aa7b5ccb1df7a3. Additional local ETL test file:
75 passing assertions, 0 failures/warnings/skips. No artifacts uploaded.
