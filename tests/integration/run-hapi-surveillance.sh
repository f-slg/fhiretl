#!/usr/bin/env bash
# CI only. No arbitrary URL, no host data mounts or credentials.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${FHIRETL_HAPI_TEST:-}" == 1 ]]
image='docker.io/hapiproject/hapi:v8.12.0-2@sha256:0ff86aac4c7bd13a1ee226444a70263bb46ed1c28ef543c30a44f865b80ca04e'
marker="$(openssl rand -hex 16)"
[[ "$marker" =~ ^[0-9a-f]{32}$ ]]
cidfile="$(mktemp)"
rm "$cidfile"
cleanup() {
  status=$?
  trap - EXIT
  if [[ -s "$cidfile" ]]; then
    cid="$(cat "$cidfile")"
    if [[ "$cid" =~ ^[a-f0-9]{64}$ ]]; then
      if (( status != 0 )); then docker logs --tail 60 "$cid" >&2 || true; fi
      docker rm -f --volumes "$cid" >/dev/null || status=1
    fi
  fi
  rm -f "$cidfile"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
docker run -d --cidfile "$cidfile" --label "fhiretl.synthetic.marker=$marker" \
  -p 127.0.0.1::8080 "$image" >/dev/null
cid="$(cat "$cidfile")"
[[ "$cid" =~ ^[a-f0-9]{64}$ ]]
address="$(docker port "$cid" 8080/tcp)"
[[ "$address" =~ ^127\.0\.0\.1:[0-9]+$ ]]
url="http://$address/fhir"
export FHIRETL_HAPI_CONTAINER="$cid" FHIRETL_HAPI_MARKER="$marker" FHIRETL_HAPI_ENDPOINT="$url"
# No credentials or external endpoint; disable proxy escape.
unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
deadline=$((SECONDS + 240))
until curl --noproxy '*' --fail --silent --max-time 5 "$url/metadata" >/dev/null; do
  (( SECONDS < deadline )) || { echo 'Synthetic HAPI startup timed out' >&2; exit 1; }
  sleep 2
done
Rscript tests/integration/hapi-surveillance.R
echo 'Disposable HAPI surveillance roundtrip complete; removing container and its anonymous volumes.'
