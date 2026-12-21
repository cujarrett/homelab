#!/usr/bin/env bash
# backup-wordpress.sh
# Backs up a WordPress site running in the Wordpress stack, producing exactly
# the layout restore-wordpress.sh expects:
#   <backup-dir>/wordpress-backup.sql
#   <backup-dir>/wp-content.tar.gz
#
# Usage:
#   ./scripts/wordpress/backup-wordpress.sh \
#     --namespace   mattjarrett-com \
#     --instance    mattjarrett-com \
#     [--backup-dir /path/to/backup]
#
# --backup-dir defaults to ~/Desktop/wp-backups/<instance>/<date-time>,
# so each run gets its own folder.

set -euo pipefail

BACKUP_DIR=""
NAMESPACE=""
INSTANCE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --backup-dir)  BACKUP_DIR="$2";  shift 2 ;;
    --namespace)   NAMESPACE="$2";   shift 2 ;;
    --instance)    INSTANCE="$2";    shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

missing=()
[[ -z "$NAMESPACE" ]]  && missing+=("--namespace")
[[ -z "$INSTANCE" ]]   && missing+=("--instance")
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "ERROR: Missing required arguments: ${missing[*]}"
  exit 1
fi

[[ -z "$BACKUP_DIR" ]] && BACKUP_DIR="$HOME/Desktop/wp-backups/$INSTANCE/$(date +%Y-%m-%d-%H%M)"
mkdir -p "$BACKUP_DIR"
SQL_FILE="$BACKUP_DIR/wordpress-backup.sql"
WP_CONTENT_TAR="$BACKUP_DIR/wp-content.tar.gz"

DB_POD=$(kubectl get pod -n "$NAMESPACE" -l "app=mariadb,instance=$INSTANCE" -o jsonpath='{.items[0].metadata.name}')
WP_POD=$(kubectl get pod -n "$NAMESPACE" -l "app=wordpress,instance=$INSTANCE" -o jsonpath='{.items[0].metadata.name}')
echo "==> MariaDB pod: $DB_POD"
echo "==> WordPress pod: $WP_POD"

echo "==> Dumping database..."
kubectl exec -n "$NAMESPACE" "$DB_POD" -- bash -c \
  'mariadb-dump -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" --single-transaction "$MYSQL_DATABASE"' \
  > "$SQL_FILE"

if ! tail -c 200 "$SQL_FILE" | grep -q "Dump completed"; then
  echo "ERROR: dump is cut short - no 'Dump completed' line at the end of $SQL_FILE"
  exit 1
fi
echo "    $(du -h "$SQL_FILE" | cut -f1) - ok"

echo "==> Streaming wp-content (this can take a while for multi-GB sites)..."
# SPDY: kubectl's default WebSocket transport drops long streams from this cluster partway.
# rc <= 1: tar exits 1 when a live site writes files mid-read, and the archive is still complete.
KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false kubectl exec -n "$NAMESPACE" "$WP_POD" -c wordpress -- \
  sh -c 'tar czf - -C /var/www/html wp-content; rc=$?; [ "$rc" -le 1 ] || exit "$rc"' \
  > "$WP_CONTENT_TAR"

echo "==> Verifying archive..."
# macOS tar treats ._* files as Mac metadata and stops early on uploads copied from a Mac.
# !mac-ext lists them as plain files.
entries=$(tar --options '!mac-ext' -tzf "$WP_CONTENT_TAR" | wc -l | tr -d ' ')
echo "    $(du -h "$WP_CONTENT_TAR" | cut -f1), $entries entries - ok"

echo ""
echo "==> Backup complete: $BACKUP_DIR"
echo "    Restore with: ./scripts/wordpress/restore-wordpress.sh --backup-dir $BACKUP_DIR --namespace $NAMESPACE --instance $INSTANCE --old-url <url> --new-url <url>"
