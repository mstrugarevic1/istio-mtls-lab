CLUSTER    := istio-mtls-lab
NODE_IMAGE := kindest/node:v1.32.2@sha256:f226345927d7e348497136874b6d207e0b32cc52154ad8323129352923a3142f

.PHONY: help up cluster istio deploy kiali \
	test-mtls test-authz authz-off test-circuit-breaker \
	traffic-on traffic-off faults-on faults-off \
	ambient-install ambient-migrate ambient-verify ambient-rollback \
	lint clean

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-22s %s\n", $$1, $$2}'

up: cluster istio deploy ## Kind cluster + Istio + lab workloads

cluster: ## Create the Kind cluster
	kind create cluster --name $(CLUSTER) --image $(NODE_IMAGE)

istio: ## Install Istio (sidecar mode), Prometheus and Kiali
	./scripts/install-istio.sh

deploy: ## Deploy namespaces and workloads
	kubectl apply -f manifests/base/namespaces.yaml
	kubectl apply -f manifests/base/workloads.yaml
	kubectl wait --for=condition=available --timeout=180s deployment --all -n mesh
	kubectl wait --for=condition=available --timeout=180s deployment --all -n external

kiali: ## Open Kiali
	istioctl dashboard kiali

test-mtls: ## Check PERMISSIVE and STRICT mTLS (leaves STRICT on)
	./scripts/test-mtls.sh

test-authz: ## Apply the httpbin AuthorizationPolicy and check it
	./scripts/test-authz.sh

authz-off: ## Remove the httpbin AuthorizationPolicy
	kubectl delete authorizationpolicy httpbin -n mesh --ignore-not-found

test-circuit-breaker: ## Check the httpbin circuit breaker with fortio
	./scripts/test-circuit-breaker.sh

traffic-on: ## Start background traffic for Kiali
	kubectl apply -f manifests/traffic/generator.yaml

traffic-off: ## Stop background traffic
	kubectl delete -f manifests/traffic/generator.yaml --ignore-not-found

faults-on: ## Return 503 for 50% of whoami requests
	kubectl apply -f manifests/traffic/whoami-faults.yaml

faults-off: ## Remove whoami fault injection
	kubectl delete -f manifests/traffic/whoami-faults.yaml --ignore-not-found

ambient-install: ## Install Ambient components (namespace stays on sidecars)
	./scripts/ambient-install.sh

ambient-migrate: ## Move the mesh namespace to Ambient
	./scripts/ambient-migrate.sh

ambient-verify: ## Check the mesh namespace in Ambient mode
	./scripts/ambient-verify.sh

ambient-rollback: ## Move the mesh namespace back to sidecars
	./scripts/ambient-rollback.sh

lint: ## Offline checks for scripts and manifests
	bash -n scripts/*.sh
	istioctl analyze --use-kube=false manifests

clean: ## Delete the Kind cluster
	kind delete cluster --name $(CLUSTER)
