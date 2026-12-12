#!/usr/bin/env bash
# Moves the mesh namespace from sidecars to Ambient. Order matters:
# 1. enroll the namespace in Ambient while sidecars still handle traffic
# 2. check traffic
# 3. stop sidecar injection and restart pods, so they come back without sidecars
# 4. check traffic again, now through ztunnel and the waypoint
# PeerAuthentication stays STRICT the whole time.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

# Retries because pods are replaced during migration. whoami may return 503 when faults are on.
check_traffic() {
  local url want code
  for url in http://httpbin:8000/get http://whoami; do
    want="200"
    [[ "${url}" == *whoami ]] && want="200|503"
    for _ in {1..10}; do
      code="$(http_code "${NS}" client-allowed "${url}")"
      [[ "${code}" =~ ^(${want})$ ]] && continue 2
      sleep 2
    done
    die "traffic check failed for ${url}: HTTP ${code}"
  done
}

# The sidecar AuthorizationPolicy uses a pod selector. In Ambient, ztunnel would enforce it
# and cannot evaluate HTTP rules, so remove it. Re-run `make test-authz` after migration.
if kubectl get authorizationpolicy httpbin -n "${NS}" >/dev/null 2>&1; then
  kubectl delete authorizationpolicy httpbin -n "${NS}"
  echo "Removed the sidecar AuthorizationPolicy. Run 'make test-authz' after migration."
fi

kubectl apply -f manifests/ambient/waypoint.yaml
kubectl wait --for=condition=programmed --timeout=120s gateway/waypoint -n "${NS}"

kubectl label namespace "${NS}" istio.io/use-waypoint=waypoint --overwrite
kubectl label namespace "${NS}" istio.io/dataplane-mode=ambient --overwrite
check_traffic

kubectl label namespace "${NS}" istio-injection-
restart_lab_workloads
expect_sidecars no
check_traffic

echo "${NS} now runs in Ambient mode."
