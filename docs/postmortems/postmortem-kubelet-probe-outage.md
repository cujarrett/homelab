# Postmortem: Kubelet Probe Outage

A k3s upgrade made every pod selected by a NetworkPolicy fail its kubelet probes. k3s's bundled kube-router policy controller was running next to Cilium, and the upgrade's restarts reordered their iptables chains.

## Impact

About 17 hours from first break to fix, 2026-08-06 to 2026-08-07.

- `mattjarrett.com` and `kentjarrett.com`: 503 across several windows, the longest about 40 minutes. Each runs one replica, so a pod failing readiness leaves the Service empty.
- All public sites: down twice, about 15 minutes in total.
- GitOps: stalled for hours. `argocd-repo-server` crash-looped, so no fix could sync.
- No data loss.

## Root cause

k3s enables kube-router as a NetworkPolicy enforcer by default. Cilium enforced policy too, which k3s's docs warn against.

- kube-router's `OUTPUT` chain sat ahead of Cilium's.
- kube-router gives each policy-selected pod a chain that accepts traffic from its own node. That is kubelet probe traffic.
- The `ACCEPT` ended the chain walk, so Cilium never marked the packet as from the host.
- Cilium then treated the probe as `world` traffic and dropped it.

The k3s restart on all four nodes put kube-router's jump at the top. Moving Cilium's rule back first restored probes at once.

## Why it took so long

- A real Cilium 1.20.0 bug landed the same night, so Cilium looked guilty.
- Cilium agents read config only at startup. Several experiments never reached a running agent.
- One probe passed just after a restart, then failed once policy settled. It was taken as a fix.

`cilium monitor` and iptables packet counters showed the cause.

A separate Traefik CRD failure cost the first hour. Its fix is in [Upgrading k3s → Known traps](https://github.com/cujarrett/homelab/blob/c616bda/docs/runbooks/k3s-upgrade.md#known-traps).

## Resolution

kube-router's policy controller was turned off and its stale rules deleted by hand. Readiness probes were restored.

Cilium was removed on 2026-09-06. kube-router now enforces NetworkPolicy alone, at k3s's defaults.
