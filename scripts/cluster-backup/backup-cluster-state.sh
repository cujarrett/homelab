#!/usr/bin/env bash
# Usage: ./scripts/cluster-backup/backup-cluster-state.sh
#
# Saves every cluster secret, app data, node config and the k3s datastore to
# ~/Desktop/cluster-backup/. About 7GB and a few minutes. Run it monthly and before
# anything risky. The closing output says how to encrypt and decrypt it.
#
# The datastore step stops k3s on ctrl-1 for about a minute.
# A backup without the control plane means rebuilding k3s by hand.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$HOME/Desktop/cluster-backup"
CTRL1="pi@192.168.10.100"
WORK1="pi@192.168.10.101"
WORK2="pi@192.168.10.102"
WORK3="pi@192.168.10.103"

# Old files would mix with new ones.
if [[ -e "$OUT" ]]; then
  echo "Remove $OUT first: rm -rf $OUT"
  exit 1
fi

FAILED=()

ok()   { echo "  [ok] $1"; }
fail() { echo "  [FAIL] $1"; FAILED+=("$1"); }

mkdir -p "$OUT/nodes/ctrl-1" "$OUT/nodes/work-1" "$OUT/nodes/work-2" "$OUT/nodes/work-3"

# ── Secrets and platform config ───────────────────────────────────────────────
# One dump of every namespace, so a secret in a new namespace is never missed.
echo "==> Every secret in the cluster"
kubectl get secrets -A -o yaml > "$OUT/all-secrets.yaml" \
  && ok "all-secrets.yaml" || fail "all-secrets.yaml"

kubectl get environmentconfig aws-platform-config -o yaml > "$OUT/aws-platform-config.yaml" \
  && ok "aws-platform-config.yaml" || fail "aws-platform-config.yaml"

# ── SPIRE identity ────────────────────────────────────────────────────────────
# The spire-server container is distroless, so its datastore cannot be tarred out
# through kubectl exec. Capture the trust bundle and the registration entries
# instead: enough to tell whether the CA survived, and to rebuild the entries if
# it did not. A new CA means the AWS IAM Roles Anywhere trust anchor and anything
# pinning oidc.mattjarrett.dev must be updated by hand.
echo "==> SPIRE identity"
kubectl get configmap spire-bundle -n spire-server -o yaml > "$OUT/spire-bundle.yaml" \
  && ok "spire-bundle.yaml" || fail "spire-bundle.yaml"
kubectl get clusterspiffeids.spire.spiffe.io -o yaml > "$OUT/spire-clusterspiffeids.yaml" \
  && ok "spire-clusterspiffeids.yaml" || fail "spire-clusterspiffeids.yaml"
curl -s --max-time 15 https://oidc.mattjarrett.dev/.well-known/keys > "$OUT/spire-oidc-jwks.json" \
  && [[ -s "$OUT/spire-oidc-jwks.json" ]] \
  && ok "spire-oidc-jwks.json" || fail "spire-oidc-jwks.json"

