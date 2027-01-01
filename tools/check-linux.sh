#!/usr/bin/env bash
# R CMD check on Linux, on your own computer, with current R and R 4.1.
# GitHub Actions checks Windows and macOS only. Needs podman and git.
# Usage: tools/check-linux.sh [R version...]      (default: release 4.1.3)
# It checks the last commit, not uncommitted changes. Installed packages are
# kept in the podman volumes fhiretl-check-<version>; everything else is removed.
set -euo pipefail
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
[ $# -gt 0 ] || set -- release 4.1.3
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git -C "$root" archive --prefix=fhiretl/ HEAD | tar x -C "$work"

# The same exact companions as the GitHub workflow.
sha() { sed -n "s/^ *$1: \([0-9a-f]\{40\}\)$/\1/p" "$work/fhiretl/.github/workflows/R-CMD-check.yaml"; }
fetch() {
  git init -q "$work/$1"
  git -C "$work/$1" fetch -q --depth=1 "https://github.com/f-slg/$1.git" "$2"
  git -C "$work/$1" checkout -q --detach FETCH_HEAD
  rm -rf "$work/$1/.git"
}
fetch fhircore "$(sha CORE_SHA)"
fetch fhirbuild "$(sha BUILD_SHA)"

cat > "$work/check.sh" <<'IN'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive DOWNLOAD_STATIC_LIBV8=1 MAKEFLAGS=-j4
apt-get update -qq
apt-get install -y -qq --no-install-recommends curl libcurl4-openssl-dev \
  libssl-dev libxml2-dev zlib1g-dev >/dev/null
mkdir -p /tmp/w && cp -r /src/. /tmp/w && cd /tmp/w
Rscript - <<'R'
# Images of old R versions point to a frozen CRAN without the current fhirviews.
repo <- getOption("repos")[["CRAN"]]
if (getRversion() < "4.2")
  options(repos = c(CRAN = sub("/[^/]+$", "/latest", repo)))
needed <- c("testthat", "DBI", "digest", "fhirviews", "jsonlite", "httr2", "RSQLite", "xml2")
# duckdb takes too long to compile with R 4.1: its tests are skipped there.
if (getRversion() >= "4.2") needed <- c(needed, "duckdb")
missing <- setdiff(needed, rownames(installed.packages()))
if (length(missing)) install.packages(missing, quiet = TRUE, Ncpus = 4L)
install.packages(c("fhircore", "fhirbuild"), repos = NULL, type = "source", quiet = TRUE)
stopifnot(all(vapply(c(needed, "fhircore", "fhirbuild"), requireNamespace, NA, quietly = TRUE)))
if (getRversion() >= "4.2" && packageVersion("duckdb") != "2.0.1")
  message("duckdb is not 2.0.1: the CSV and Parquet tests are skipped")
R
R CMD build fhiretl
_R_CHECK_FORCE_SUGGESTS_=false NOT_CRAN=true R CMD check --no-manual fhiretl_*.tar.gz
grep -h '^\[ FAIL' fhiretl.Rcheck/tests/testthat.Rout* | tail -1
# The same rule as GitHub: a warning is a failure.
! grep -qE '^Status:.*(ERROR|WARNING)' fhiretl.Rcheck/00check.log
IN

pids=()
for v in "$@"; do
  tag=$v; [ "$v" = release ] && tag=latest
  podman run --rm --cpus 4 --memory 8g -v "$work:/src:ro,z" \
    -v "fhiretl-check-$v:/lib-r" -e R_LIBS=/lib-r \
    "docker.io/rocker/r-ver:$tag" bash /src/check.sh > "$work/$v.log" 2>&1 &
  pids+=($!)
done
failed=0
i=0
for v in "$@"; do
  if wait "${pids[$i]}"; then result=OK; else result=FAILED; failed=1; fi
  echo "== R $v: $result"
  if [ $result = OK ]; then grep -E '^(Status|\[ FAIL|\* using R version)' "$work/$v.log"
  else tail -60 "$work/$v.log"; fi
  i=$((i + 1))
done
exit $failed
