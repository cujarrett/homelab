# Rebooting a Node

Reboot one node at a time, with no drain. The workers sit near their memory limit, so a drained node's pods have nowhere to go. A reboot lets the kubelet stop pods cleanly, and they start again on the same node.

`node_reboot_required` on the Security dashboard says when a node needs this. unattended-upgrades installs kernels but never reboots.

## Pre-flight

Every Longhorn volume must read `healthy`. A degraded volume has no spare replica.

```bash
kubectl get volumes.longhorn.io -n longhorn-system --no-headers -o custom-columns=R:.status.robustness | sort | uniq -c
```

Confirm the node has graceful shutdown. Expect `1m30s`. [kubelet-shutdown](../../cluster/node-sysctls/kubelet-shutdown.yaml) sets it, and it takes effect at the next k3s start.

```bash
kubectl get --raw /api/v1/nodes/work-1/proxy/configz | jq -r .kubeletconfig.shutdownGracePeriod
```

## Rebooting

Paste this function once into your shell. It works in zsh and bash.

```bash
reboot_node() {
  local node=$1 ip=$2
  local boot=$(kubectl get node "$node" -o jsonpath='{.status.nodeInfo.bootID}')

  ssh -o ServerAliveInterval=10 -o ServerAliveCountMax=3 "pi@$ip" \
    'sudo apt-get update -qq && sudo DEBIAN_FRONTEND=noninteractive apt-get -y -qq upgrade' || return 1

  kubectl cordon "$node"
  ssh "pi@$ip" 'sudo systemctl reboot'

  until [ "$(kubectl get node "$node" -o jsonpath='{.status.nodeInfo.bootID}' 2>/dev/null)" != "$boot" ]; do sleep 10; done
  kubectl wait --for=condition=Ready "node/$node" --timeout=600s
  kubectl uncordon "$node"
}
```

- `ServerAliveInterval`: a Tailscale upgrade restarts tailscaled and silently cuts the session. Without it, `ssh` waits forever.
- `bootID`: changes only after the reboot. The node still reads Ready for about 40 seconds after it goes down.
- `cordon`: pods stopped by the shutdown wait for the node, instead of landing on full neighbours.

Run the workers first and `ctrl-1` last. After each one, run the checks in [Upgrading k3s → Verification](./k3s-upgrade.md#verification). Wait until the Longhorn line reads only `healthy` before the next node.

```bash
reboot_node work-1 192.168.10.101
```

```bash
reboot_node work-2 192.168.10.102
```

```bash
reboot_node work-3 192.168.10.103
```

```bash
reboot_node ctrl-1 192.168.10.100
```

What to expect:

| You see | What it means |
|---|---|
| Single-replica sites return 503 | Their pod is down for 2 to 4 minutes while the node reboots |
| API outage on ctrl-1 | `kubectl` fails for about 2.5 minutes. The wait loop rides it out |
| Pods `Unknown` on the rebooted node | Delete them. Their controller makes a fresh one |
| ctrl-1 load above 20 | Every pod on it starts at once. It settles in about 4 minutes |

## Setting up a new node

Purge the camera packages from a freshly flashed node before it joins. The headless nodes never use them. Unattended-upgrades never installs new packages, so a camera release holds back every OS update.

```bash
ssh pi@<node-ip> 'sudo apt-get purge -y rpicam-apps-core rpicam-apps-lite librpicam-app1 libcamera-ipa "libcamera0.*"'
ssh pi@<node-ip> 'apt list --upgradable'
```

The second command should list nothing held back.

## Related Docs

- [Postmortem: Node Reboot Drain Outage](../postmortems/postmortem-node-reboot-drain-outage.md): why this runbook skips the drain
