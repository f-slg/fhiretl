# Multiplatform QA of exact development staging runtime

Package code is unchanged from exact b07a3085ea22d09f749ba41f4b1524056eaba839.
This separate QA branch runs hosted Windows/macOS current R, same exact staged
fhircore a93e04227ff6086804ff158f37e9ba713858b098 and fhirbuild
5daf912fe55df48e7f20b7c8cda103540d83495c proposed source tarballs (no Git
installation metadata), published fhirviews 0.5.1 and ordinary
R CMD check --as-cran --no-manual. Incoming remote check disabled; no submission.
Optional driver versions printed; actual local synthetic CSV/Parquet opt-in
only when exact DuckDB 2.0.1 installed, otherwise explicit skip. Linux minimum
R4.1.3 separate partial Suggests check if setup/dependencies are feasible; no
heavy optional DuckDB/JVM/native driver setup. No actual server, external
services, PHI or artifacts. Any failures remain recorded.

## Observed results (all three hosted jobs passed)

Exact QA source `2bf892e466d27128f67789d4501b0cdca8cbf7db`, unchanged package code from b07a3085ea22d09f749ba41f4b1524056eaba839, [run 51998971375](https://github.com/f-slg/fhiretl/actions/runs/51998971375).

| Platform | R | Check result | Ordinary assertions | Actual file smoke |
|---|---|---|---|---|
| Windows x86_64 UCRT | 4.6.2 | 0 errors / 0 warnings / 1 dev-version NOTE | 2089 pass, 0 failures/warnings/skips | DuckDB 2.0.1, two CSV Patient and two Parquet Observation exact field/replay PASS |
| macOS ARM64 | 4.6.2 | 0 errors / 0 warnings / 1 dev-version NOTE | 2089 pass, 0 failures/warnings/skips | DuckDB 2.0.1, same actual file smoke PASS |
| Ubuntu 22.04 | 4.1.3 | 0 errors / 0 warnings / 2 NOTEs | 2089 pass, 0 failures/warnings/skips | Optional DuckDB/JVM/Mongo drivers deliberately not installed; no file execution attempted |

Linux minimum notes: development version 0.2.0.9001 and omitted Suggests mongolite, duckdb, RJDBC, rJava. Windows and macOS note solely development version. macOS optional load probe reported mongolite unavailable; no MongoDB runtime claim. The ordinary check excludes integration scripts and does not count intentionally omitted external services as skipped tests. All platform jobs stage exact proposed upstream source tarballs with published fhirviews 0.5.1. Windows source tarball 48,944 bytes SHA-256 `a96756ab83f9e40f43a87d44b65e4dbb4239f8aded6d4985a18f323519684364`; macOS 48,607 bytes SHA-256 `5dea50938be04f1a998e03129e73768f569df031417f7e10ca593d969bb26440`. No uploaded assets; source tarballs remain local to runners. No platform code fixes, production sources, extra DB engine tests, release/main merge or CRAN submission.
