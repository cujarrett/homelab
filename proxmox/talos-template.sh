#!/usr/bin/env bash
# Makes the VM template Cluster API copies, at the Talos version in talos/fleet-hub/common.yaml.
# Run it from the repo root after a Talos upgrade. The tag names the version, and cluster files pick a template by tag.
# nocloud: this Talos image reads its settings from the small ISO that Cluster API attaches.
set -euo pipefail

image=$(sed -n 's|.*metal-installer/||p' talos/fleet-hub/common.yaml)
schematic=${image%%:*}
version=${image##*:}
tag=talos-${version//./-}

ssh root@node-1 bash -s -- "$schematic" "$version" "$tag" <<'REMOTE'
set -euo pipefail
# The braces make bash read the whole script before a command can swallow the rest of it.
{
schematic=$1 version=$2 tag=$3
if grep -qsE "^tags:.*\b$tag\b" /etc/pve/qemu-server/9*.conf; then echo "$tag already exists"; exit; fi
id=9001
while qm status "$id" >/dev/null 2>&1; do id=$((id + 1)); done

disk=$(mktemp /var/tmp/talos.XXXXXX)
trap 'rm -f "$disk"' EXIT
curl -fsSL "https://factory.talos.dev/image/$schematic/$version/nocloud-amd64.raw.xz" | xz -d >"$disk"

qm create "$id" --name "$tag" --tags "$tag" --pool templates --ostype l26 --machine q35 --bios ovmf \
  --cpu host --cores 2 --memory 4096 --balloon 0 --agent enabled=1 \
  --scsihw virtio-scsi-single --net0 virtio,bridge=vmbr0 --serial0 socket --vga serial0 \
  --efidisk0 local-zfs:1,efitype=4m,pre-enrolled-keys=0 \
  --scsi0 "local-zfs:0,import-from=$disk,discard=on,iothread=1,ssd=1" --boot order=scsi0 >/dev/null
qm template "$id" >/dev/null
echo "ok: template $id has tag $tag"
} </dev/null
REMOTE
