#!/usr/bin/env bash
# Installs Istio (demo profile, sidecar mode) plus Prometheus and Kiali.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_istioctl

# The demo profile is meant for local learning, not for real clusters.
istioctl install --set profile=demo -y

# Use the addon manifests shipped with istioctl if present, otherwise download the matching version.
addons="${ISTIO_DIR:-$(dirname "$(command -v istioctl)")/..}/samples/addons"
if [[ ! -d "${addons}" ]]; then
  addons="https://raw.githubusercontent.com/istio/istio/${ISTIO_VERSION}/samples/addons"
  echo "Downloading addons from ${addons}"
fi

kubectl apply -f "${addons}/prometheus.yaml"
kubectl apply -f "${addons}/kiali.yaml"
kubectl rollout status deployment/prometheus -n istio-system --timeout=180s
kubectl rollout status deployment/kiali -n istio-system --timeout=180s
