#!/usr/bin/env bash
set -euo pipefail

# WASEL (واصل) — PostgreSQL Backup & Restore Utility
# Usage:
#   ./backup_restore.sh backup /path/to/backup.dump
#   ./backup_restore.sh restore /path/to/backup.dump

ACTION="${1:-}"
FILE_PATH="${2:-}"

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "ERROR: DATABASE_URL must be set." >&2
  exit 1
fi

case "$ACTION" in
  backup)
    if [[ -z "$FILE_PATH" ]]; then
      FILE_PATH="wasel_backup_$(date +%Y%m%d_%H%M%S).dump"
    fi
    pg_dump --format=custom --no-owner --no-acl --file="$FILE_PATH" "$DATABASE_URL"
    echo "Backup created: $FILE_PATH"
    ;;
  restore)
    if [[ -z "$FILE_PATH" || ! -f "$FILE_PATH" ]]; then
      echo "ERROR: Valid backup dump file required for restore." >&2
      exit 1
    fi
    pg_restore --clean --if-exists --no-owner --no-acl --dbname="$DATABASE_URL" "$FILE_PATH"
    echo "Database restored from: $FILE_PATH"
    ;;
  *)
    echo "Usage: $0 {backup|restore} [dump_file]" >&2
    exit 1
    ;;
esac
