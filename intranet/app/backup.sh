#!/usr/bin/env bash
# 手动备份数据库：sudo bash /opt/medical-qc/backup.sh
set -euo pipefail
APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set -a; . "$APP_DIR/.env"; set +a
BACKUP_DIR="$APP_DIR/backups"
mkdir -p "$BACKUP_DIR"
DB_PASS="$(grep '^DB_PASS=' "$APP_DIR/.env" | head -1 | cut -d= -f2-)"
FILE="$BACKUP_DIR/qc-$(date +%Y%m%d-%H%M%S).sql.gz"
PGPASSWORD="$DB_PASS" pg_dump -h 127.0.0.1 -U qc -d qcdb | gzip -9 > "$FILE"
echo "备份完成: $FILE"
