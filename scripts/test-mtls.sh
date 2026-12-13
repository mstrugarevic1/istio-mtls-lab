#!/usr/bin/env bash
# PERMISSIVE: client-external (plaintext) reaches httpbin.
# STRICT:     client-external is rejected, client-allowed (mTLS) still works.
# Leaves the namespace in STRICT mode.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

external_code() { http_code external client-external "http://httpbin.${NS}:8000/get"; }
mesh_code() { http_code "${NS}" client-allowed http://httpbin:8000/headers; }

# wait_for <expected code> <function>: policy changes take a few seconds to reach the proxies.
wait_for() {
  local want="$1" fn="$2" got
  for _ in {1..20}; do
    got="$("${fn}")"
    [[ "${got}" == "${want}" ]] && return 0
    sleep 2
  done
  die "${fn} expected ${want}, got ${got}"
}

kubectl apply -f manifests/mtls/permissive.yaml >/dev/null
wait_for 200 external_code
echo "PASS: PERMISSIVE - client-external (plaintext) gets 200"
wait_for 200 mesh_code
echo "PASS: PERMISSIVE - client-allowed (mTLS) gets 200"

kubectl apply -f manifests/mtls/strict.yaml >/dev/null
# 000 = connection reset; the server side refuses plaintext.
wait_for 000 external_code
echo "PASS: STRICT - client-external (plaintext) is rejected"
wait_for 200 mesh_code
echo "PASS: STRICT - client-allowed (mTLS) gets 200"
