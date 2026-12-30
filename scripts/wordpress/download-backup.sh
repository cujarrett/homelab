#!/usr/bin/env bash
# download-backup.sh
# Downloads one nightly backup of a WordPress site, in the layout
# restore-wordpress.sh expects. Lists every backup first, then takes the newest.
#
# Usage:
#   ./scripts/wordpress/download-backup.sh <site> [backup]
#
#   ./scripts/wordpress/download-backup.sh foo
#   ./scripts/wordpress/download-backup.sh foo 2026-12-30-0100

set -euo pipefail

SITE="${1:?Usage: download-backup.sh <site> [backup]}"
BACKUP="${2:-}"
BUCKET="platform-$SITE-$SITE-backups"

# Backups live in Garage, which answers only inside the cluster, so this opens a tunnel.
# kubectl picks a free local port, and the tunnel closes when the script ends.
TUNNEL_LOG=$(mktemp)
kubectl port-forward -n garage svc/garage :3900 > "$TUNNEL_LOG" &
TUNNEL_PID=$!
# Keeps bash from printing a "Terminated" line when the tunnel closes.
disown
trap 'kill "$TUNNEL_PID" 2>/dev/null || true; rm -f "$TUNNEL_LOG"' EXIT
PORT=""
for _ in {1..50}; do
  PORT=$(sed -nE 's/^Forwarding from 127\.0\.0\.1:([0-9]+).*/\1/p' "$TUNNEL_LOG")
  [[ -n "$PORT" ]] && break
  sleep 0.2
done
[[ -n "$PORT" ]] || { echo "ERROR: could not open a tunnel to Garage"; exit 1; }

# Garage speaks the S3 protocol, so the aws command reads it. Nothing here touches Amazon.
# These are the site's own Garage key, and they last only as long as this script.
key() { kubectl get secret -n "$SITE" "$SITE-backups.key" -o "jsonpath={.data.$1}" | base64 -d; }
AWS_ACCESS_KEY_ID=$(key access-key-id)
AWS_SECRET_ACCESS_KEY=$(key secret-access-key)
unset AWS_PROFILE AWS_SESSION_TOKEN
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
export AWS_ENDPOINT_URL="http://127.0.0.1:$PORT" AWS_DEFAULT_REGION=us-east-1

BACKUPS=$(aws s3 ls "s3://$BUCKET/" | awk '$1 == "PRE" {sub("/$", "", $2); print $2}' | sort)
[[ -n "$BACKUPS" ]] || { echo "ERROR: $SITE has no backups yet"; exit 1; }
echo "==> Backups of $SITE:"
echo "$BACKUPS"

[[ -n "$BACKUP" ]] || BACKUP=$(tail -n 1 <<< "$BACKUPS")
grep -qxF -- "$BACKUP" <<< "$BACKUPS" || { echo "ERROR: no backup named $BACKUP"; exit 1; }

DEST="$HOME/Desktop/wp-backups/$SITE/$BACKUP"
echo "==> Downloading $BACKUP..."
aws s3 cp --recursive "s3://$BUCKET/$BACKUP/" "$DEST/"
echo "==> Saved in $DEST"
