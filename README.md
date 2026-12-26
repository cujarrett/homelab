# Homelab

![Homelab 2.0 rack, front](./docs/homelab-2/rack-front.png)

<sub>[Side](./docs/homelab-2/rack-side.png) · [Back](./docs/homelab-2/rack-back.png) · [3D](https://claude.ai/artifact/Wx5mfRXJwyE7CzTCT55yYQ) · [Homelab 1.0](https://github.com/cujarrett/homelab/tree/c616bda)</sub>

Homelab 2.0 is four Minisforum MS-A2 nodes in a 6U maple rack, running Proxmox VE with Talos Linux VMs. It is built around platform engineering and GitOps. The goal is to use Kubernetes as a control plane for infrastructure, not only a place to run containers.

Node 1 runs every app now, and one more node arrives about every two weeks. [The plan](https://github.com/cujarrett/homelab/issues/135) has the design, and [the setup checklist](https://github.com/cujarrett/homelab/issues/148) has the progress.

[How I built it (you can too)](https://mattjarrett.dev/homelab/) · [What runs on it](https://github.com/cujarrett/homelab-workspaces) · [Blog about it](https://mattjarrett.dev/blog) · [Security](./docs/SECURITY.md) · [Nothing here is Novel](./docs/nothing-novel.md)

## Platform Stack

| Layer | Technology |
|---|---|
| **Nodes** | [Proxmox VE](https://www.proxmox.com/en/products/proxmox-virtual-environment/overview) on 4× MS-A2. Every cluster runs on [Talos Linux](https://www.talos.dev/) VMs |
| **Clusters** | One per job: fleet-hub, platform-services, two prod app clusters, test, and an AI cluster with GPU |
| **Fleet** | On fleet-hub, [Cluster API](https://cluster-api.sigs.k8s.io/) builds clusters from git. [Open Cluster Management](https://open-cluster-management.io/) picks which clusters run each app |
| **Storage** | [Longhorn](https://longhorn.io/) on each worker's own disk, 3 copies of data that is kept |
| **GitOps** | [Argo CD](https://argoproj.github.io/cd/), cluster state driven from this repo |
| **Promotion** | [Kargo](https://kargo.io/), moves a release from test to prod after its checks pass |
| **Observability** | [Prometheus](https://prometheus.io/) + [Grafana](https://grafana.com/oss/grafana/) + [Alertmanager](https://prometheus.io/docs/alerting/latest/alertmanager/) + [Loki](https://grafana.com/oss/loki/), plus temperature and power per node |
| **Ingress + TLS** | [Traefik](https://traefik.io/traefik) + [cert-manager](https://cert-manager.io/) (local CA for `*.local.lab`, Let's Encrypt for public) |
| **DNS** | [AdGuard Home](https://adguard.com/en/adguard-home/overview.html), wildcard `*.local.lab` for devices on [Tailscale](https://tailscale.com/) |
| **CNI** | [Cilium](https://cilium.io/), in place of kube-proxy, enforcing NetworkPolicy |
| **Service Mesh** | [Istio](https://istio.io/), sidecar mesh for workload mTLS |
| **Tunnel** | [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/), zero-trust public ingress, no exposed firewall ports |
| **Remote Access** | Tailscale on each Proxmox node, and a subnet router in the prod cluster |
| **Workload Identity** | [SPIRE](https://spiffe.io/), SPIFFE identity per pod, published over OIDC so AWS and Entra trust it |
| **Platform API** | [Crossplane](https://www.crossplane.io/), XRDs and Compositions expose self-service infrastructure APIs |
| **Platform Services** | [CloudNativePG](https://cloudnative-pg.io/) for Postgres, [NATS JetStream](https://docs.nats.io/nats-concepts/jetstream) for messaging, [Temporal](https://temporal.io/) for workflows |
| **Secrets** | [External Secrets](https://external-secrets.io/), read from AWS Parameter Store |
| **Supply Chain** | [SLSA Build Level 3](./platform/docs/image-provenance.md), every image built here has signed provenance, checked by [Kyverno](https://kyverno.io/) |

## Hardware

| Item | Qty |
|---|---|
| Minisforum MS-A2, Ryzen 9 9955HX | 4 |
| 96 GB DDR5-5600 memory kit (2 × 48 GB) | 4 |
| 2 TB PCIe 4.0 NVMe drive | 4 |
| NVIDIA RTX 2000E Ada 16 GB, in node 4 | 1 |
| Ubiquiti Flex 2.5G switch | 1 |
| 6U maple rack, 13 in deep | 1 |
| 7.84 in touch display (1280×400) | 1 |
| CyberPower CP1500PFCLCD UPS | 1 |

The [full parts list](https://github.com/cujarrett/homelab/issues/135#parts) has prices and the smaller parts.
