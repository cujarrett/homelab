# Homelab

![homelab rack design](./docs/homelab-2/rack-front.png)

One Minisforum MS-A2 runs Proxmox. Talos VMs on it form the Kubernetes cluster `workloads-prod-a`. The homelab is built around platform engineering and GitOps. The goal is to use Kubernetes as a control plane for infrastructure, not only a place to run containers.

[How I built it (you can too)](https://mattjarrett.dev/homelab/) · [What runs on it](https://github.com/cujarrett/homelab-workspaces) · [Blog about it](https://mattjarrett.dev/blog) · [Nothing here is Novel](./docs/nothing-novel.md) · [Homelab 1.0, four Raspberry Pis on k3s](https://github.com/cujarrett/homelab/tree/9099327)

## Platform Stack

| Layer | Technology |
|---|---|
| **Hypervisor** | Proxmox VE on node 1 |
| **Cluster** | Talos Linux VMs: one control plane, three workers |
| **Storage** | Longhorn, distributed block storage on the workers' disks |
| **GitOps** | Argo CD, cluster state driven from this repo |
| **Observability** | Prometheus + Grafana + Alertmanager + Loki |
| **Ingress + TLS** | Traefik + cert-manager (local CA for `*.local.lab`, Let's Encrypt for public) |
| **DNS** | AdGuard Home at `192.168.10.53`, wildcard `*.local.lab → 192.168.10.210` |
| **CNI** | Cilium, for pod networking, Services and NetworkPolicy |
| **Service Mesh** | Istio, sidecar mesh for workload mTLS |
| **Tunnel** | Cloudflare Tunnel, zero-trust public ingress, no exposed firewall ports |
| **Remote Access** | Tailscale subnet router on node 1 |
| **Workload Identity** | SPIRE, SPIFFE identity per pod, published over OIDC so AWS and Entra trust it |
| **Platform API** | Crossplane, XRDs and Compositions expose self-service infrastructure APIs |
| **Supply Chain** | [SLSA Build Level 3](./platform/docs/image-provenance.md), every image built here has signed provenance, checked by Kyverno |

## Hardware

The full parts list and the plan for nodes 2 to 4 are in [#135](https://github.com/cujarrett/homelab/issues/135).

| Item | Qty |
|---|---|
| Minisforum MS-A2, Ryzen 9 9955HX | 1 |
| Crucial 96 GB DDR5-5600 (2 × 48 GB) | 1 |
| Samsung 9100 PRO 2 TB NVMe | 1 |
| Ubiquiti Flex 2.5G switch | 1 |
| 7.84" touch display, for the Grafana kiosk | 1 |
