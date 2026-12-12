#!/usr/bin/env bash
# Upgrades the existing Istio install to the Ambient profile and deploys the waypoint.
# The mesh namespace keeps using sidecars; nothing is migrated yet.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

GATEWAY_API_URL="https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.5.1/experimental-install.yaml"

require_istioctl

if ! kubectl get crd gateways.gateway.networking.k8s.io httproutes.gateway.networking.k8s.io >/dev/null 2>&1; then
  kubectl apply --server-side -f "${GATEWAY_API_URL}"
fi

istioctl upgrade --set profile=ambient --skip-confirmation

kubectl rollout status deployment/istiod -n istio-system --timeout=180s
kubectl rollout status daemonset/istio-cni-node -n istio-system --timeout=180s
kubectl rollout status daemonset/ztunnel -n istio-system --timeout=180s

# Restart so the sidecars pick up the HBONE config they need to talk to Ambient workloads.
restart_lab_workloads
expect_sidecars yes

kubectl apply -f manifests/ambient/waypoint.yaml
kubectl wait --for=condition=programmed --timeout=120s gateway/waypoint -n "${NS}"

echo "Ambient components installed. ${NS} still uses sidecars; the waypoint is ready but not used yet."
