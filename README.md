# Homelab

![Homelab 2.0 rack, front](./docs/homelab-2/rack-front.png)

<sub>[Side](./docs/homelab-2/rack-side.png) · [Back](./docs/homelab-2/rack-back.png) · [3D](https://claude.ai/artifact/Wx5mfRXJwyE7CzTCT55yYQ) · [Homelab 1.0](./docs/homelab.jpg)</sub>

Homelab 2.0 is four Minisforum MS-A2 nodes in a 6U maple rack, running Proxmox VE with Talos Linux VMs. It is built around platform engineering and GitOps. The goal is to use Kubernetes as a control plane for infrastructure, not only a place to run containers.

Node 1 runs now, and one more node arrives about every two weeks. The Raspberry Pi cluster from Homelab 1.0 runs the apps until node 1 takes over. [The plan](https://github.com/cujarrett/homelab/issues/135) has the design, and [the setup checklist](https://github.com/cujarrett/homelab/issues/148) has the progress.

[How I built it (you can too)](https://blog.mattjarrett.dev/homelab/) · [What runs on it](https://github.com/cujarrett/homelab-workspaces) · [Blog about it](https://blog.mattjarrett.dev) · [Nothing here is Novel](./docs/nothing-novel.md)

## Platform Stack

| Layer | Technology |
|---|---|
| **Nodes** | Proxmox VE on 4× MS-A2. Every cluster runs on Talos Linux VMs |
| **Clusters** | One per job: cluster-builder, fleet-hub, platform-services, two prod app clusters, test, and a GPU cluster |
| **Storage** | Longhorn on each worker's own disk, 3 copies of data that is kept |
| **GitOps** | Argo CD, cluster state driven from this repo |
| **Observability** | Prometheus + Grafana + Alertmanager + Loki, plus temperature and power per node |
| **Ingress + TLS** | Traefik + cert-manager (local CA for `*.local.lab`, Let's Encrypt for public) |
| **DNS** | AdGuard Home, wildcard `*.local.lab` for devices on Tailscale |
| **CNI** | Cilium, in place of kube-proxy, enforcing NetworkPolicy |
| **Service Mesh** | Istio, sidecar mesh for workload mTLS |
| **Tunnel** | Cloudflare Tunnel, zero-trust public ingress, no exposed firewall ports |
| **Remote Access** | Tailscale on each Proxmox node, and a subnet router in the prod cluster |
| **Workload Identity** | SPIRE, SPIFFE identity per pod, published over OIDC so AWS and Entra trust it |
| **Platform API** | Crossplane, XRDs and Compositions expose self-service infrastructure APIs |
| **Supply Chain** | [SLSA Build Level 3](./platform/docs/image-provenance.md), every image built here has signed provenance, checked by Kyverno |

## Hardware

| Item | Qty |
|---|---|
| Minisforum MS-A2, Ryzen 9 9955HX | 4 |
| Crucial 96 GB DDR5-5600 kit | 4 |
| Samsung 9100 PRO 2 TB | 4 |
| NVIDIA RTX 2000E Ada 16 GB, in node 4 | 1 |
| Ubiquiti Flex 2.5G switch | 1 |
| 6U maple rack, 13 in deep | 1 |
| 7.84 in touch display (1280×400) | 1 |
| CyberPower CP1500PFCLCD UPS | 1 |

The [full parts list](https://github.com/cujarrett/homelab/issues/135#parts) has prices and the smaller parts.