# ── AdGuard config ────────────────────────────────────────────────────────────
echo "==> AdGuard config"
ADGUARD_POD=$(kubectl get pod -n adguard -l app=adguard-home -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n adguard "$ADGUARD_POD" -- cat /opt/adguardhome/conf/AdGuardHome.yaml > "$OUT/adguard-config.yaml" \
  && ok "adguard-config.yaml" || fail "adguard-config.yaml"

# ── Ghost ─────────────────────────────────────────────────────────────────────
# Use kubectl cp for the SQLite DB (single file, reliable over slow links).
# Tar images/files/settings separately, skipping logs (large, not needed for restore).
echo "==> Ghost content"
GHOST_POD=$(kubectl get pod -n blog -l app=ghost -o jsonpath='{.items[0].metadata.name}')

kubectl cp "blog/${GHOST_POD}:/var/lib/ghost/content/data/ghost.db" "$OUT/ghost.db" \
  && ok "ghost.db" || fail "ghost.db"

# Run kubectl FROM ctrl-1 (LAN connection, no Tailscale timeout).
# Stream tar to ctrl-1's /tmp, then scp to Mac.
ssh "$CTRL1" "sudo kubectl exec -n blog deploy/ghost -- sh -c 'cd /var/lib/ghost/content && tar czf - --exclude=logs --exclude=lost+found --exclude=public images files settings themes' > /tmp/ghost-media.tar.gz" \
  && scp -q "$CTRL1:/tmp/ghost-media.tar.gz" "$OUT/ghost-media.tar.gz" \
  && ssh "$CTRL1" "rm -f /tmp/ghost-media.tar.gz" \
  && ok "ghost-media.tar.gz" || fail "ghost-media.tar.gz"

# ── WordPress ─────────────────────────────────────────────────────────────────
# Every Wordpress XR, in the layout restore-wordpress.sh reads.
while read -r ns name; do
  echo "==> WordPress ($name)"
  "$SCRIPT_DIR/../wordpress/backup-wordpress.sh" \
    --namespace "$ns" --instance "$name" --backup-dir "$OUT/wordpress/$name" \
    && ok "wordpress/$name" || fail "wordpress/$name"
done < <(kubectl get wordpress -A -o jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}')

# ── Node files ────────────────────────────────────────────────────────────────
echo "==> Node files (ctrl-1)"
ssh "$CTRL1" 'sudo cat /var/lib/rancher/k3s/server/node-token' > "$OUT/nodes/ctrl-1/node-token" \
  && ok "ctrl-1/node-token" || fail "ctrl-1/node-token"
# k3s runs with no config file today.
# Flags in one would be stored nowhere else.
ssh "$CTRL1" 'sudo cat /etc/rancher/k3s/config.yaml' > "$OUT/nodes/ctrl-1/k3s-config.yaml" \
  && ok "ctrl-1/k3s-config.yaml" || fail "ctrl-1/k3s-config.yaml"
scp -q "$CTRL1:~/kiosk.sh" "$OUT/nodes/ctrl-1/kiosk.sh" \
  && ok "ctrl-1/kiosk.sh" || fail "ctrl-1/kiosk.sh"
ssh "$CTRL1" 'sudo cat /etc/X11/xorg.conf.d/99-pi5.conf' > "$OUT/nodes/ctrl-1/99-pi5.conf" \
  && ok "ctrl-1/99-pi5.conf" || fail "ctrl-1/99-pi5.conf"
scp -q "$CTRL1:~/.bash_profile" "$OUT/nodes/ctrl-1/bash_profile" \
  && ok "ctrl-1/bash_profile" || fail "ctrl-1/bash_profile"

# Workers join with the server node-token above. They keep no token file.

# ── Long-retention Prometheus ─────────────────────────────────────────────────
# sump-pump and cluster-availability: about 200MB each, and nothing can regenerate them.
# Main Prometheus: 30 days of metrics that refill, so it is not copied.
# Each PVC mounts at prometheus-db/, which is /prometheus in the pod.
echo "==> Long-retention Prometheus"
for p in sump-pump cluster-availability; do
  ssh "$CTRL1" "sudo kubectl exec -n monitoring prometheus-${p}-0 -c prometheus -- tar czf - -C /prometheus . > /tmp/${p}-tsdb.tar.gz" \
    && scp -q "$CTRL1:/tmp/${p}-tsdb.tar.gz" "$OUT/${p}-tsdb.tar.gz" \
    && ssh "$CTRL1" "rm -f /tmp/${p}-tsdb.tar.gz" \
    && ok "${p}-tsdb.tar.gz" || fail "${p}-tsdb.tar.gz"
done

# ── Grafana database ──────────────────────────────────────────────────────────
# Dashboards come from ConfigMaps in git, but the kiosk playlist is UI-managed
# and lives only here.
echo "==> Grafana database"
ssh "$CTRL1" "sudo kubectl exec -n monitoring deploy/monitoring-grafana -c grafana -- tar czf - -C /var/lib/grafana grafana.db > /tmp/grafana-db.tar.gz" \
  && scp -q "$CTRL1:/tmp/grafana-db.tar.gz" "$OUT/grafana-db.tar.gz" \
  && ssh "$CTRL1" "rm -f /tmp/grafana-db.tar.gz" \
  && ok "grafana-db.tar.gz" || fail "grafana-db.tar.gz"

# ── k3s install flags ─────────────────────────────────────────────────────────
# The flags are stored nowhere but the unit file, and a plain reinstall silently
# drops any it is not given again. Capture them from every node, not from a doc.
echo "==> k3s install flags"
ssh "$CTRL1" 'sudo cat /etc/systemd/system/k3s.service' > "$OUT/nodes/ctrl-1/k3s.service" \
  && ok "ctrl-1/k3s.service" || fail "ctrl-1/k3s.service"
for n in work-1:$WORK1 work-2:$WORK2 work-3:$WORK3; do
  name="${n%%:*}"; host="${n#*:}"
  ssh "$host" 'sudo cat /etc/systemd/system/k3s-agent.service' > "$OUT/nodes/$name/k3s-agent.service" \
    && ok "$name/k3s-agent.service" || fail "$name/k3s-agent.service"
done

# ── k3s datastore ─────────────────────────────────────────────────────────────
# k3s here is single-server on SQLite, not etcd, so there is no etcd-snapshot
# command. A live copy of a WAL-mode database can be torn, so stop k3s first.
# This is the last step because it takes the API server away.
echo "==> k3s datastore (stopping k3s on ctrl-1)"
ssh "$CTRL1" "sudo systemctl stop k3s \
  && sudo tar czf /tmp/k3s-server.tar.gz -C /var/lib/rancher/k3s server \
  && sudo systemctl start k3s" \
  && scp -q "$CTRL1:/tmp/k3s-server.tar.gz" "$OUT/nodes/ctrl-1/k3s-server.tar.gz" \
  && ssh "$CTRL1" "sudo rm -f /tmp/k3s-server.tar.gz" \
  && ok "ctrl-1/k3s-server.tar.gz" || fail "ctrl-1/k3s-server.tar.gz"

echo "  waiting for the API server to come back"
for _ in $(seq 1 30); do
  kubectl get --raw /readyz >/dev/null 2>&1 && break
  sleep 5
done
kubectl get --raw /readyz >/dev/null 2>&1 \
  && ok "apiserver back up" || fail "apiserver did not come back. Check ctrl-1 before doing anything else"

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo "Files captured:"
find "$OUT" -type f | sort

if [[ ${#FAILED[@]} -gt 0 ]]; then
  echo ""
  echo "FAILED (${#FAILED[@]}):"
  for f in "${FAILED[@]}"; do echo "  - $f"; done
  echo ""
  echo "Fix the failures before relying on this backup."
  exit 1
fi

echo ""
echo "Before encrypting, make a Tailscale auth key. The cluster does not hold one:"
echo "  https://login.tailscale.com/admin/settings/keys"
echo ""
echo "Encrypt. age asks for a passphrase twice, and you need it to decrypt:"
echo "  cd ~/Desktop && tar czf - cluster-backup/ | age -p > ~/Desktop/cluster-backup.tar.gz.age"
echo ""
echo "Check it decrypts, then delete the plaintext:"
echo "  age -d ~/Desktop/cluster-backup.tar.gz.age | tar tzf - | wc -l"
echo "  rm -rf $OUT/"
echo ""
echo "Move ~/Desktop/cluster-backup.tar.gz.age somewhere safe yourself."
echo ""
echo "To restore, decrypt:"
echo "  mkdir -p ~/Desktop/unencrypted-backup"
echo "  age -d ~/Desktop/cluster-backup.tar.gz.age | tar xzf - -C ~/Desktop/unencrypted-backup --strip-components=1"
