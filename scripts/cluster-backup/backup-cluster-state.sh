#!/usr/bin/env bash
# Usage: ./scripts/cluster-backup/backup-cluster-state.sh
#
# Saves workloads-prod-a's secrets and long-retention metrics, and an etcd snapshot of it and fleet-hub, to ~/Desktop/cluster-backup/.
# The WordPress sites have their own backups, so this only checks those are current.
# About 500MB and a few minutes. Run it monthly, before anything risky, and after Cluster API builds a cluster.
# The closing output says how to encrypt and decrypt it.
#
# Talos's secrets.yaml and talosconfig live in Parameter Store, so they aren't copied here.
set -uo pipefail

OUT="$HOME/Desktop/cluster-backup"
CONTROL_PLANE="192.168.10.141"
FLEET_HUB="192.168.10.140"
# Busybox reads volumes whose own containers have no shell or tar.
HELPER_IMAGE="busybox:1.37.0@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028"

# Old files would mix with new ones.
if [[ -e "$OUT" ]]; then
  echo "Remove $OUT first: rm -rf $OUT"
  exit 1
fi

FAILED=()

ok()   { echo "  [ok] $1"; }
fail() { echo "  [FAIL] $1"; FAILED+=("$1"); }

mkdir -p "$OUT"

# Tars a running pod's volume through a helper pod on the same node.
# Longhorn lets a second pod on that node mount the volume.
# The helper runs as the pod's own user, so it passes the restricted pod-security level.
pvc_tar() {
  local ns=$1 pod=$2 out=$3 node claim uid gid
  node=$(kubectl get pod -n "$ns" "$pod" -o jsonpath='{.spec.nodeName}')
  claim=$(kubectl get pod -n "$ns" "$pod" -o jsonpath='{.spec.volumes[?(@.persistentVolumeClaim)].persistentVolumeClaim.claimName}')
  uid=$(kubectl get pod -n "$ns" "$pod" -o jsonpath='{.spec.securityContext.runAsUser}')
  gid=$(kubectl get pod -n "$ns" "$pod" -o jsonpath='{.spec.securityContext.runAsGroup}')
  kubectl apply -f - >/dev/null <<YAML || return 1
apiVersion: v1
kind: Pod
metadata: {name: backup-helper, namespace: $ns}
spec:
  nodeName: $node
  restartPolicy: Never
  securityContext: {runAsNonRoot: true, runAsUser: ${uid:-65534}, runAsGroup: ${gid:-65534}, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: tar
      image: $HELPER_IMAGE
      command: ["sleep", "3600"]
      securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: ["ALL"]}}
      volumeMounts: [{name: data, mountPath: /data, readOnly: true}]
  volumes: [{name: data, persistentVolumeClaim: {claimName: $claim, readOnly: true}}]
YAML
  kubectl wait -n "$ns" pod/backup-helper --for=condition=Ready --timeout=120s >/dev/null \
    && kubectl exec -n "$ns" backup-helper -- tar czf - -C /data . > "$out"
  local rc=$?
  # Waits until the pod is gone, because the next volume's helper has the same name.
  kubectl delete pod -n "$ns" backup-helper --now >/dev/null
  return $rc
}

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

# ── WordPress ─────────────────────────────────────────────────────────────────
# Each site has its own nightly backup, so this only checks that the last good one is under 26 hours old.
echo "==> WordPress nightly backups"
SITES=$(kubectl get wordpress -A -o jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}') \
  || fail "list of WordPress sites"
while read -r ns name; do
  [[ -n "$name" ]] || continue
  kubectl get cronjob -n "$ns" "$name-backup" -o json \
    | jq -e '(.status.lastSuccessfulTime // "1970-01-01T00:00:00Z" | fromdateiso8601) > now - 26 * 3600' >/dev/null \
    && ok "$name" || fail "$name has no good backup from the last 26 hours"
done <<< "$SITES"

# ── Long-retention Prometheus ─────────────────────────────────────────────────
# sump-pump and cluster-availability: about 200MB each, and nothing can regenerate them.
# Main Prometheus: metrics that refill, so it is not copied.
# Each volume holds prometheus-db/, which is /prometheus in the pod.
echo "==> Long-retention Prometheus"
for p in sump-pump cluster-availability; do
  pvc_tar monitoring "prometheus-${p}-0" "$OUT/${p}-tsdb.tar.gz" \
    && ok "${p}-tsdb.tar.gz" || fail "${p}-tsdb.tar.gz"
done

# ── etcd ──────────────────────────────────────────────────────────────────────
# A snapshot of each cluster's whole state, taken live.
# fleet-hub: its etcd holds the keys and VM records of every cluster that Cluster API builds.
echo "==> etcd snapshots"
talosctl -n "$CONTROL_PLANE" -e "$CONTROL_PLANE" etcd snapshot "$OUT/etcd.snapshot" >/dev/null \
  && ok "etcd.snapshot" || fail "etcd.snapshot"
talosctl --talosconfig "$HOME/.talos/fleet-hub/talosconfig" -n "$FLEET_HUB" -e "$FLEET_HUB" \
  etcd snapshot "$OUT/fleet-hub-etcd.snapshot" >/dev/null \
  && ok "fleet-hub-etcd.snapshot" || fail "fleet-hub-etcd.snapshot"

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
echo "The sites are not in this backup yet. Download each one, and the next step encrypts them too:"
while read -r _ name; do
  [[ -n "$name" ]] && echo "  ./scripts/wordpress/download-backup.sh $name"
done <<< "$SITES"
echo ""
echo "Before encrypting, make a Tailscale auth key. The cluster does not hold one:"
echo "  https://login.tailscale.com/admin/settings/keys"
echo ""
echo "Encrypt. age asks for a passphrase twice, and you need it to decrypt:"
echo "  cd ~/Desktop && tar czf - cluster-backup/ wp-backups/ | age -p > ~/Desktop/cluster-backup.tar.gz.age"
echo ""
echo "Check it decrypts, then delete the plaintext:"
echo "  age -d ~/Desktop/cluster-backup.tar.gz.age | tar tzf - | wc -l"
echo "  rm -rf $OUT/ ~/Desktop/wp-backups/"
echo ""
echo "Move ~/Desktop/cluster-backup.tar.gz.age somewhere safe yourself."
echo ""
echo "To restore, decrypt:"
echo "  mkdir -p ~/Desktop/unencrypted-backup"
echo "  age -d ~/Desktop/cluster-backup.tar.gz.age | tar xzf - -C ~/Desktop/unencrypted-backup --strip-components=1"
