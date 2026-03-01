#!/bin/bash
# ============================================================
# ADD SERVICE — Adiciona um novo serviço ao homelab
# Uso: bash scripts/add-service.sh meu-servico
# ============================================================

HOMELAB_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SERVICE_NAME="${1:-}"

if [ -z "$SERVICE_NAME" ]; then
  echo "Uso: bash add-service.sh <nome-do-servico>"
  echo "Exemplo: bash add-service.sh meu-app"
  exit 1
fi

SERVICE_DIR="$HOMELAB_DIR/$SERVICE_NAME"

if [ -d "$SERVICE_DIR" ]; then
  echo "❌ Serviço '$SERVICE_NAME' já existe em $SERVICE_DIR"
  exit 1
fi

echo "🔧 Criando novo serviço: $SERVICE_NAME"
mkdir -p "$SERVICE_DIR"

# Template docker-compose.yml para novo serviço
cat > "$SERVICE_DIR/docker-compose.yml" << EOF
# ============================================================
# SERVIÇO: $SERVICE_NAME
# Porta: (definir abaixo)
# ============================================================

services:

  $SERVICE_NAME:
    image: SEU_DOCKER_IMAGE:latest
    container_name: $SERVICE_NAME
    restart: unless-stopped
    # ports:
    #   - "PORTA_HOST:PORTA_CONTAINER"
    environment:
      - TZ=America/Sao_Paulo
    # volumes:
    #   - ${SERVICE_NAME}-data:/data
    networks:
      - homelab-network
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.${SERVICE_NAME}.rule=Host(\`${SERVICE_NAME}.\${DOMAIN:-localhost}\`)"
      - "traefik.http.routers.${SERVICE_NAME}.entrypoints=web"

networks:
  homelab-network:
    external: true

# volumes:
#   ${SERVICE_NAME}-data:
EOF

echo "✅ Serviço criado em: $SERVICE_DIR/docker-compose.yml"
echo ""
echo "📋 Próximos passos:"
echo "  1. Edite o arquivo: vim $SERVICE_DIR/docker-compose.yml"
echo "  2. Configure a imagem, porta e volumes"
echo "  3. Inicie: docker compose -f $SERVICE_DIR/docker-compose.yml up -d"
