#!/usr/bin/env bash
# Ежедневный скрипт резервного копирования для Linux / Docker (cron)
# Пример строки crontab: 0 2 * * * /opt/movie_watchlist/scripts/backup_pg.sh >> /var/log/pg_backup.log 2>&1
set -euo pipefail

DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-movie_watchlist}"
DB_USER="${DB_USER:-postgres}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/movie_watchlist}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

mkdir -p "$BACKUP_DIR"
STAMP="$(date +%Y%m%d_%H%M%S)"
FILE_NAME="${DB_NAME}_full_${STAMP}.dump"
FULL_PATH="${BACKUP_DIR}/${FILE_NAME}"
START_MS=$(date +%s%3N)

LOG_ID=$(psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -t -A -c \
  "INSERT INTO backup_log (backup_type, file_name, status, initiated_by) VALUES ('full', '${FILE_NAME}', 'running', 'cron') RETURNING id;")

if pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -F c -Z 6 -f "$FULL_PATH"; then
    END_MS=$(date +%s%3N)
    DURATION_MS=$((END_MS - START_MS))
    FILE_SIZE=$(stat -c%s "$FULL_PATH")
    psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -c \
      "UPDATE backup_log SET status='success', file_size_bytes=${FILE_SIZE}, duration_ms=${DURATION_MS}, finished_at=NOW() WHERE id=${LOG_ID};"
    find "$BACKUP_DIR" -name "*.dump" -type f -mtime "+${RETENTION_DAYS}" -delete
    echo "$(date -Iseconds) [OK] ${FILE_NAME} (${FILE_SIZE} bytes, ${DURATION_MS} ms)"
else
    END_MS=$(date +%s%3N)
    DURATION_MS=$((END_MS - START_MS))
    psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -c \
      "UPDATE backup_log SET status='failed', duration_ms=${DURATION_MS}, finished_at=NOW(), error_message='pg_dump failed' WHERE id=${LOG_ID};"
    echo "$(date -Iseconds) [ERROR] ${FILE_NAME} failed" >&2
    exit 1
fi
