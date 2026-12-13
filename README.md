# Istio mTLS Lab

A local Kind lab for Istio:

- mTLS in `PERMISSIVE` and `STRICT` mode
- authorization by ServiceAccount identity, HTTP method and path
- fault injection and circuit breaking
- migration from sidecar mode to Ambient mode, and back

This is a learning lab, not a production template.

![Istio sidecar, Ambient L4, and Ambient L7 data paths](istio-data-plane-modes.png)

## Requirements

| Tool | Tested version |
| --- | --- |
| Docker | 29.x |
| kind | 0.32.0 (node image `kindest/node:v1.32.2`, pinned in the `Makefile`) |
| kubectl | 1.32 or newer |
| istioctl | 1.30.x |

The Ambient part installs Gateway API CRDs v1.5.1.

## What gets deployed

Namespace `mesh` is in the mesh. Namespace `external` is not.

| Workload | Namespace | ServiceAccount | Role |
| --- | --- | --- | --- |
| `client-allowed` | `mesh` | `client-allowed` | curl client, allowed to call `httpbin` |
| `client-denied` | `mesh` | `client-denied` | curl client, not allowed to call `httpbin` |
| `client-external` | `external` | `client-external` | curl client outside the mesh, plaintext only |
| `httpbin` | `mesh` | `httpbin` | HTTP echo API |
| `whoami` | `mesh` | `whoami` | returns the pod name |
| `traffic-generator` | `mesh` | `traffic-generator` | background traffic for Kiali (`make traffic-on`) |
| `fortio` | `mesh` | `fortio` | load generator for the circuit breaker test |

Each workload has its own ServiceAccount. Istio uses it as the workload identity
(`spiffe://cluster.local/ns/mesh/sa/<name>`), and the authorization policy refers to it.

## Quick start

```sh
make up          # Kind cluster, Istio (sidecar mode), Prometheus, Kiali, workloads
make test-mtls   # PERMISSIVE, then STRICT
make test-authz  # ServiceAccount and HTTP rules for httpbin
make kiali       # open Kiali
```

`make help` lists all targets.

## mTLS

`make test-mtls` applies `manifests/mtls/permissive.yaml`, then `manifests/mtls/strict.yaml`:

| Mode | `client-external` (plaintext) | `client-allowed` (mTLS) |
| --- | --- | --- |
| `PERMISSIVE` | 200 | 200 |
| `STRICT` | connection reset | 200 |

The namespace stays in `STRICT` mode afterwards.

## Authorization

`manifests/authz/` holds one `AuthorizationPolicy` for `httpbin`. Only these identities may call it,
and only with `GET /get` or `GET /headers`:

- `cluster.local/ns/mesh/sa/client-allowed`
- `cluster.local/ns/mesh/sa/traffic-generator`
- `cluster.local/ns/mesh/sa/fortio`

Every other request to `httpbin` gets HTTP 403. Other services are not affected.

`make test-authz` checks:

| Client | Request | Expected |
| --- | --- | --- |
| `client-allowed` | `GET /get`, `GET /headers` | 200 |
| `client-allowed` | `POST /post`, `GET /ip` | 403 |
| `client-denied` | `GET /get` | 403 |
| `client-denied` | `GET whoami` | 200 |

The policy differs by data plane mode, and the script picks the right file:

- **Sidecar** (`httpbin-sidecar.yaml`): `selector` on the httpbin pods; the httpbin sidecar enforces it.
- **Ambient** (`httpbin-ambient.yaml`): `targetRefs` on the httpbin Service; the waypoint enforces it.
  ztunnel only handles L4 and cannot check HTTP methods or paths.

`make ambient-migrate` and `make ambient-rollback` remove the policy. Run `make test-authz` again afterwards.
`make authz-off` removes it manually.

## Traffic management

```sh
make traffic-on            # background traffic; POST /post is denied while authz is on
make faults-on             # 50% of whoami requests return 503
make faults-off
make test-circuit-breaker  # 60 parallel requests to httpbin, with and without the circuit breaker
make traffic-off
```

Kiali with traffic, fault injection and authorization on, in sidecar mode:

![Kiali traffic graph for the mesh namespace](kiali-istio.png)

How to read it:

- Squares are workloads, triangles are Services, arrows are HTTP requests.
- Green arrows succeed, red arrows return errors. Labels show requests per second and error rate.
- A lock on an arrow means the traffic uses mTLS.
- `client-allowed → httpbin` is green: its identity is allowed.
- `client-denied → httpbin` fails 100%: the policy returns 403.
- `traffic-generator → httpbin` fails about 50%: `GET` is allowed, `POST` gets 403.
- Requests to `whoami` fail about 50%: fault injection returns 503.

## Ambient mode

```sh
make ambient-install   # Gateway API CRDs, Ambient profile, waypoint; mesh keeps sidecars
make ambient-migrate   # mesh moves to ztunnel + waypoint
make ambient-verify    # pass/fail checks
make test-authz        # Ambient version of the policy
make test-circuit-breaker
make ambient-rollback  # back to sidecars; Ambient components stay installed
```

`ambient-migrate` enrolls the namespace in Ambient while sidecars still handle traffic,
checks traffic, removes sidecar injection, restarts the pods, and checks traffic again.
`PeerAuthentication` stays `STRICT` throughout, so ztunnel keeps rejecting plaintext.

| | Sidecar | Ambient |
| --- | --- | --- |
| Proxy | Envoy in every pod | ztunnel per node, waypoint per namespace |
| L4 mTLS | sidecar | ztunnel |
| HTTP rules (routing, faults, authz by method/path) | sidecar | waypoint |
| Debugging | `istioctl proxy-status` | `istioctl ztunnel-config workloads` |

Fault injection uses a `VirtualService`. With waypoints this is Alpha in Istio 1.30. Gateway API
`HTTPRoute` is the stable Ambient API, but it cannot express a 50% abort.

## Layout

```text
Makefile              entry point, see `make help`
manifests/base/       namespaces, workloads, ServiceAccounts
manifests/mtls/       PeerAuthentication
manifests/authz/      AuthorizationPolicy for sidecar and Ambient mode
manifests/traffic/    traffic generator, fortio, fault injection, circuit breaker
manifests/ambient/    waypoint
scripts/              install, test and migration scripts
```

## Cleanup

```sh
make clean   # deletes the Kind cluster
```

On a cluster that is not Kind, delete the `mesh` and `external` namespaces instead.
