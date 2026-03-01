#!/bin/bash
# Para todos os serviços do homelab

HOMELAB_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "🛑 Parando HomeLab..."

for service in mlops nextcloud monitoring core; do
  if [ -f "$HOMELAB_DIR/$service/docker-compose.yml" ]; then
    echo "  Parando $service..."
    docker compose -f "$HOMELAB_DIR/$service/docker-compose.yml" down
  fi
done

echo "✅ HomeLab parado com segurança."
