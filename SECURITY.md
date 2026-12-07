# Security

Every change reaches the cluster through git. ArgoCD applies this repo and reverts hand edits. Apps live in [homelab-workspaces](https://github.com/cujarrett/homelab-workspaces), and ArgoCD lets them create only platform types and a few plain objects.

Report a vulnerability privately through [GitHub security advisories](https://github.com/cujarrett/homelab/security/advisories/new). Please don't open a public issue.

# Layers

A request from the internet meets six layers on its way to a container. [jerks.mattjarrett.dev](https://jerks.mattjarrett.dev) shows how many attacks stop at each one.

| Layer | Tool | What it does |
|---|---|---|
| WAF | Cloudflare Bot Fight Mode and WAF rules | Blocks bots and known attacks at the edge |
| Firewall | Router and ISP NAT | Opens no ports. Public traffic arrives only through Cloudflare Tunnel |
| Gateway | Traefik | Ends TLS and rate limits each client IP |
| Web server | nginx | Denies by default. Dotfiles and unknown files get a 404 |
| Service mesh | Istio | Encrypts traffic between pods, and each side proves who it is (mTLS). A call passes only when both apps declare it |
| Container | Kubernetes | Runs as non-root on a read-only filesystem with no Linux capabilities |

Admin tools such as ArgoCD and Grafana have no public hostname. They answer on `*.local.lab` over Tailscale.

# Guardrails

Kyverno is a policy engine. It checks each object before the cluster accepts it and denies anything that breaks a rule. All rules are in [cluster/kyverno/](./cluster/kyverno/).

| Rule | Policy |
|---|---|
| Apps run only images this account built from main, with signed provenance (SLSA Build Level 3) | [image-provenance](./cluster/kyverno/image-provenance.yaml), [image-registry](./cluster/kyverno/image-registry.yaml) |
| Every pod in an app namespace comes from the platform, so it gets a mesh proxy | [workload-ownership](./cluster/kyverno/workload-ownership.yaml), [namespace-posture](./cluster/kyverno/namespace-posture.yaml) |
| App namespaces run only internal Services | [service-types](./cluster/kyverno/service-types.yaml) |
| A workspace owns only its own namespace | [workspace-rbac](./cluster/kyverno/workspace-rbac.yaml) |
| One namespace owns each hostname | [host-ownership](./cluster/kyverno/host-ownership.yaml) |
| Only approved apps may call the Kubernetes API | [cluster-api-access](./cluster/kyverno/cluster-api-access.yaml) |
| An app may name only real Apis and ConfigMaps in `consumes`, `apiProxies` and `configFrom` | [reference-integrity](./cluster/kyverno/reference-integrity.yaml) |
| One namespace owns each NATS stream | [stream-ownership](./cluster/kyverno/stream-ownership.yaml) |
| No app may declare a host on the egress denial list | [egress-denials](./cluster/kyverno/egress-denials.yaml) |

# Secrets, patching and alerts

| Area | How | More |
|---|---|---|
| Secrets | Cluster credentials come from AWS Parameter Store. None are committed | [External Secrets](./docs/external-secrets.md) |
| Workload identity | Pods trade a SPIFFE ID for short-lived AWS and Entra credentials. No cloud keys are stored | [Platform Workload Identity](./platform/docs/workload-identity.md) |
| Encryption | Public TLS, the mesh and SSH use a post-quantum key exchange | [Post-Quantum](./docs/post-quantum.md) |
| Dependencies | Renovate merges updates after a 7-day wait. An exploited or critical CVE on a public image can skip it. An alert fires when a repo stays on an old base image | [Dependency Updates](./docs/dependency-updates.md) |
| Nodes | unattended-upgrades patches each node. A DaemonSet flags a node that stops | [node-updates](./cluster/node-updates/daemonset.yaml) |
| Scanning | Trivy scans every running image for CVEs | [trivy-operator](./cluster/argocd/trivy-operator.yaml) |
| Alerts | Discord hears when a site answers a scanner probe, an exploited CVE runs, or an image goes unscanned | [Probe alerts](./cluster/monitoring/lokirule-security.yaml), [CVE alerts](./cluster/monitoring/prometheusrule-security.yaml) |
