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

The Tailscale access policy lives in the [Tailscale console](https://login.tailscale.com/admin/acls/file), outside git.

- **LAN route:** the Proxmox host carries tag `tag:homelab` and shares the LAN with the tailnet.
- **Ports:** tailnet devices reach the LAN only on admin ports. These are HTTPS, the Kubernetes and Talos APIs, the Proxmox UI, SSH and DNS.
- **Everything else:** blocked, so a lost phone or laptop can't reach every port on every node.

# Guardrails

Kyverno is a policy engine. It checks each object before the cluster accepts it and denies anything that breaks a rule. All rules are in [cluster/kyverno/](../cluster/kyverno/).

| Rule | Policy |
|---|---|
| Apps run only images this account built from main, with signed provenance (SLSA Build Level 3) | [image-provenance](../cluster/kyverno/image-provenance.yaml), [image-registry](../cluster/kyverno/image-registry.yaml) |
| Every pod in an app namespace comes from the platform, so it gets a mesh proxy | [workload-ownership](../cluster/kyverno/workload-ownership.yaml), [namespace-posture](../cluster/kyverno/namespace-posture.yaml) |
| App namespaces run only internal Services | [service-types](../cluster/kyverno/service-types.yaml) |
| A workspace owns only its own namespace | [workspace-rbac](../cluster/kyverno/workspace-rbac.yaml) |
| One namespace owns each hostname | [host-ownership](../cluster/kyverno/host-ownership.yaml) |
| Only approved apps may call the Kubernetes API | [cluster-api-access](../cluster/kyverno/cluster-api-access.yaml) |
| An app may name only real Apis and ConfigMaps in `consumes`, `apiProxies` and `configFrom` | [reference-integrity](../cluster/kyverno/reference-integrity.yaml) |
| One namespace owns each NATS stream | [stream-ownership](../cluster/kyverno/stream-ownership.yaml) |
| No app may declare a host on the egress denial list | [egress-denials](../cluster/kyverno/egress-denials.yaml) |

# Secrets, patching and alerts

| Area | How | More |
|---|---|---|
| Secrets | Cluster credentials come from AWS Parameter Store. None are committed | [External Secrets](./external-secrets.md) |
| Workload identity | Pods trade a SPIFFE ID for short-lived AWS and Entra credentials. No cloud keys are stored | [Platform Workload Identity](../platform/docs/workload-identity.md) |
| Encryption | Public TLS, the mesh and SSH use a post-quantum key exchange. Traefik and Garage certificates use P-384 keys. A dashboard lists the outside services still on a classical key exchange | [Post-Quantum](./post-quantum.md) |
| Dependencies | Renovate merges updates after a 7-day wait. An exploited or critical CVE on a public image can skip it. An alert fires when a repo stays on an old base image | [Dependency updates](#dependency-updates) |
| Nodes | unattended-upgrades installs Debian updates on node 1 daily. [proxmox-updates](../proxmox/proxmox-updates) installs Proxmox updates after 7 days, or the same day when a Proxmox security advisory names the fix. It restarts VMs or node 1 when an update needs it, in the [maintenance window](./cluster.md#maintenance-window). Discord hears when either job stops or a reboot is overdue. Talos and Kubernetes updates need a person to merge. Discord hears about a Talos or Kubernetes update when its 7-day wait ends and its PR opens. Talos VMs patch through [Talos upgrades](./runbooks/upgrades.md) | [node-updates-metrics](../proxmox/node-updates-metrics) |
| Scanning | Trivy scans every running image for CVEs | [Every cluster](../fleet-hub/trivy-operator-clusters.yaml), [fleet-hub](../fleet-hub/trivy-operator.yaml) |
| Alerts | Discord hears when a site answers a scanner probe, an exploited CVE runs, or an image goes unscanned | [Probe alerts](../cluster/monitoring/lokirule-security.yaml), [CVE alerts](../cluster/monitoring/prometheusrule-security.yaml) |

# Dependency updates

Renovate opens dependency updates for every repo. It waits 7 days after a release, then merges on its own. Hijacked or broken releases are usually pulled within that week, before they reach the cluster.

Every repo extends the [shared preset](../.github/renovate-shared.json) with one line. This repo adds cluster-only rules in [renovate.json](../.github/renovate.json). Each rule's `description` says why it waits less, or why a person merges it.

```json
{ "extends": ["github>cujarrett/homelab//.github/renovate-shared"] }
```

A pull request merges on its own when all of these hold:

- **Update type:** minor, patch, digest, pin or the daily lockfile refresh. A person merges every major version.
- **Checks:** every required status check passed. No repo requires a review, so the check is the gate.
- **Age:** the rule's `minimumReleaseAge` has passed.
- **Exclusions:** no rule sets `automerge: false` for the package.

Two alerts catch an update that never lands. `RenovateUpdateHeld` fires when an update sits on the Dependency Dashboard for 9 days. `BaseImageDrift` fires when a repo pins a `base-*` digest its tag no longer serves.

## Skipping the wait

Renovate's own CVE fixes for code packages wait 3 days. An image CVE fix can skip the 7-day wait only when all three hold:

- The CVE is exploited or scores 9+.
- The image is [public](./cluster.md#public). cloudflared and Traefik count.
- The running process loads the vulnerable code.

`ExploitedCVERunning` and `CriticalCVEPublic` flag candidates. Run `/cve-check <CVE>` to decide.

# Fixing a CVE

These sources show whether a fixed version exists.

| Source | Use it for |
|---|---|
| [OSV.dev](https://osv.dev) | First stop. It pulls in most of the others |
| [GitHub Advisories](https://github.com/advisories) | Go and npm libraries |
| [Debian](https://security-tracker.debian.org/tracker/), [Alpine](https://security.alpinelinux.org/) and [Ubuntu](https://ubuntu.com/security/cves) trackers | OS packages in an image |
| [CISA KEV](https://www.cisa.gov/known-exploited-vulnerabilities-catalog) | Whether someone is already exploiting it |
| Upstream release notes | Third-party images and charts pinned in this repo |

A major version still waits for a person, even when it carries a fix. A CVE in code that never runs goes on the ignore list in [trivy-operator-clusters.yaml](../fleet-hub/trivy-operator-clusters.yaml). Each entry says why the code never runs and sets a date for a fresh look.
