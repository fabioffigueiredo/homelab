#!/usr/bin/env bash
# ============================================================
# push-to-github.sh — Sobe o homelab para o GitHub
# Execute UMA ÚNICA VEZ na sua máquina local
# ============================================================

set -e

REPO_URL="https://github.com/fabioffigueiredo/homelab.git"
BRANCH="main"

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║   VPS HomeLab → GitHub Push Script       ║"
echo "╚══════════════════════════════════════════╝"
echo ""

# 1. Configura identidade git (se não estiver configurada)
if [ -z "$(git config --global user.name)" ]; then
  git config --global user.name "Fabio Figueiredo"
  git config --global user.email "fabioinformacao@gmail.com"
  echo "✅ Git configurado"
fi

# 2. Inicializa o repositório
echo "📁 Inicializando repositório git..."
git init
git checkout -b "$BRANCH" 2>/dev/null || git checkout "$BRANCH"

# 3. Garante que .env NÃO vai para o Git
if [ -f ".env" ]; then
  echo "🔒 Encontrei .env — não será commitado (protegido pelo .gitignore)"
fi

# 4. Adiciona todos os arquivos permitidos pelo .gitignore
echo "📦 Adicionando arquivos..."
git add .

# 5. Mostra o que vai ser commitado
echo ""
echo "📋 Arquivos a serem commitados:"
git status --short
echo ""

# 6. Cria o commit inicial
echo "💬 Criando commit inicial..."
git commit -m "feat: configuração inicial do VPS HomeLab

- Traefik v3 + Portainer (reverse proxy + container management)
- Stack de monitoramento: Prometheus + Grafana + Node Exporter + cAdvisor
- Nextcloud 28 + MariaDB + Redis
- MLOps Lab: MLflow + JupyterLab + PostgreSQL
- MCP Server (FastMCP) para acesso do Claude à VPS
- OpenClaw: scripts de instalação nativa + SSH tunnel
- Scripts de automação: setup, start-all, stop-all, backup, health-check
- Guia interativo HTML completo

Co-Authored-By: Claude Sonnet 4.6 <noreply@anthropic.com>"

# 7. Adiciona o remote (ou atualiza se já existir)
echo ""
echo "🔗 Configurando remote origin..."
if git remote get-url origin &>/dev/null; then
  git remote set-url origin "$REPO_URL"
  echo "   Remote atualizado: $REPO_URL"
else
  git remote add origin "$REPO_URL"
  echo "   Remote adicionado: $REPO_URL"
fi

# 8. Push
echo ""
echo "🚀 Fazendo push para GitHub..."
echo "   (Será pedido seu usuário/senha ou token GitHub)"
echo ""
git push -u origin "$BRANCH"

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║   ✅ Push concluído com sucesso!          ║"
echo "║                                          ║"
echo "║   https://github.com/fabioffigueiredo/   ║"
echo "║   homelab                                ║"
echo "╚══════════════════════════════════════════╝"
echo ""
