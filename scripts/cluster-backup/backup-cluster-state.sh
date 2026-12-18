#!/usr/bin/env bash
# Usage: ./scripts/cluster-backup/backup-cluster-state.sh
#
# Saves every cluster secret, app data and an etcd snapshot to ~/Desktop/cluster-backup/.
# About 7GB and a few minutes. Run it monthly and before anything risky.
# The closing output says how to encrypt and decrypt it.
#
# Talos's secrets.yaml and talosconfig live in Parameter Store, so they aren't copied here.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$HOME/Desktop/cluster-backup"
CONTROL_PLANE="192.168.10.141"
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
  kubectl delete pod -n "$ns" backup-helper --wait=false >/dev/null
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

# ── Ghost ─────────────────────────────────────────────────────────────────────
# Use kubectl cp for the SQLite DB (single file, reliable over slow links).
# Tar images/files/settings separately, skipping logs (large, not needed for restore).
echo "==> Ghost content"
GHOST_POD=$(kubectl get pod -n blog -l app=ghost -o jsonpath='{.items[0].metadata.name}')

kubectl cp "blog/${GHOST_POD}:/var/lib/ghost/content/data/ghost.db" "$OUT/ghost.db" \
  && ok "ghost.db" || fail "ghost.db"

kubectl exec -n blog deploy/ghost -- sh -c 'cd /var/lib/ghost/content && tar czf - --exclude=logs --exclude=lost+found --exclude=public images files settings themes' > "$OUT/ghost-media.tar.gz" \
  && ok "ghost-media.tar.gz" || fail "ghost-media.tar.gz"

# ── WordPress ─────────────────────────────────────────────────────────────────
# Every Wordpress XR, in the layout restore-wordpress.sh reads.
while read -r ns name; do
  echo "==> WordPress ($name)"
  "$SCRIPT_DIR/../wordpress/backup-wordpress.sh" \
    --namespace "$ns" --instance "$name" --backup-dir "$OUT/wordpress/$name" \
    && ok "wordpress/$name" || fail "wordpress/$name"
done < <(kubectl get wordpress -A -o jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}')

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
# A snapshot of the whole cluster's state, taken live.
echo "==> etcd snapshot"
talosctl -n "$CONTROL_PLANE" -e "$CONTROL_PLANE" etcd snapshot "$OUT/etcd.snapshot" >/dev/null \
  && ok "etcd.snapshot" || fail "etcd.snapshot"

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
