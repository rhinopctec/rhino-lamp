#!/usr/bin/env sh
# Backs up MySQL (all databases), PostgreSQL (if running) and the www folder.
# Usage: sh scripts/backup.sh [days-to-keep]     Default keeps 14 days.
# Cron:  15 2 * * * sh /root/docker/rhino-lamp-v1.0/scripts/backup.sh >> /var/log/rhino-lamp-backup.log 2>&1
set -eu
cd "$(dirname "$0")/.."
KEEP_DAYS="${1:-14}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="backups/$STAMP"
mkdir -p "$OUT"

echo "[$(date)] Backing up to $OUT"

docker compose exec -T mysql sh -c 'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --all-databases --single-transaction --routines --events --triggers' \
  | gzip > "$OUT/mysql-all.sql.gz"
echo "  MySQL done"

if docker compose ps --status running --services | grep -qx postgres; then
  docker compose exec -T postgres sh -c 'exec pg_dumpall -U "$POSTGRES_USER"' | gzip > "$OUT/postgres-all.sql.gz"
  echo "  PostgreSQL done"
fi

tar -czf "$OUT/www.tar.gz" www
cp .env "$OUT/env.backup" && chmod 600 "$OUT/env.backup"
echo "  Files done"

find backups -mindepth 1 -maxdepth 1 -type d -mtime +"$KEEP_DAYS" -exec rm -rf {} +
echo "[$(date)] Finished. Kept the last $KEEP_DAYS days."
