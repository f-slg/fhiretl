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
