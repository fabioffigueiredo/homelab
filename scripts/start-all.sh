#!/bin/bash
# ============================================================
# START ALL — Inicia todos os serviços do homelab
# Uso: bash scripts/start-all.sh [--only=core|monitoring|nextcloud|mlops]
# ============================================================

HOMELAB_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

log()  { echo -e "${GREEN}[$(date '+%H:%M:%S')] ▶ $1${NC}"; }
warn() { echo -e "${YELLOW}[$(date '+%H:%M:%S')] ⚠ $1${NC}"; }

# Carrega variáveis de ambiente
if [ -f "$HOMELAB_DIR/.env" ]; then
  export $(grep -v '^#' "$HOMELAB_DIR/.env" | xargs)
else
  warn "Arquivo .env não encontrado! Usando valores padrão."
fi

ONLY="${1:-}"

start_service() {
  local name="$1"
  local dir="$HOMELAB_DIR/$name"
  if [ -f "$dir/docker-compose.yml" ]; then
    log "Iniciando $name..."
    docker compose -f "$dir/docker-compose.yml" up -d --remove-orphans
    log "$name rodando!"
  fi
}

echo ""
echo "🚀 Iniciando HomeLab..."
echo ""

# Core SEMPRE sobe primeiro (cria a rede homelab-network)
start_service "core"

# Aguarda a rede estar pronta
sleep 3

if [ -z "$ONLY" ] || [ "$ONLY" == "--only=monitoring" ]; then
  start_service "monitoring"
fi

if [ -z "$ONLY" ] || [ "$ONLY" == "--only=nextcloud" ]; then
  start_service "nextcloud"
fi

if [ -z "$ONLY" ] || [ "$ONLY" == "--only=mlops" ]; then
  start_service "mlops"
fi

echo ""
echo "╔═══════════════════════════════════╗"
echo "║   ✅ Todos os serviços no ar!      ║"
echo "╚═══════════════════════════════════╝"
echo ""

VPS_IP=$(curl -s ifconfig.me 2>/dev/null || echo "SEU_IP")
echo "🌐 Acesse seus serviços:"
echo "  • Portainer   → http://$VPS_IP:9000"
echo "  • Traefik     → http://$VPS_IP:8080"
echo "  • Grafana     → http://$VPS_IP:3000"
echo "  • Prometheus  → http://$VPS_IP:9090"
echo "  • Nextcloud   → http://$VPS_IP:8083"
echo "  • MLflow      → http://$VPS_IP:5000"
echo "  • Jupyter     → http://$VPS_IP:8888"
echo ""
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
