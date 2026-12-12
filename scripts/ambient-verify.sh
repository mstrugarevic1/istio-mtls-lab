#!/usr/bin/env bash
# Pass/fail checks for the mesh namespace in Ambient mode.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

failed=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1" >&2; failed=1; }

label() {
  kubectl get namespace "$1" -o jsonpath="{.metadata.labels.${2//./\\.}}"
}

check() {
  local desc="$1"
  shift
  if ( "$@" ) >/dev/null 2>&1; then pass "${desc}"; else fail "${desc}"; fi
}

[[ "$(label "${NS}" istio.io/dataplane-mode)" == "ambient" ]] && pass "${NS} has istio.io/dataplane-mode=ambient" || fail "${NS} is not labeled for Ambient"
[[ "$(label "${NS}" istio.io/use-waypoint)" == "waypoint" ]] && pass "${NS} has istio.io/use-waypoint=waypoint" || fail "${NS} does not use the waypoint"
[[ -z "$(label "${NS}" istio-injection)" ]] && pass "${NS} has no istio-injection label" || fail "${NS} still has istio-injection"
[[ -z "$(label external istio.io/dataplane-mode)$(label external istio-injection)" ]] && pass "external stays outside the mesh" || fail "external is enrolled in the mesh"

check "ztunnel is ready"          kubectl rollout status daemonset/ztunnel -n istio-system --timeout=60s
check "istio-cni-node is ready"   kubectl rollout status daemonset/istio-cni-node -n istio-system --timeout=60s
check "waypoint is programmed"    kubectl wait --for=condition=programmed --timeout=60s gateway/waypoint -n "${NS}"
check "lab pods have no sidecar"  expect_sidecars no

workloads="$(istioctl ztunnel-config workloads -n istio-system --workload-namespace "${NS}" 2>/dev/null || true)"
grep -q HBONE <<<"${workloads}" && pass "ztunnel uses HBONE for ${NS} workloads" || fail "ztunnel does not show HBONE for ${NS}"

[[ "$(kubectl get peerauthentication default -n "${NS}" -o jsonpath='{.spec.mtls.mode}' 2>/dev/null)" == "STRICT" ]] \
  && pass "${NS} requires STRICT mTLS" || fail "${NS} is not in STRICT mTLS mode"

[[ "$(http_code "${NS}" client-allowed http://httpbin:8000/get)" == "200" ]] && pass "client-allowed reaches httpbin" || fail "client-allowed cannot reach httpbin"
[[ "$(http_code "${NS}" client-allowed http://whoami)" =~ ^(200|503)$ ]] && pass "client-allowed reaches whoami" || fail "client-allowed cannot reach whoami"
[[ "$(http_code external client-external "http://httpbin.${NS}:8000/get")" == "000" ]] && pass "client-external (plaintext) is rejected" || fail "client-external reaches httpbin despite STRICT mTLS"

exit "${failed}"
