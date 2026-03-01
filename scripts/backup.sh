#!/bin/bash
# ============================================================
# BACKUP — Backup automático dos dados do HomeLab
# Crontab: 0 2 * * * /opt/homelab/scripts/backup.sh
# ============================================================

set -euo pipefail

BACKUP_DIR="/opt/homelab/data/backups"
DATE=$(date +%Y%m%d_%H%M%S)
RETENTION_DAYS=7
LOG="/var/log/homelab-backup.log"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG"; }

log "=== Iniciando backup $DATE ==="

mkdir -p "$BACKUP_DIR"

# --- Backup PostgreSQL (MLOps) ---
if docker ps --format '{{.Names}}' | grep -q "mlops-db"; then
  log "Backup PostgreSQL (MLOps)..."
  docker exec mlops-db pg_dumpall -U mlflow | \
    gzip > "$BACKUP_DIR/mlops_postgres_$DATE.sql.gz"
  log "PostgreSQL backup OK"
fi

# --- Backup MySQL/MariaDB (Nextcloud) ---
if docker ps --format '{{.Names}}' | grep -q "nextcloud-db"; then
  log "Backup MariaDB (Nextcloud)..."
  docker exec nextcloud-db mysqldump \
    -u root -p"${NEXTCLOUD_DB_ROOT_PASS:-rootpass123}" \
    --all-databases | gzip > "$BACKUP_DIR/nextcloud_db_$DATE.sql.gz"
  log "MariaDB backup OK"
fi

# --- Backup volumes Docker ---
for vol in nextcloud-data mlflow-artifacts jupyter-data; do
  if docker volume ls --format '{{.Name}}' | grep -q "^${vol}$"; then
    log "Backup volume: $vol..."
    docker run --rm \
      -v "${vol}:/data:ro" \
      -v "$BACKUP_DIR:/backup" \
      alpine tar czf "/backup/${vol}_$DATE.tar.gz" /data
    log "Volume $vol backup OK"
  fi
done

# --- Backup configurações ---
log "Backup de configurações..."
tar czf "$BACKUP_DIR/configs_$DATE.tar.gz" \
  /opt/homelab/core \
  /opt/homelab/monitoring \
  /opt/homelab/nextcloud \
  /opt/homelab/mlops \
  /opt/homelab/.env 2>/dev/null || true

# --- Limpar backups antigos ---
log "Limpando backups com mais de $RETENTION_DAYS dias..."
find "$BACKUP_DIR" -name "*.gz" -mtime +$RETENTION_DAYS -delete
log "Limpeza concluída"

# --- Sumário ---
BACKUP_SIZE=$(du -sh "$BACKUP_DIR" | cut -f1)
log "=== Backup concluído! Tamanho total: $BACKUP_SIZE ==="
