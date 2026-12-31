# Upgrades

Renovate opens a PR when Talos or Kubernetes has a new release. It bumps the version in [common.yaml](../../talos/workloads-prod-a/common.yaml). Run the pre-flight before merging, then follow the matching section below.

- **Talos:** the installer image tag, and the version in [talos-upgrade.yaml](../../cluster/tuppr/talos-upgrade.yaml). After the merge, every node reboots, one at a time, in the [maintenance window](../cluster.md#maintenance-window).
- **Kubernetes:** the `--kubernetes-version` in the `gen config` comment. No node reboots.

## Pre-flight

`TALOSCONFIG` points at `~/.talos/workloads-prod-a/talosconfig`, set in the dotfiles. Parameter Store keeps a copy under `/talos/workloads-prod-a/`.

Read the release notes for breaking changes. Then check that every Longhorn volume reads `healthy` and every Argo CD app is synced.

```bash
kubectl get nodes -o wide
kubectl get volumes.longhorn.io -n longhorn-system --no-headers -o custom-columns=R:.status.robustness | sort | uniq -c
kubectl get applications.argoproj.io -A
```

## Talos

After the merge, tuppr upgrades every node, one at a time, from 4am to 6am Central. Nodes left at 6am wait for the next night. Before each one, it waits until the nodes, etcd and every Longhorn volume are healthy. Follow it, then run [Verification](#verification):

```bash
kubectl get talosupgrade -w
```

To stop before the next node:

```bash
kubectl annotate talosupgrade workloads-prod-a tuppr.home-operations.com/suspend=true
```

### By hand

For when tuppr is down. Use the image line from [common.yaml](../../talos/workloads-prod-a/common.yaml). It keeps the Image Factory extensions: gVisor, qemu-guest-agent and Longhorn's tools.

```bash
export IMAGE=$(grep -o 'factory.talos.dev/metal-installer/[^ ]*' talos/workloads-prod-a/common.yaml)
```

Upgrade one node at a time. Start with the control plane, then the workers. Run [Verification](#verification) after each one.

```bash
talosctl -n 192.168.10.141 upgrade --image $IMAGE --drain=false
```

```bash
talosctl -n 192.168.10.142 upgrade --image $IMAGE --drain=false
```

```bash
talosctl -n 192.168.10.143 upgrade --image $IMAGE --drain=false
```

```bash
talosctl -n 192.168.10.144 upgrade --image $IMAGE --drain=false
```

- `--drain=false`: pods wait out the reboot and start again on the same worker. A drain gets stuck when the other two workers lack room for them. See [Postmortem: Node Reboot Drain Outage](../postmortems/postmortem-node-reboot-drain-outage.md).
- `talosctl` waits until the node is back on the new version.
- Volumes: wait until every one is `healthy` before the next node. A volume missing a copy goes down if the other copy's node reboots.

To undo one node, boot its previous Talos install:

```bash
talosctl -n 192.168.10.142 rollback
```

### CoreDNS

Each Talos release picks a CoreDNS version, and only `upgrade-k8s` installs it. Once every node is on the new Talos, update `talosctl`. Then run the [Kubernetes](#kubernetes) commands, even when the Kubernetes version stays the same.

## Kubernetes

The control plane updates first, then each kubelet. Pods keep running.

```bash
export K8S_VERSION=$(grep -o -- '--kubernetes-version [0-9.]*' talos/workloads-prod-a/common.yaml | cut -d' ' -f2)
talosctl -n 192.168.10.141 upgrade-k8s --to $K8S_VERSION --dry-run
talosctl -n 192.168.10.141 upgrade-k8s --to $K8S_VERSION
```

`--dry-run` lists every change, including removed APIs that a manifest still uses. Fix those first.

## Reboots

To reboot one VM outside an upgrade, use the same no-drain path. `talosctl` waits until the node is back.

```bash
talosctl -n 192.168.10.142 reboot
```

Rebooting node 1, the Proxmox host, stops all four VMs. Each one has start-at-boot set, so they come back on their own. Every site is down for a few minutes.

## Power off node 1

[shutdown-node](../../proxmox/shutdown-node) stops the workers, then the control planes, then node 1.

```bash
ssh root@node-1 shutdown-node
```

- Low UPS battery: NUT runs the same script at 15 minutes or 30% left. [ups-setup.sh](../../proxmox/ups-setup.sh) sets that up.
- Starting again: node 1 and its VMs start on their own when power returns to the outlet.

## Verification

Run these after each node.

```bash
kubectl get nodes -o wide

# Running but not ready. A 0/1 Running pod passes a plain "grep -v Running".
kubectl get pods -A --no-headers | awk '{split($3,a,"/"); if ($4=="Running" && a[1]!=a[2]) print}'

kubectl get pods -A --no-headers | grep -vE "Running|Completed"
kubectl get applications.argoproj.io -A
kubectl get volumes.longhorn.io -n longhorn-system --no-headers -o custom-columns=R:.status.robustness | sort | uniq -c

for u in \
  https://mattjarrett.com \
  https://kentjarrett.com \
  https://mattjarrett.dev \
  https://jerks.mattjarrett.dev \
  https://roundtrip.mattjarrett.dev \
  https://myvinyl.mattjarrett.dev \
  https://jspollock.mattjarrett.dev \
  https://launchpad.mattjarrett.dev \
  https://connections.mattjarrett.dev \
  https://graph.mattjarrett.dev \
  https://argocd.local.lab \
  https://grafana.local.lab \
  https://prometheus.local.lab \
  https://longhorn.local.lab \
  https://adguard.local.lab
do echo "$u $(curl -s --netrc-optional -o /dev/null -w '%{http_code}' $u --max-time 10 -A 'Mozilla/5.0')"
done
# Proxmox signs its own certificate, so -k skips the check. No password is sent.
echo "node-1 $(curl -sk -o /dev/null -w '%{http_code}' https://node-1.local.lab:8006 --max-time 10)"
```

Reading the URL check:

| Result | What it means |
|---|---|
| 200 or 302 | Up. Prometheus and AdGuard redirect their own root |
| 401 on prometheus or longhorn | Your `~/.netrc` entry is missing. They sit behind basicAuth |
| 000 on node-1 | Tailscale is off. Node 1's firewall allows its web UI only over Tailscale |
| 503 on a Spa | A mesh pod can sit in ReplicaSet backoff for up to five minutes after its node returns. See [Postmortem: istiod Drain Outage](../postmortems/postmortem-istiod-drain-outage.md) |

Then confirm `longhorn-manager` and both WordPress deployments are Ready. They sit behind NetworkPolicies, so they catch dropped kubelet probes. See [Postmortem: Kubelet Probe Outage](../postmortems/postmortem-kubelet-probe-outage.md).
