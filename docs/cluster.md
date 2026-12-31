# Cluster

Node 1 runs Proxmox VE. Four Talos Linux VMs on it form `workloads-prod-a`. All state lives in this repo, and ArgoCD makes the cluster match it.

## Hardware

Everything sits on VLAN 10 (`192.168.10.0/24`). Node 1 is a Minisforum MS-A2 with 96 GB of memory and a 2 TB NVMe drive. The full parts list is in [#135](https://github.com/cujarrett/homelab/issues/135).

| Machine | IP | Role |
|---|---|---|
| Node 1 | `192.168.10.100` | Proxmox host. Runs the kiosk display and the Tailscale subnet router |
| `workloads-prod-a-control-plane-1` | `192.168.10.141` | Control plane. Its taint keeps workloads off it |
| `workloads-prod-a-worker-1` to `-3` | `192.168.10.142` to `.144` | Workers. Each has a 300 GB disk for Longhorn |

- Node 1: `ssh root@192.168.10.100`.
- Node 1's web UI: `https://node-1.local.lab:8006`. Its firewall allows it over Tailscale, and from fleet-hub for Cluster API.
- Node 1's firewall rules live in [proxmox/cluster.fw](../proxmox/cluster.fw).
- Six setup files live only on node 1, so copy them to a new Proxmox node: `/usr/local/sbin/tailscale-pve-cert` with its systemd service and timer, `/etc/ssh/sshd_config.d/10-keys-only.conf`, `/etc/sysctl.d/99-tailscale.conf` and `/etc/cron.d/node-updates-metrics`.
- Cluster API's Proxmox login comes from [proxmox/cluster-api-access.sh](../proxmox/cluster-api-access.sh). It can change only the VMs in the `capi` pool.
- `kubectl` reaches both clusters. The dotfiles load `~/.talos/workloads-prod-a/kubeconfig` and `~/.kube/fleet-hub`. `kubectx prod-a` and `kubectx fleet-hub` swap clusters in every open terminal.
- Talos VMs have no SSH. Use `talosctl`. The dotfiles point `TALOSCONFIG` at `~/.talos/workloads-prod-a/talosconfig`, and Parameter Store keeps a copy under `/talos/workloads-prod-a/`.

| Part | Model | Notes |
|---|---|---|
| Gateway | Ubiquiti UDR7 | `192.168.1.1` |
| Switch | Ubiquiti Flex 2.5G | |
| Display | 7.84" touch display, 1280x400 | Node 1 drives it. See [Kiosk](./kiosk/README.md) |

## Maintenance window

Scheduled work that can cause an outage runs from 3am to 6am Central, every night. Most nights nothing needs a restart.

| Time | Job | What goes down |
|---|---|---|
| 3am | [proxmox-updates](../proxmox/proxmox-updates) | New kernel: node 1 reboots, and every site is down for a few minutes. New QEMU: one VM restarts at a time, so apps with one copy blip |
| 4am to 6am | [tuppr](../cluster/tuppr/talos-upgrade.yaml), after a Talos PR merges | One VM reboots at a time, so apps with one copy blip |

- Both wait until the cluster is healthy, and stop if it stays unhealthy.
- A new automated job that can cause an outage belongs in this window.
- App and chart updates that Renovate merges roll out at any hour.

## Stack

| Layer | Tool | Notes |
|---|---|---|
| Kubernetes | Talos Linux | VMs on Proxmox |
| GitOps | ArgoCD | See [GitOps](#gitops) |
| Ingress | Traefik | A DaemonSet behind the LoadBalancer IP `192.168.10.210` |
| TLS | cert-manager | Issues the two Gateway certs and Garage's |
| Storage | Longhorn | StorageClasses listed below |
| DNS | AdGuard Home | Two copies behind the LoadBalancer IP `192.168.10.53` |
| Public access | Cloudflare Tunnel | Two `cloudflared` replicas. The token is in the Secret `cloudflare-tunnel-token` |
| Platform | Crossplane | Thirteen XR types for teams. See [Platform → Offerings](../platform/README.md#offerings) |
| CNI | Cilium | Pod networking, Services and NetworkPolicy. Replaces kube-proxy, and hands out LAN IPs to LoadBalancer Services |
| Service mesh | Istio | Sidecars chained onto Cilium, for workload mTLS |
| Metrics | kube-prometheus-stack | Prometheus, Grafana, Alertmanager. See [Monitoring](#monitoring) |
| Logs | Loki | Fed by an Alloy DaemonSet |
| Databases | CloudNativePG | Runs the Postgres behind every private-cloud `Sql` |
| Object storage | Garage | One replica on two-copy Longhorn volumes. Its operator makes buckets and keys |
| Messaging | NATS JetStream | Three replicas. NACK manages Stream and Consumer CRDs |
| GraphQL | Apollo operator and router | Join each team's subgraph into one supergraph. See [Platform Graph](../platform/docs/graph.md) |
| Secrets | External Secrets Operator | Renders cluster-setup credentials from AWS SSM Parameter Store. See [External Secrets](./external-secrets.md) |
| Workload identity | SPIRE | Chart from `spiffe.github.io/helm-charts-hardened`. See [SPIRE OIDC Federation](./spire-oidc-federation.md) |
| Promotion | Kargo | Official chart, signed in with the admin account |
| Workflows | Temporal | Official chart. One Postgres StatefulSet holds both its databases |
| Vulnerability scanning | Trivy operator | Scans every workload image for the Security dashboard. fleet-hub runs its own copy, which `/cve-check` reads |
| Runtime detection | Tetragon | Alerts when Apache, nginx or MariaDB starts a program, such as a shell |

- Ingress
  - Every route is a Gateway API `HTTPRoute` on the shared `traefik-gateway` in `kube-system`.
  - The gateway serves one HTTPS listener with the certs in [cluster/traefik/certificates.yaml](../cluster/traefik/certificates.yaml).
- TLS
  - `.local.lab` hosts: the local CA issuer `local-lab-ca-issuer`.
  - Public hosts: Let's Encrypt (staging and prod) through a Cloudflare DNS-01 challenge.
  - The Gateway holds two certs, so workloads issue no certs. One covers every public host. The other is the `*.local.lab` wildcard.
  - Workload mTLS uses Istio's own CA (`istio-ca-secret`), not cert-manager.
- Service mesh
  - Platform workloads run STRICT mTLS.
  - Inbound, an `AuthorizationPolicy` allows the workload's declared `provides`.
  - Outbound, `REGISTRY_ONLY` egress allows its declared `consumes`.
  - A call passes only when both sides agree. See [Platform Connections](../platform/docs/connections.md).
  - Proxy, pilot and CNI images are distroless, so `istio-proxy` has no shell. Debug it with `kubectl debug`.
- GraphQL
  - Two installs, `apollo-operator-test` and `apollo-operator-prod`. Each has its own key and watches only its own lane.
  - Chart: `registry-1.docker.io/apollograph`.
  - Router image: `ghcr.io/apollographql/router`.
- Secrets
  - The `ClusterSecretStore` `aws-parameter-store` signs in as the IAM user `eso-reader`, which reads only `/homelab/`.
  - `aws-eso-creds` is the only hand-created Secret.
- Workload identity
  - X.509 SVIDs: for AWS IAM Roles Anywhere.
  - JWT-SVIDs: verified with the keys published at `oidc.mattjarrett.dev`.
- Promotion
  - Warehouses poll, so the public webhook receiver is off.
  - Argo Rollouts runs only the AnalysisRuns that verify a Stage. No app deploys with Rollouts.
- Vulnerability scanning
  - Istio injects sidecars at pod creation, so `cluster/monitoring/istio-proxy-scan.yaml` gives Trivy their image.

Longhorn's StorageClasses are below. StorageClass parameters can't change in place. Delete the StorageClass and let ArgoCD recreate it. Existing volumes keep their settings.

| StorageClass | Reclaim | Use |
|---|---|---|
| `longhorn` | Delete, two copies | The default |
| `longhorn-retain` | Retain, two copies | Stateful platform XRs |
| `longhorn-delete` | Delete, one copy | Short-lived data such as Launchpad sandboxes |

## Namespaces

Each cluster tool runs in its own namespace. Each workspace gets one namespace too.

Cluster tools:

| Namespace | Runs | Notes |
|---|---|---|
| `argocd` | ArgoCD | At `argocd.local.lab` |
| `monitoring` | kube-prometheus-stack, prometheus-sump-pump, prometheus-cluster-availability, the blackbox and json exporters, Loki and Alloy | See [Monitoring](#monitoring) |
| `longhorn-system` | Longhorn | At `longhorn.local.lab` |
| `adguard` | AdGuard Home | |
| `cloudflare` | cloudflared | |
| `cert-manager` | cert-manager | |
| `crossplane-system` | Crossplane | Compositions, XRDs and providers |
| `istio-system` | Istio | `istiod` and the `istio-cni-node` DaemonSet |
| `nats` | NATS and NACK | |
| `cnpg-system` | CloudNativePG operator | Each database runs in its `Sql`'s namespace |
| `garage` | Garage and its operator | The operator can read and write Secrets in every namespace, because it writes each app's key |
| `external-secrets` | External Secrets Operator | Every store and `ExternalSecret` is in `cluster/external-secrets/` |
| `kyverno` | Kyverno | Admission, background, cleanup and reports controllers. Enforces workspace and namespace rules. Sent from fleet-hub by [fleet-hub/kyverno.yaml](../fleet-hub/kyverno.yaml) |
| `spire-server` | SPIRE | An agent DaemonSet on every node, and the OIDC discovery provider for `oidc.mattjarrett.dev`. The chart also creates `spire-system`, which stays empty |
| `apollo-operator-test`, `apollo-operator-prod` | Apollo operator | One each |
| `trivy-system` | Trivy operator | Sent from fleet-hub by [fleet-hub/trivy-operator-clusters.yaml](../fleet-hub/trivy-operator-clusters.yaml) |
| `kargo` | Kargo | UI at `kargo.local.lab`. The chart also creates `kargo-system-resources` and `kargo-shared-resources` |
| `kargo-storefront` | Kargo project | Promotes storefront subgraph images from `graph-test` to `graph-prod` |
| `argo-rollouts` | Argo Rollouts controller | Runs only the AnalysisRuns Kargo creates |
| `temporal` | Temporal and `temporal-postgres` | Postgres has 5Gi on `longhorn-retain`. UI at `temporal.local.lab`, signed in through Entra |
| `temporal-namespace-controller` | temporal-namespace-controller | Creates, corrects and deletes Temporal namespaces from `TemporalNamespace` resources |
| `entra-controller` | entra-controller | Creates, corrects and deletes the Entra apps, roles and grants of workload apps. The apps of Temporal and temporal-namespace-controller are [made by hand](../cluster/entra-controller/README.md) |
| `platform-exporter` | platform-exporter | Platform metrics, scraped through `platform-exporter-servicemonitor`. Sent from fleet-hub by [fleet-hub/platform-exporter.yaml](../fleet-hub/platform-exporter.yaml) |
| `reloader` | Stakater Reloader | Restarts a workload when a ConfigMap it names changes. Sent from fleet-hub by [fleet-hub/reloader.yaml](../fleet-hub/reloader.yaml) |
| `open-cluster-management` | The fleet-hub agent | Its operator also creates `open-cluster-management-agent`, which runs the agent. See [Join a cluster to fleet-hub](#join-a-cluster-to-fleet-hub) |
| `system-upgrade` | tuppr | Upgrades Talos when a version PR merges. Pods here can get admin on every node |

More on some namespaces:

- `kargo-storefront`
  - Freight reaches prod only after both schemas pass a check against prod, with the graph key in `/homelab/kargo/apollo-graph-key`.
  - Kargo creates the namespace from the `Project` in [cluster/kargo/storefront.yaml](../cluster/kargo/storefront.yaml).
- `reloader`
  - It watches only workloads annotated `reloader.stakater.com/auto`. The Api composition sets that when `configFrom` is used.
  - It ignores Secrets, because they reach apps as files that kubelet refreshes in place.

Workspaces are below. Capitalised names such as Spa and Api are platform XR types.

| Namespace | Runs | Notes |
|---|---|---|
| `mattjarrett-com` | WordPress (Wordpress) | `mattjarrett.com`. 7Gi wp-content, 1Gi MariaDB |
| `kentjarrett-com` | WordPress (Wordpress) | `kentjarrett.com`. 10Gi wp-content, 2Gi MariaDB |
| `mattjarrett-dev` | Angular SPA (Spa) | `mattjarrett.dev` |
| `jerks` | Angular SPA (Spa) | `jerks.mattjarrett.dev` |
| `roundtrip` | Static page (Spa) | `roundtrip.mattjarrett.dev` |
| `homelab-stats` | Api, ManagedSecret | Live homelab numbers for `mattjarrett.dev`, `jerks.mattjarrett.dev` and `roundtrip.mattjarrett.dev`. Each site's nginx proxies `/api/stats/` here |
| `blog` | HTTPRoute | Redirects `blog.mattjarrett.dev` to `mattjarrett.dev` |
| `my-vinyl` | Spa, Api, Cache, ManagedSecret | `myvinyl.mattjarrett.dev` |
| `js-pollock` | Spa | `jspollock.mattjarrett.dev` |
| `sump-pump` | Api ×2, Topic, Subscription | IoT sump pump bridge and consumer |
| `weather-exporter` | Api | Rain and temperature from open-meteo, to compare with the sump pump |
| `github-exporter` | Api, ManagedSecret | Pull request, auto-merge and workflow metrics across the account's repos |
| `aws-cost-exporter` | Api, ManagedSecret | The AWS bill per month for the last 15 months, read from CloudWatch |
| `launchpad` | Spa, Api, ManagedSecret, WorkflowSpace | `launchpad.mattjarrett.dev`. The Spa's nginx proxies `/api/` to `launchpad-api`, an internal BFF (backend for the frontend) that provisions short-lived demo sandboxes |
| `platform-connections-demo` | Api ×3, Spa, NoSql | Service mesh walkthrough at `connections.mattjarrett.dev`. Two callers run one image and differ only in what they declare |
| `platform-graph-demo` | Api, Spa | Schema management walkthrough at `graph.mattjarrett.dev`. The backend runs fixed queries against the `graph-prod` router under a call budget. It reads GitHub every ten minutes |
| `graph-test` | GraphApi ×2, FederatedGraph | `records` and `reviews` subgraphs, one repo each (`storefront-records`, `storefront-reviews`). Composed into `storefront-homelab@test`. Router at `graph-test.local.lab` |
| `graph-prod` | GraphApi ×2, FederatedGraph | The same subgraphs at the digests Kargo promotes from test. Composed into `storefront-homelab@prod`. Router at `graph-prod.local.lab`. Only the operator in `apollo-operator-prod` publishes here, with its own key |
| `graph-pr-<subgraph>-<number>` | GraphApi, FederatedGraph | One per open PR in `storefront-records` or `storefront-reviews`. Serves every `graph-test` subgraph, with the PR's subgraph in its place. Closing the PR deletes it. See [Platform Graph → PR environments](../platform/docs/graph.md#pr-environments) |

## Networking

Public traffic comes in through Cloudflare Tunnel. Traefik terminates TLS and routes to Services.

| Traffic | Path |
|---|---|
| Public | Internet → Cloudflare → `cloudflared` → Traefik, a DaemonSet on every node → pod, in plain text on the app port (PERMISSIVE) |
| Internal | AdGuard's wildcard DNS entry sends `*.local.lab` to Traefik on `192.168.10.210` |
| Off network | A Tailscale subnet router on node 1 exposes `192.168.10.0/24`. Split DNS in the Tailscale admin console resolves `*.local.lab` through AdGuard |
| Pod to pod | Cilium across the VMs, unencrypted. Istio adds mTLS in meshed namespaces |

## Hostnames

Internal names end in `.local.lab` and resolve over Tailscale. Public names route through Cloudflare Tunnel.

### Internal

Each uses `local-lab-ca-issuer` (a self-signed CA), with TLS on Traefik's `websecure` entrypoint. AdGuard Home holds the wildcard rewrite `*.local.lab → 192.168.10.210`.

`adguard`, `argocd`, `grafana`, `prometheus`, `longhorn`, `graph-test`, `graph-prod`, `my-vinyl-api`, `sump-pump-bridge`, `temporal` and `kargo`, each followed by `.local.lab`.

### How clients resolve

AdGuard at `192.168.10.53` answers VLAN 10 and devices on Tailscale. Check with `scutil --dns` on a Mac.

- Home network: it uses public DNS. The router keeps it out of VLAN 10.
- Tailscale: split DNS sends `local.lab` to AdGuard.
- Talos VMs: they ask the UDR7, so a cluster never depends on its own AdGuard to pull images.

### Public

All of these route through Cloudflare Tunnel. Add one with the `/add-cloudflare-tunnel-hostname` skill.

| Hostname | Serves |
|---|---|
| `mattjarrett.com` | WordPress |
| `kentjarrett.com` | WordPress |
| `mattjarrett.dev` | Static site |
| `jerks.mattjarrett.dev` | Live map of scanner requests, with `/api/stats/` proxied to `homelab-stats` |
| `roundtrip.mattjarrett.dev` | Animated trip along one request's path, with `/api/stats/` proxied to `homelab-stats` |
| `blog.mattjarrett.dev` | Redirect to the blog section of `mattjarrett.dev` |
| `myvinyl.mattjarrett.dev` | my-vinyl SPA |
| `jspollock.mattjarrett.dev` | js-pollock SPA |
| `launchpad.mattjarrett.dev` | Launchpad UI, with `/api/` proxied to the internal BFF |
| `connections.mattjarrett.dev` | Service mesh walkthrough |
| `graph.mattjarrett.dev` | Schema management walkthrough |
| `argocd-webhook.mattjarrett.dev` | GitHub push webhooks from `homelab-workspaces` for ArgoCD. Only `/api/webhook` and `/applicationset/api/webhook` route |
| `oidc.mattjarrett.dev` | SPIRE OIDC discovery and JWKS. The JWKS sits under `/.well-known/keys`, because Cloudflare's bot protection returns 403 to datacenter callers elsewhere on the zone |
| `*.mattjarrett.dev` | Launchpad sandboxes, which are visitors' 10-minute demo apps. The sandbox `cosmic-taco` runs in the namespace `guest-cosmic-taco`. Its website is `cosmic-taco.mattjarrett.dev` and its API is `cosmic-taco-api.mattjarrett.dev`. Any name not in this table goes to Traefik port 8444, which serves sandboxes. A name with no running sandbox gets the site's 404 page, through [unused-names.yaml](../cluster/traefik/unused-names.yaml) |

## Monitoring

kube-prometheus-stack, Loki and Alloy run in the `monitoring` namespace.

| Component | Runs as | Retention | Storage |
|---|---|---|---|
| Prometheus (main) | `monitoring-kube-prometheus-prometheus`, port 9090 | 30d | 35Gi PVC |
| Prometheus (sump-pump) | `prometheus-sump-pump`, port 9090, no node pinning | 18250d | 2Gi PVC on `longhorn-retain` |
| Prometheus (cluster-availability) | `prometheus-cluster-availability` | 1825d | 2Gi PVC on `longhorn-retain` |
| Grafana | | | 2Gi PVC |
| Loki | StatefulSet `loki`, SingleBinary, filesystem, compactor on | 30d | 5Gi PVC (`storage-loki-0`) |
| Alloy | A DaemonSet that ships logs to `http://loki.monitoring.svc.cluster.local:3100` | | |
| Alertmanager | | | 2Gi PVC |

More on some components:

- Prometheus (sump-pump)
  - Scrapes sump-pump-bridge, sump-pump-consumer and weather-exporter.
  - Grafana datasource UID: `sump-pump-archive`.
  - **The PVC mounts at the `prometheus-db/` subdirectory.** Migration jobs must write blocks there, never to the PVC root.
- Prometheus (cluster-availability)
  - Keeps node `up`, node boot time, the internet probe and token value from `github-exporter`.
  - Grafana datasource UID: `cluster-availability-archive`.
- Grafana
  - Admin secret: `grafana-admin-secret`. Anonymous viewer access is on.
  - The Loki datasource is set up. A sidecar loads dashboards from the `monitoring` namespace only.
- Loki
  - Streams labelled `log_type="access"` (US visitors) and `log_type="sandbox"` (sandbox launches) keep 365 days for the visitor maps.
  - Query results are cached in-process and split by day. A repeat year-long query computes only today.
  - `argocd` makes about 60% of all log volume. Check it first if the PVC fills.
- Alertmanager
  - Cluster alerts tell the cluster's maintainer that something is wrong.
  - Workload alerts tell a workload's owner that something needs them, such as a stalled Kargo promotion. They carry the label `audience: workload` and no `severity`.
  - Workload alerts post to the `#homelab-workload-alerts` Discord channel with a 📦 title. Cluster alerts keep the main channel. The dashboards count the two kinds in separate panels.
  - `StoreItemInStock` watches the Minisforum store for the Homelab 2.0 node bundle. json-exporter reads the store's product data every 5 minutes.
- Alloy
  - Drops Traefik access log lines from non-US visitors, bots and scripts.
  - Replaces the visitor IP with a salted hash. The salt comes from `/homelab/monitoring/visitor-salt`.

### Resizing a StatefulSet PVC

A StatefulSet's `volumeClaimTemplates` can't change. Raising `size:` in Git does nothing, and ArgoCD fails with `updates to statefulset spec ... are forbidden`. Expand the PVC first, then recreate the StatefulSet so its template matches.

```bash
kubectl patch pvc <pvc> -n <namespace> -p '{"spec":{"resources":{"requests":{"storage":"<new-size>"}}}}'
kubectl delete sts <name> -n <namespace> --cascade=orphan   # keeps the pod and PVC alive
argocd app sync <app> --grpc-web                            # recreates the STS; it adopts the running pod
```

Skip the recreate and the app stays OutOfSync for good. Any later pod recreate also comes back at the old size.

### Grafana Dashboards

Each dashboard is a ConfigMap named `grafana-dashboard-*.yaml` in [cluster/monitoring/](../cluster/monitoring/). It carries the label `grafana_dashboard: "1"` and holds its own UID. List them with `ls`. Test with `kubectl apply -f` before committing.

| Rule | Detail |
|---|---|
| Colors | Follow [Dashboard Colors](../cluster/monitoring/dashboard-colors.md). Lime, amber and red mean health. Everything else uses cyan, blue, magenta or paper white |
| Node 1 kiosk | 1280×400. One `grafana-dashboard-kiosk-*.yaml` file per page, each 10 grid units tall, which fills the screen. Canvas element positions are percentages of the width (`scale`), so a page also fills a laptop's browser. A tap shows back, next and the time range. See [Kiosk → Touch](./kiosk/README.md#touch) |
| Node 1 playlist | [grafana-playlist-kiosk.yaml](../cluster/monitoring/grafana-playlist-kiosk.yaml). A sync hook applies it, and overwrites edits made in the Grafana UI |

### Traefik Prometheus label quirk

Prometheus renames the `service` label on Traefik metrics to `exported_service`. Always query `exported_service=~"..."`.

Current series look like `httproute-{namespace}-{route}-gw-…-svc-{namespace}-{servicename}-{n}@kubernetesgateway`. Older ones look like `{namespace}-{servicename}-{port}@kubernetes`. Prefix patterns with `(.*-svc-)?` to match both.

| Host | Pattern |
|---|---|
| `mattjarrett.dev` | `(.*-svc-)?(mattjarrett-dev-mattjarrett-dev.*\|web-mattjarrett-dev.*)` (both exist) |
| `jerks.mattjarrett.dev` | `(.*-svc-)?(mattjarrett-dev-jerks.*\|jerks-jerks.*)` |
| `mattjarrett.com` | `(.*-svc-)?(mattjarrett-com-mattjarrett-com-wordpress.*)` |
| `myvinyl.mattjarrett.dev` | `(.*-svc-)?(my-vinyl-my-vinyl.*)` |
| `jspollock.mattjarrett.dev` | `(.*-svc-)?(js-pollock-js-pollock.*)` |

## GitOps

ArgoCD applies this repo as an app-of-apps. The root Application, `cluster/argocd/bootstrap.yaml`, applies every Application in `cluster/argocd/`. The `cluster-apps` ApplicationSet adds one Application per plain directory under `cluster/`.

- Every app uses `automated: { prune: true, selfHeal: true }`, so the cluster follows each push.
- Most apps use `ServerSideApply: true`.
- Cluster-setup Secrets come from AWS Parameter Store and never sit in Git. See [External Secrets](./external-secrets.md).

### AppProjects

Five projects group the Applications. Each limits which source repos its apps may use.

| Project | Allowed source repos | Contents |
|---|---|---|
| `platform` | homelab git, `argoproj.github.io/argo-helm`, `charts.crossplane.io/stable` | ArgoCD, Crossplane, compositions, bootstrap |
| `cluster` | homelab git, `nats-io.github.io/k8s/helm/charts`, `charts.jetstack.io`, `spiffe.github.io/helm-charts-hardened`, `charts.external-secrets.io`, `blob.istio.io/istio-release/charts`, `kyverno.github.io/kyverno`, `stakater.github.io/stakater-charts`, `charts.longhorn.io`, `registry-1.docker.io/apollograph`, `go.temporal.io/helm-charts`, `ghcr.io/akuity/kargo-charts`, `ghcr.io/home-operations/charts`, `ghcr.io/rajsinghtech/charts`, `argoproj.github.io/argo-helm`, `open-cluster-management.io/helm-charts`, `cloudnative-pg.io/charts`, `helm.cilium.io`, `traefik.github.io/charts`, `github.com/kubernetes-sigs/gateway-api` | Cilium, Tetragon, Longhorn, Traefik, cert-manager, AdGuard, Cloudflare, NATS and NACK, SPIRE, Istio, Kyverno, External Secrets, Reloader, Apollo operator, CloudNativePG, Garage, Temporal, temporal-namespace-controller, entra-controller, Kargo, Argo Rollouts, tuppr, the fleet-hub agent, the blog |
| `observability` | homelab git, `prometheus-community.github.io/helm-charts`, `grafana.github.io/helm-charts`, `aquasecurity.github.io/helm-charts` | kube-prometheus-stack, Loki, Alloy, platform-exporter, Trivy operator, blackbox and json exporters |
| `workloads` | homelab-workspaces git | Every workspace app, one Application per homelab-workspaces directory |
| `graph-pr` | homelab git | One environment per open subgraph PR, made by the `graph-pr` ApplicationSet from [pr-chart](../platform/federated-graph/pr-chart/). Deploys only to `graph-pr-*` |

### Join a cluster to fleet-hub

fleet-hub lists its clusters in [fleet-hub/open-cluster-management/clusters.yaml](../fleet-hub/open-cluster-management/clusters.yaml). Each cluster runs an agent that calls fleet-hub, from [cluster/argocd/open-cluster-management.yaml](../cluster/argocd/open-cluster-management.yaml).

The agent's first call needs a token from fleet-hub. The token lasts one hour. After joining, the agent uses its own certificate and renews it.

Run this once for each new cluster, with `kubectl` pointed at that cluster:

```bash
HUB="kubectl --context fleet-hub -n open-cluster-management"
kubectl create secret generic bootstrap-hub-kubeconfig -n open-cluster-management-agent --from-file=kubeconfig=<(cat <<EOF
apiVersion: v1
kind: Config
clusters: [{name: hub, cluster: {server: "https://192.168.10.130:6443", certificate-authority-data: $(eval $HUB get cm kube-root-ca.crt -o "'jsonpath={.data.ca\.crt}'" | base64 | tr -d '\n')}}]
users: [{name: agent, user: {token: $(eval $HUB create token agent-registration-bootstrap --duration=1h)}}]
contexts: [{name: hub, context: {cluster: hub, user: agent}}]
current-context: hub
EOF
)
```

The agent then asks fleet-hub for its certificate, and a person approves that first request. Check the name before approving:

```bash
kubectx fleet-hub
CLUSTER=workloads-prod-a
kubectl get csr -l open-cluster-management.io/cluster-name=$CLUSTER
kubectl certificate approve $(kubectl get csr -l open-cluster-management.io/cluster-name=$CLUSTER -o name)
```

`JOINED` and `AVAILABLE` then both read `True`:

```bash
kubectl get managedclusters
kubectx prod-a
```
