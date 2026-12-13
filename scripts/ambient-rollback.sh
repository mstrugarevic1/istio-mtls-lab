#!/usr/bin/env bash
# Moves the mesh namespace back from Ambient to sidecars.
# Ambient components (ztunnel, istio-cni, waypoint) stay installed.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

# Same reason as in ambient-migrate.sh: the policy shape depends on the data plane mode.
if kubectl get authorizationpolicy httpbin -n "${NS}" >/dev/null 2>&1; then
  kubectl delete authorizationpolicy httpbin -n "${NS}"
  echo "Removed the Ambient AuthorizationPolicy. Run 'make test-authz' after rollback."
fi

kubectl label namespace "${NS}" istio-injection=enabled --overwrite
restart_lab_workloads
expect_sidecars yes

kubectl label namespace "${NS}" istio.io/dataplane-mode- istio.io/use-waypoint-

"$(dirname "$0")/test-mtls.sh"
echo "${NS} is back in sidecar mode."
