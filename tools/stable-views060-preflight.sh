#!/usr/bin/env bash
set -euo pipefail
root="$1"; temp="$2"
stage="$temp/fhiretl-release-stage"; mkdir "$stage"
newlib="$stage/library"; mkdir "$newlib"
oldlib="$temp/fhiretl-baseline051"
deps="$R_LIBS_USER"
export R_LIBS_USER="$newlib:$deps"
cd "$stage"
for row in  "fhirviews:364106e780db7719f5d8e84be09b21ceddd60be9:0.6.0"  "fhircore:af19c2e66c9910ada47d05b273dc464cea5b518f:0.1.0"  "fhirbuild:5daf912fe55df48e7f20b7c8cda103540d83495c:0.2.0"; do
 IFS=: read -r pkg sha version <<< "$row"
 test "$(git -C "$root/qa-sources/$pkg" rev-parse HEAD)" = "$sha"
 R CMD build "$root/qa-sources/$pkg"
 R CMD INSTALL --library="$newlib" "${pkg}_${version}.tar.gz"
 sha256sum "${pkg}_${version}.tar.gz"
 Rscript --vanilla -e 'a<-commandArgs(TRUE); d<-packageDescription(a[1]); stopifnot(d$Version==a[2],is.null(d$RemoteSha),is.null(d$GithubSHA1),is.null(d$RemoteType)); cat("ORDINARY_PIN",a[1],d$Version,"no SHA provenance\n")' "$pkg" "$version"
done
# Stage only tracked candidate source in a separate directory. Do not let
# nested QA checkouts or harness tools enter the package build.
mkdir "$stage/etl-source"
git -C "$root" archive HEAD | tar -x -C "$stage/etl-source"
R CMD build --no-build-vignettes "$stage/etl-source"
sha256sum fhiretl_0.2.0.tar.gz
wc -c fhiretl_0.2.0.tar.gz
tar -tzf fhiretl_0.2.0.tar.gz > "$stage/tar-members.txt"
if grep -Ei '(^|/)(\.github|tests/integration|docs|tools|qa-sources)/|\.(jar|class|so|dll|dylib|exe|sqlite|db|zip|tgz)$' "$stage/tar-members.txt"; then echo 'unexpected staged harness or binary'; exit 1; fi
R CMD INSTALL --library="$newlib" fhiretl_0.2.0.tar.gz
export FHIRETL_RELEASE_R5_DIRECTORY="$temp/fhiretl-r5-model/definitions"
FHIRETL_RELEASE_VIEWS=0.6.0 Rscript --vanilla "$root/tests/integration/release-structural-preview.R"
# Same exact new core/build/ETL ordinary installs; put published 0.5.1 first.
R_LIBS_USER="$oldlib:$newlib:$deps" FHIRETL_RELEASE_VIEWS=0.5.1 Rscript --vanilla "$root/tests/integration/release-structural-preview.R"
# No remote incoming checks, uploads, archive access or external services.
R CMD check --as-cran --no-manual fhiretl_0.2.0.tar.gz
cat fhiretl.Rcheck/00check.log
