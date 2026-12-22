# Rebooting a Node

Reboot one Talos VM at a time, with no drain.

- **No drain:** Longhorn keeps 1 copy of each volume. Its `block-if-contains-last-replica` policy stops a drain on any node that holds a volume.
- **Graceful stop:** the kubelet gives pods 30 seconds to stop, then 10 for critical pods. They start again on the same node.

Talos upgrades reboot each node as well. See [Upgrades](./upgrades.md).

## Pre-flight

`TALOSCONFIG` points at `~/.talos/workloads-prod-a/talosconfig`, set in the dotfiles. Parameter Store keeps a copy under `/talos/workloads-prod-a/`.

Every Longhorn volume must read `healthy`.

```bash
kubectl get volumes.longhorn.io -n longhorn-system --no-headers -o custom-columns=R:.status.robustness | sort | uniq -c
```

## Rebooting

```bash
talosctl -n 192.168.10.142 reboot
```

`talosctl` waits until the node is back. Run the workers first and the control plane last. After each one, run the checks in [Upgrades → Verification](./upgrades.md#verification).

| Node | Address |
|---|---|
| `workloads-prod-a-worker-1` to `-3` | `192.168.10.142` to `.144` |
| `workloads-prod-a-control-plane-1` | `192.168.10.141` |

What to expect:

| You see | What it means |
|---|---|
| A site that runs one pod returns 503 | Its pod is down for a minute or two while the node reboots |
| `kubectl` fails during the control plane reboot | The API is down for about 2 minutes. Pods and public sites stay up |
| Pods `Unknown` on the rebooted node | Delete them. Their controller makes a fresh one |

## Proxmox host

Rebooting node 1 itself stops all four VMs. Each VM has start-at-boot set, so they come back on their own. Expect every site to be down for a few minutes.

## Related Docs

- [Postmortem: Node Reboot Drain Outage](../postmortems/postmortem-node-reboot-drain-outage.md): what a drain did to the Pis
