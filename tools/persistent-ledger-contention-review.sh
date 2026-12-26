#!/usr/bin/env bash
set -euo pipefail
root="$1"
stage="$(mktemp -d)"
token="$(tr -d '-' </proc/sys/kernel/random/uuid)"
fixture="/tmp/fhiretl-synthetic-ledger-$token"
pid=""
cleanup() {
 if [[ -n "$pid" ]]; then kill -KILL "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
 rm -rf -- "$stage" "$fixture" "$fixture"A "$fixture"T "$fixture"S
}
trap cleanup EXIT
export FHIRETL_PERSISTENT_SYNTHETIC=1
test "$(git -C "$root/qa-views-source" rev-parse HEAD)" = 364106e780db7719f5d8e84be09b21ceddd60be9
(cd "$stage"; R CMD build --no-build-vignettes "$root/qa-views-source"; R CMD INSTALL fhirviews_0.6.0.tar.gz)
mkdir "$stage/source"
git -C "$root" archive HEAD | tar -x -C "$stage/source"
(cd "$stage"; R CMD build --no-build-vignettes "$stage/source"; R CMD INSTALL fhiretl_0.2.0.9001.tar.gz)
worker="$root/tests/integration/persistent-ledger-contention-review.R"
Rscript --vanilla "$worker" init "$fixture" "$stage"
Rscript --vanilla "$worker" writer "$fixture" "$stage" &
pid=$!
ready=0
for i in {1..100}; do
  if [[ -f "$stage/ready" ]]; then ready=1; break; fi
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.2
done
test "$ready" = 1
test "$(cat "$stage/ready")" = writer-staged-21
Rscript --vanilla "$worker" contender "$fixture" "$stage"
touch "$stage/release"
wait "$pid"
pid=""
Rscript --vanilla "$worker" after "$fixture" "$stage"
Rscript --vanilla "$worker" alias "$fixture" "$stage"
Rscript --vanilla "$worker" tamper "$fixture" "$stage"
