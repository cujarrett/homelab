#!/usr/bin/env bash
# Gives Cluster API on fleet-hub its own Proxmox login. Run it again to replace the token.
#   capi pool: the only VMs it can change. fleet-hub's own VMs stay out of it.
#   templates pool: the images it can copy.
#   Parameter Store: /fleet-hub/cluster-api/proxmox, outside /homelab/ so workloads-prod-a can't read it.
set -euo pipefail
export AWS_PROFILE=admin
name=/fleet-hub/cluster-api/proxmox

# Signs in first, so a mistyped MFA code leaves Proxmox untouched.
aws sts get-caller-identity --query Account --output text >/dev/null

token=$(ssh root@node-1 bash -s <<'REMOTE'
set -euo pipefail
# The braces make bash read the whole script before a command can swallow the rest of it.
{
has() { pvesh get "$1" --output-format json | grep -q "\"$2\":\"$3\""; }
for pool in capi templates; do
  has /pools poolid "$pool" || pveum pool add "$pool" >&2
done
for priv in Sys.Audit Datastore.AllocateSpace; do
  has /access/roles roleid "$priv" || pveum role add "$priv" --privs "$priv" >&2
done
has /access/users userid capmox@pve || pveum user add capmox@pve --comment "Cluster API on fleet-hub" >&2
# Cluster API uploads each VM's Talos config as a small ISO. It gets a folder of its own.
has /storage storage capi-iso || pvesm add dir capi-iso --path /var/lib/capi-iso --content iso >&2

grant() { pveum acl modify "$1" --users capmox@pve --roles "$2" --propagate "$3" >&2; }
grant / Sys.Audit 0
grant /nodes Sys.Audit 1
grant /pool/capi PVEVMAdmin 0
grant /pool/templates PVETemplateUser 0
grant /sdn/zones/localnetwork/vmbr0 PVESDNUser 0
grant /storage/capi-iso PVEDatastoreAdmin 0
grant /storage/local-zfs Datastore.AllocateSpace 0

if has /access/users/capmox@pve/token tokenid capi; then
  pveum user token remove capmox@pve capi >&2
fi
pveum user token add capmox@pve capi --privsep 0 --output-format json
} </dev/null
REMOTE
)

secret=$(jq -r .value <<<"$token")
[ -n "$secret" ] && [ "$secret" != null ] || { echo "FAIL: Proxmox gave no token"; exit 1; }
printf %s "$secret" |
  jq -Rsc '{url: "https://192.168.10.100:8006", token: "capmox@pve!capi", secret: .}' |
  aws ssm put-parameter --region us-east-1 --name "$name" --type SecureString \
    --overwrite --value file:///dev/stdin >/dev/null
echo "ok: token saved in $name"

# The token goes in on stdin, so it stays out of the process list.
seen=$(printf 'header = "Authorization: PVEAPIToken=capmox@pve!capi=%s"\n' "$secret" |
  ssh root@node-1 'curl -sfk -K - "https://localhost:8006/api2/json/cluster/resources?type=vm"' |
  jq -r '.data[] | "\(.vmid) \(.name)"')
echo "VMs the token can see: ${seen:-none}"
