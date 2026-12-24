# GraphApi

Runs one team's subgraph and joins it to a federated graph. The team writes this file. The platform publishes the schema from the running image, so nobody publishes by hand. The design is in [Platform Graph](../docs/graph.md).

## What it provisions

- **Workload:** an `Api` with the same name and no `host`, so the router is the only way in. Sizing, mesh policy, metrics and identity work as in `Api`.
- **Subgraph registration:** the schema at `/schema.graphql`, read from the same image digest the workload runs. It is published to the named graph's variant.

A change that breaks composition is refused. The router keeps serving the last good schema.

## Parameters

| Parameter | Required | Default | Description |
|---|---|---|---|
| `graph` | yes | - | Name of the `FederatedGraph` in this namespace to join. |
| `image` | yes | - | Container image, pinned by digest. Managed by CI. |
| `size` | no | `sm` | Compute tier. `xs`, `sm`, `md` or `lg`. |
| `replicas` | no | `1` | Number of subgraph replicas, 5 at most. |
| `slo.availability` | no | `99.5` | Percent of requests that must succeed over 28 days. |
| `slo.latencyMs` | no | `250` | 95% of requests must finish within this many milliseconds, over 28 days. |

The image must follow these fixed conventions. None of them is a field.

| Convention | Value |
|---|---|
| Schema location | `/schema.graphql` inside the image |
| Port | `8080` |
| Health | `/healthz` |
| Metrics | `/metrics` on `9090` |
| Endpoint | `/graphql` |

## Example

```yaml
apiVersion: platform.local.lab/v1alpha1
kind: GraphApi
metadata:
  name: foo
  namespace: bar-test
spec:
  parameters:
    graph: bar
    image: ghcr.io/cujarrett/foo@sha256:4f1c...
```

## Operations

```bash
# XR status. SYNCED=composition ran, READY=workload up and schema loaded
kubectl get graphapi -n <namespace>

# Was the schema read from the image, and which digest
kubectl get subgraph <name> -n <namespace> -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'
```
