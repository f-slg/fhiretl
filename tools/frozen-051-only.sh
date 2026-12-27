#!/usr/bin/env bash
set -euo pipefail
root="$1"; mode="$2"
cd "$root"
R CMD build --no-build-vignettes etl
Rscript -e 'p<-"fhiretl_0.2.0.tar.gz";cat("EXACT_SOURCE_REBUILD",file.info(p)$size,digest::digest(file=p,algo="sha256"),"\n")'
tar -tzf fhiretl_0.2.0.tar.gz > tar-members.txt
if grep -Ei '(^|/)(\.github|tests/integration|docs|tools|qa-sources)/|\.(jar|class|so|dll|dylib|exe|sqlite|db|zip|tgz)$' tar-members.txt; then echo 'unexpected harness or binary';exit 1;fi
if [[ "$mode" == linux ]]; then
  Rscript --vanilla -e 'stopifnot(!requireNamespace("fhircore",quietly=TRUE),!requireNamespace("fhirbuild",quietly=TRUE));cat("UNPUBLISHED_SUGGESTS_ABSENT\n")'
  mkdir fallback
  (cd fallback && _R_CHECK_FORCE_SUGGESTS_=false R CMD check --as-cran --no-manual ../fhiretl_0.2.0.tar.gz)
  cat fallback/fhiretl.Rcheck/00check.log
  tail -n 18 fallback/fhiretl.Rcheck/tests/testthat.Rout
fi
for item in fhircore:0.1.0 fhirbuild:0.2.0; do
  IFS=: read -r p v <<<"$item"
  archive="$p"_"$v".tar.gz
  R CMD build --no-build-vignettes "$p"
  R CMD INSTALL "$archive"
  Rscript --vanilla -e 'p<-commandArgs(TRUE)[1];v<-commandArgs(TRUE)[2];d<-packageDescription(p);stopifnot(d$Version==v,is.null(d$RemoteSha),is.null(d$GithubSHA1),is.null(d$RemoteType));cat("STAGED_ORDINARY",p,v,"\n")' "$p" "$v"
done
Rscript --vanilla -e 'd<-packageDescription("fhirviews");stopifnot(d$Version=="0.5.1",is.null(d$RemoteSha),is.null(d$GithubSHA1));cat("STAGED_VIEWS_CRAN_051_ONLY\n")'
mkdir staged
if [[ "$mode" == linux ]]; then
  (cd staged && _R_CHECK_FORCE_SUGGESTS_=true R CMD check --as-cran ../fhiretl_0.2.0.tar.gz)
  R CMD Rd2pdf --no-preview --force --output=fhiretl-manual.pdf etl
  pdfinfo fhiretl-manual.pdf | grep -E 'Pages:|File size:'
  qpdf --check fhiretl-manual.pdf
  sha256sum fhiretl-manual.pdf
else
  (cd staged && _R_CHECK_FORCE_SUGGESTS_=false R CMD check --as-cran --no-manual ../fhiretl_0.2.0.tar.gz)
fi
cat staged/fhiretl.Rcheck/00check.log
tail -n 18 staged/fhiretl.Rcheck/tests/testthat.Rout
R CMD INSTALL fhiretl_0.2.0.tar.gz
Rscript --vanilla -e 'library(fhiretl);stopifnot(packageDescription("fhirviews")$Version=="0.5.1",packageDescription("fhiretl")$Version=="0.2.0",is.null(packageDescription("fhiretl")$RemoteSha));con<-DBI::dbConnect(RSQLite::SQLite(),":memory:");DBI::dbWriteTable(con,"source",data.frame(id=c("demo-a","demo-b")));m<-fhirbuild::build_mapping("Patient",fields=c(id="id"));a<-etl_preview_fhir(con,"SELECT id FROM source ORDER BY id",m,dry_run=FALSE,max_rows=2L);b<-etl_preview_fhir(con,"SELECT id FROM source ORDER BY id",m,dry_run=FALSE,max_rows=2L,previous=a$manifest);stopifnot(a$manifest$resources==2L,b$reconciliation=="identical");p<-system.file("extdata","patients.ndjson",package="fhiretl");v<-system.file("extdata","patients-view.json",package="fhiretl");stopifnot(etl_run(p,v,con,"patients")$status=="committed",etl_run(p,v,con,"patients")$status=="unchanged");DBI::dbDisconnect(con);cat("PUBLISHED_BASELINE_R4_PREVIEW_AND_SNAPSHOT_REPLAY PASS\n")'
