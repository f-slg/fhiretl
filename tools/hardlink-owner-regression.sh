#!/usr/bin/env bash
set -euo pipefail
root="$1"
stage="$(mktemp -d)"
token="$(tr -d '-' </proc/sys/kernel/random/uuid)"
fixture="/tmp/fhiretl-synthetic-ledger-${token}"
cont="/tmp/fhiretl-synthetic-ledger-${token}C"
owner="/tmp/fhiretl-synthetic-ledger-${token}O"
pid=""
cleanup() {
 if [[ -n "$pid" ]]; then kill -KILL "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
 if [[ -d "$owner" ]]; then
   sudo -n chown "$(id -u):$(id -g)" "$owner" "$owner/ledger.sqlite" 2>/dev/null || true
 fi
 rm -rf -- "$stage" "$fixture" "$fixture"1 "$fixture"2 "$fixture"3 "$fixture"4 "$fixture"5 "$fixture"6 "$cont" "$cont"A "$cont"T "$cont"S "$owner"
}
trap cleanup EXIT
export FHIRETL_PERSISTENT_SYNTHETIC=1
test "$(git -C "$root/qa-views-source" rev-parse HEAD)" = 364106e780db7719f5d8e84be09b21ceddd60be9
(cd "$stage"; R CMD build --no-build-vignettes "$root/qa-views-source"; R CMD INSTALL fhirviews_0.6.0.tar.gz)
mkdir "$stage/source"
git -C "$root" archive HEAD | tar -x -C "$stage/source"
(cd "$stage"; R CMD build --no-build-vignettes "$stage/source"; R CMD INSTALL fhiretl_0.2.0.9001.tar.gz)
worker="$root/tests/integration/persistent-ledger-process.R"
probe="$root/tests/integration/hardlink-owner-probe.R"
Rscript --vanilla "$worker" create "$fixture" "$stage"
Rscript --vanilla "$worker" reopen "$fixture" "$stage"
Rscript --vanilla "$worker" interrupt "$fixture" "$stage" &
pid=$!
ready=0
for i in {1..100}; do
 if [[ -f "$stage/ready" ]]; then ready=1; break; fi
 kill -0 "$pid" 2>/dev/null || break
 sleep 0.2
done
test "$ready" = 1
test "$(cat "$stage/ready")" = staged-41-before-commit
kill -KILL "$pid"
set +e; wait "$pid"; status=$?; set -e; pid=""
test "$status" = 137
echo "ACTUAL_WRITER_SIGKILL status=$status before COMMIT"
# Hot journal itself is hardlinked only while unopened. No recovery through
# alias; refusal must precede SQLite open. Remove alias, then recover normally.
test -f "$fixture/ledger.sqlite-journal"
ln -- "$fixture/ledger.sqlite-journal" "$stage/hot-journal-alias"
Rscript --vanilla "$probe" journal "$fixture"
rm -- "$stage/hot-journal-alias"
test "$(/usr/bin/stat --format=%h -- "$fixture/ledger.sqlite-journal")" = 1
Rscript --vanilla "$worker" recover "$fixture" "$stage"
set +e; Rscript --vanilla "$worker" lost-ack "$fixture" "$stage"; status=$?; set -e
test "$status" = 88
Rscript --vanilla "$worker" reconcile "$fixture" "$stage"
Rscript --vanilla "$worker" guards "$fixture" "$stage"
# Independent two-process contention/stale plan and original/alias hardlink.
review="$root/tests/integration/hardlink-contention-regression.R"
rm -f "$stage/ready" "$stage/release"
Rscript --vanilla "$review" init "$cont" "$stage"
Rscript --vanilla "$review" writer "$cont" "$stage" &
pid=$!
ready=0
for i in {1..100}; do
 if [[ -f "$stage/ready" ]]; then ready=1; break; fi
 kill -0 "$pid" 2>/dev/null || break
 sleep 0.2
done
test "$ready" = 1
test "$(cat "$stage/ready")" = writer-staged-21
Rscript --vanilla "$review" contender "$cont" "$stage"
touch "$stage/release"
wait "$pid"; pid=""
Rscript --vanilla "$review" after "$cont" "$stage"
Rscript --vanilla "$review" alias "$cont" "$stage"
Rscript --vanilla "$review" tamper "$cont" "$stage"
# Actual owner mismatch in a dedicated disposable fixture, restore afterward.
Rscript --vanilla "$probe" owner-create "$owner"
if sudo -n chown 0:0 "$owner/ledger.sqlite"; then
 Rscript --vanilla "$probe" owner "$owner"
 sudo -n chown "$(id -u):$(id -g)" "$owner/ledger.sqlite"
 sudo -n chown 0:0 "$owner"
 Rscript --vanilla "$probe" owner-dir "$owner"
 sudo -n chown "$(id -u):$(id -g)" "$owner"
else
 echo "ACTUAL_FOREIGN_UID_PROBE_NOT_AVAILABLE sudo chown unavailable"
fi
cd "$root"
Rscript --vanilla -e 'library(fhiretl); testthat::test_file("tests/testthat/test-incremental-ledger.R",stop_on_failure=TRUE); testthat::test_file("tests/testthat/test-input-guard.R",stop_on_failure=TRUE)'
