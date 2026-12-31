# Postmortem: Public Sites Down With work-1

On 2026-11-13 `work-1` stopped responding and every public site went down with it. Cloudflare was healthy. The tunnel sends all traffic to `work-1`'s own address, so one Pi took out every public hostname.

## Impact

- From 06:31 UTC: every hostname behind the Cloudflare tunnel failed. That includes Launchpad, `oidc.mattjarrett.dev`, `kentjarrett.com`, `mattjarrett.dev` stats and the ArgoCD webhook.
- AWS could not fetch the SPIRE OIDC documents, so new workload identity token exchanges failed.
- Internal `*.local.lab` sites stayed up.

## Causes

**work-1 lost power or hung below the kernel.** It stopped all at once at about 06:31:30 UTC.

- The last scrapes looked normal: 4 GB memory free, load 0.7, 38C.
- No attack. Traffic stayed under 1 request a second, and no node is reachable from the internet.
- The hardware watchdog was on, with a 1 minute timeout. A kernel hang would have rebooted the Pi on its own.
- It stayed dead until someone power-cycled it. So the board itself stopped: power from the PoE HAT, or a hardware fault.
- The nodes keep logs in memory only, so nothing from before the crash survived.

**The tunnel targets one node.** Every ingress rule points at `https://192.168.10.101:443`. Traefik runs on all four nodes, but the tunnel only ever reaches the copy on `work-1`.

## Detection

- The `aws-oidc` and `argocd-webhook` probes failed from 06:31 UTC. No alert read them.
- `KubeNodeNotReady` fired at 06:48 UTC, after its 15 minute wait, as a warning.
- It arrived with alerts from 15 other namespaces at once. Discord rate-limited the burst and Alertmanager dropped four groups without retrying.

## Recovery

`work-1` took 7m23s from power-on to Ready. `work-2` still held its address from the stopgap below, so `work-1`'s network stayed down until `work-2` dropped it. Log times before 12:30:40 UTC read about 2 minutes slow.

## Side effects

- **Stats page:** showed `work-2` at -604% CPU and reset the power outage count.
- **Memory:** pods moved off `work-1` filled `work-2` to 91% of its memory requests.

## Actions

- [x] `PublicSitesDown` (critical) fires after 3 minutes of every public probe failing while the internet is up. See [availability rules](../../cluster/monitoring/prometheusrule-availability.yaml).
- [x] `NodeDown` (critical) fires after 3 minutes of a node's exporter not answering.
- [x] `work-2` took `work-1`'s address with `ip addr add`, so the tunnel reached Traefik there. Public sites recovered.
- [x] 12:23 UTC: `work-1` power-cycled. 12:30: address removed from `work-2`, and `work-1` was Ready four seconds after.
- [x] The [journald DaemonSet](https://github.com/cujarrett/homelab/blob/9099327/cluster/node-sysctls/journald.yaml) keeps each node's journal on disk. Raspberry Pi OS keeps it in memory by default, so `work-1`'s log from before the crash was lost and the cause is unknown.
- [x] Every tunnel rule points at the in-cluster Traefik Service, so any healthy node serves public traffic. [The tunnel hostname skill](../../.claude/commands/add-cloudflare-tunnel-hostname.md) matches.
- [x] Each alert sends its own Discord message, so one alert clearing never re-sends the others. Set in [alertmanagerconfig-discord.yaml](../../cluster/monitoring/alertmanagerconfig-discord.yaml).
- [x] homelab-stats clamps node CPU to 0 to 100, and counts a power outage only after two samples in a row with under 3 nodes up.
- [x] Crossplane core and four AWS providers moved off `work-2`, taking its memory requests from 91% to 64%.
