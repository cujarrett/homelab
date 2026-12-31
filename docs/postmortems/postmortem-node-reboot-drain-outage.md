# Postmortem: Node Reboot Drain Outage

Draining `work-3` to take a new kernel took down mattjarrett.com's database. Its pod was evicted, and no other node had the memory to start it again.

## Impact

About nine minutes on 2026-12-03, around 03:43 to 03:52 UTC.

- `mattjarrett.com`: down. `mattjarrett-com-mariadb-0` sat `Pending` until `work-3` was uncordoned.
- `kentjarrett.com`: down for about a minute while its MariaDB moved to `work-2`.
- No data loss. Longhorn stayed healthy throughout.

The planned reboots that followed had shorter, expected gaps.

| Node | Gap |
|---|---|
| `work-1` | Both WordPress sites returned 503 for about 4 minutes |
| `ctrl-1` | The API was down for 2.5 minutes. The blog returned 503 for about 3 minutes |

## Root cause

A drain moves every pod to the other nodes. Those nodes need free memory for the pods to start.

- `work-1`: 98% of allocatable memory was already requested.
- `work-2`: 99% of allocatable memory was already requested.
- `ctrl-1`: did not match MariaDB's node affinity.

The scheduler reported `2 Insufficient memory`, and the evicted MariaDB pod stayed `Pending`. The drain then hung on Longhorn's `instance-manager` budget. That budget blocks eviction while the node holds a volume's last running replica, and the stopped MariaDB volume counted.

Two settings made a plain reboot the less graceful choice, so a drain looked necessary.

- `shutdownGracePeriod: 0s`: the k3s default. A reboot killed pods mid-write.
- unattended-upgrades: installs kernels and never reboots, so reboots pile up for a person to do.

## Resolution

Uncordoning `work-3` let MariaDB start there again. All four nodes were then rebooted one at a time with no drain, using graceful shutdown.

## Actions

- [x] The kubelet stops pods cleanly on reboot, with 90 seconds of grace. Set by [kubelet-shutdown](https://github.com/cujarrett/homelab/blob/9099327/cluster/node-sysctls/kubelet-shutdown.yaml).
- [x] [Rebooting a Node](https://github.com/cujarrett/homelab/blob/c616bda/docs/runbooks/node-reboot.md) reboots without a drain.
- [x] The two `cloudflared` replicas run on different nodes, with a budget that lets a drain evict one at a time. Set in [cloudflared.yaml](../../cluster/cloudflare/cloudflared.yaml).
- [x] [Homelab 2.0 (#135)](https://github.com/cujarrett/homelab/issues/135) covers what the Pis can't fix.
  - Memory: two nodes hold the whole load, so a drain always has room.
  - Upgrades: drain-based upgrades work again once there's headroom.
  - Control plane: three nodes, so the API and CoreDNS survive any one reboot.

Until then, [Upgrading k3s](https://github.com/cujarrett/homelab/blob/c616bda/docs/runbooks/k3s-upgrade.md) restarts k3s without a drain. Cluster DNS stops while `ctrl-1` reboots.
