# Shared helpers. Source from other scripts: source "$(dirname "$0")/lib.sh"

NS="mesh"
LAB_SELECTOR="app.kubernetes.io/part-of=istio-mtls-lab"
ISTIO_MINOR="1.30"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_istioctl() {
  command -v istioctl >/dev/null 2>&1 || die "istioctl is not installed or not on PATH."
  ISTIO_VERSION="$(istioctl version --remote=false 2>/dev/null | awk '/client version:/ {print $3; exit}')"
  [[ "${ISTIO_VERSION}" == "${ISTIO_MINOR}".* ]] || die "This lab requires istioctl ${ISTIO_MINOR}.x; found ${ISTIO_VERSION:-unknown}."
}

# Prints "ambient" or "sidecar".
mesh_mode() {
  local mode
  mode="$(kubectl get namespace "${NS}" -o jsonpath='{.metadata.labels.istio\.io/dataplane-mode}')"
  if [[ "${mode}" == "ambient" ]]; then echo ambient; else echo sidecar; fi
}

restart_lab_workloads() {
  local deployment
  kubectl rollout restart deployment -n "${NS}" -l "${LAB_SELECTOR}"
  for deployment in $(kubectl get deployment -n "${NS}" -l "${LAB_SELECTOR}" -o name); do
    kubectl rollout status "${deployment}" -n "${NS}" --timeout=180s
  done
}

# expect_sidecars yes|no: checks every running lab pod in the mesh namespace.
# Pods that are terminating are skipped; old and new pods overlap briefly after a rollout.
expect_sidecars() {
  local want="$1" line name deleting containers
  while IFS='|' read -r name deleting containers; do
    [[ -z "${name}" || -n "${deleting}" ]] && continue
    if grep -qw istio-proxy <<<"${containers}"; then
      [[ "${want}" == "yes" ]] || die "pod ${name} still has istio-proxy."
    else
      [[ "${want}" == "no" ]] || die "pod ${name} does not have istio-proxy."
    fi
  done < <(kubectl get pods -n "${NS}" -l "${LAB_SELECTOR}" \
    -o jsonpath='{range .items[*]}{.metadata.name}{"|"}{.metadata.deletionTimestamp}{"|"}{.spec.containers[*].name}{"\n"}{end}')
}

# http_code <namespace> <deployment> <curl args...>
# Prints the HTTP status, 000 when the connection fails, or "exec-failed" when kubectl exec fails.
http_code() {
  local ns="$1" deploy="$2" code
  shift 2
  code="$(kubectl exec -n "${ns}" "deploy/${deploy}" -- \
    curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$@" 2>/dev/null)" || true
  echo "${code:-exec-failed}"
}
