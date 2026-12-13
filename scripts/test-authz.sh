#!/usr/bin/env bash
# Applies the httpbin AuthorizationPolicy for the current data plane mode and checks it.
# The policy stays applied; remove it with: make authz-off
set -euo pipefail
source "$(dirname "$0")/lib.sh"

mode="$(mesh_mode)"
kubectl apply -f "manifests/authz/httpbin-${mode}.yaml" >/dev/null
echo "Applied manifests/authz/httpbin-${mode}.yaml"

failed=0

# check <expected code> <client> <description> <curl args...>
check() {
  local want="$1" client="$2" desc="$3" got
  shift 3
  for _ in {1..15}; do
    got="$(http_code "${NS}" "${client}" "$@")"
    [[ "${got}" == "${want}" ]] && break
    sleep 2
  done
  if [[ "${got}" == "${want}" ]]; then
    echo "PASS: ${client} ${desc} -> ${got}"
  else
    echo "FAIL: ${client} ${desc} -> ${got}, expected ${want}" >&2
    failed=1
  fi
}

check 200 client-allowed "GET /get"     http://httpbin:8000/get
check 200 client-allowed "GET /headers" http://httpbin:8000/headers
check 403 client-allowed "POST /post"   -X POST http://httpbin:8000/post
check 403 client-allowed "GET /ip"      http://httpbin:8000/ip
check 403 client-denied  "GET /get"     http://httpbin:8000/get
# The policy only targets httpbin; other services are not affected.
check 200 client-denied  "GET whoami"   http://whoami

exit "${failed}"
