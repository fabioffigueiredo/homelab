#!/bin/bash
# ============================================================
# HEALTH CHECK — Monitora serviços e envia alertas
# Crontab: */5 * * * * /opt/homelab/scripts/health-check.sh
# ============================================================

# Carrega variáveis de ambiente
HOMELAB_DIR="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$HOMELAB_DIR/.env" ] && export $(grep -v '^#' "$HOMELAB_DIR/.env" | xargs 2>/dev/null)

TELEGRAM_TOKEN="${TELEGRAM_TOKEN:-}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"
ALERT_DISK=85      # % de uso do disco para alertar
ALERT_MEM=90       # % de uso de memória para alertar
LOG="/var/log/homelab-health.log"

send_alert() {
  local msg="🚨 *HomeLab Alert*\n$1"
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] ALERTA: $1" >> "$LOG"

  # Telegram
  if [ -n "$TELEGRAM_TOKEN" ] && [ -n "$TELEGRAM_CHAT_ID" ]; then
    curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_TOKEN}/sendMessage" \
      -d "chat_id=${TELEGRAM_CHAT_ID}" \
      -d "parse_mode=Markdown" \
      -d "text=$msg" > /dev/null 2>&1
  fi
}

# --- Containers parados inesperadamente ---
STOPPED=$(docker ps -a \
  --filter "status=exited" \
  --filter "label=com.docker.compose.project" \
  --format "{{.Names}}" | grep -v "^$" | tr '\n' ', ')

if [ -n "$STOPPED" ]; then
  send_alert "Containers parados: ${STOPPED%,}"
fi

# --- Uso de disco ---
DISK_USAGE=$(df / | awk 'NR==2{gsub(/%/,""); print $5}')
if [ "$DISK_USAGE" -gt "$ALERT_DISK" ]; then
  send_alert "Disco em ${DISK_USAGE}% de uso! (limite: ${ALERT_DISK}%)"
fi

# --- Uso de memória ---
MEM_USAGE=$(free | awk '/^Mem:/{printf "%.0f", ($3/$2)*100}')
if [ "$MEM_USAGE" -gt "$ALERT_MEM" ]; then
  send_alert "Memória em ${MEM_USAGE}% de uso! (limite: ${ALERT_MEM}%)"
fi

# --- Endpoints HTTP (verifica se serviços respondem) ---
check_http() {
  local name="$1"
  local url="$2"
  if ! curl -s -o /dev/null -w "%{http_code}" "$url" | grep -qE "^[23]"; then
    send_alert "$name não está respondendo em $url"
  fi
}

check_http "Portainer"  "http://localhost:9000"
check_http "Grafana"    "http://localhost:3000"
check_http "MLflow"     "http://localhost:5000"
check_http "Jupyter"    "http://localhost:8888"

echo "[$(date '+%Y-%m-%d %H:%M:%S')] Health check concluído" >> "$LOG"
