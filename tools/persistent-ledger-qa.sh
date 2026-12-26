#!/usr/bin/env bash
set -euo pipefail
root="$1"
stage="$(mktemp -d)"
token="$(tr -d '-' </proc/sys/kernel/random/uuid)"
fixture="/tmp/fhiretl-synthetic-ledger-$token"
# token and all cleanup paths generated locally; never accepts outside paths.
cleanup() {
  rm -rf -- "$stage" "$fixture" "$fixture"1 "$fixture"2 "$fixture"3 "$fixture"4 "$fixture"5 "$fixture"6
}
trap cleanup EXIT
export FHIRETL_PERSISTENT_SYNTHETIC=1
test "$(git -C "$root/qa-views-source" rev-parse HEAD)" = 364106e780db7719f5d8e84be09b21ceddd60be9
(cd "$stage"; R CMD build --no-build-vignettes "$root/qa-views-source"; R CMD INSTALL fhirviews_0.6.0.tar.gz)
mkdir "$stage/source"
git -C "$root" archive HEAD | tar -x -C "$stage/source"
(cd "$stage"; R CMD build --no-build-vignettes "$stage/source"; R CMD INSTALL fhiretl_0.2.0.9001.tar.gz)
worker="$root/tests/integration/persistent-ledger-process.R"
Rscript --vanilla "$worker" create "$fixture" "$stage"
Rscript --vanilla "$worker" reopen "$fixture" "$stage"
# A real writer process is killed before COMMIT after staging and signaling.
Rscript --vanilla "$worker" interrupt "$fixture" "$stage" &
pid=$!
ready=0
for i in {1..100}; do
  if [[ -f "$stage/ready" ]]; then ready=1; break; fi
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.2
done
if [[ "$ready" != 1 ]]; then kill -KILL "$pid" 2>/dev/null || true; wait "$pid" || true; exit 1; fi
test "$(cat "$stage/ready")" = staged-41-before-commit
kill -KILL "$pid"
set +e
wait "$pid"
status=$?
set -e
test "$status" = 137
echo "ACTUAL_WRITER_SIGKILL status=$status before COMMIT"
Rscript --vanilla "$worker" recover "$fixture" "$stage"
set +e
Rscript --vanilla "$worker" lost-ack "$fixture" "$stage"
status=$?
set -e
test "$status" = 88
echo "ACTUAL_LOST_ACK_PROCESS_EXIT status=$status"
Rscript --vanilla "$worker" reconcile "$fixture" "$stage"
Rscript --vanilla "$worker" guards "$fixture" "$stage"
# Existing caller-owned in-memory API behavior remains.
cd "$root"
Rscript --vanilla -e 'library(fhiretl); testthat::test_file("tests/testthat/test-incremental-ledger.R",stop_on_failure=TRUE); testthat::test_file("tests/testthat/test-input-guard.R",stop_on_failure=TRUE)'
