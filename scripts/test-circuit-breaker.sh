#!/usr/bin/env bash
# Sends 60 requests with 4 parallel connections to httpbin, first without and then with
# the circuit breaker. Without it all requests succeed; with it some get HTTP 503.
# Removes the circuit breaker at the end.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

REQUESTS=60
RULE="manifests/traffic/httpbin-circuit-breaker.yaml"

run_load() {
  kubectl exec -n "${NS}" deploy/fortio -- \
    fortio load -c 4 -qps 0 -n "${REQUESTS}" http://httpbin:8000/get 2>&1
}

# Reads fortio output on stdin and prints the count for one HTTP code.
code_count() {
  awk -v code="$1" '$1 == "Code" && $2 == code && $3 == ":" {n = $4} END {print n + 0}'
}

kubectl apply -f manifests/traffic/fortio.yaml >/dev/null
kubectl rollout status deployment/fortio -n "${NS}" --timeout=120s >/dev/null

kubectl delete -f "${RULE}" --ignore-not-found >/dev/null
sleep 5
out="$(run_load)"
ok="$(code_count 200 <<<"${out}")"
[[ "${ok}" -eq "${REQUESTS}" ]] || { printf '%s\n' "${out}"; die "baseline expected ${REQUESTS} x 200, got ${ok}"; }
echo "PASS: without circuit breaker ${ok}/${REQUESTS} requests return 200"

kubectl apply -f "${RULE}" >/dev/null
sleep 5
out="$(run_load)"
ok="$(code_count 200 <<<"${out}")"
rejected="$(code_count 503 <<<"${out}")"
kubectl delete -f "${RULE}" >/dev/null
if [[ "${ok}" -le 0 || "${rejected}" -le 0 || $((ok + rejected)) -ne "${REQUESTS}" ]]; then
  printf '%s\n' "${out}"
  die "with circuit breaker expected a mix of 200 and 503, got ${ok} x 200 and ${rejected} x 503"
fi
echo "PASS: with circuit breaker ${ok} requests return 200 and ${rejected} return 503"
