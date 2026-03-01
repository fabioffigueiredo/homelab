#!/bin/bash
# ============================================================
# OPENCLAW — Instalação na VPS (Ubuntu 24.04 LTS)
# Método: npm global + systemd daemon (recomendado pela docs)
#
# COMO USAR:
#   1. Copie este script para a VPS
#   2. Execute: bash install-openclaw.sh
#   3. No seu PC local, rode: bash tunnel-openclaw.sh
#   4. Abra: http://127.0.0.1:18789
# ============================================================

set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
log()  { echo -e "${GREEN}[$(date '+%H:%M:%S')] ✅ $1${NC}"; }
info() { echo -e "${CYAN}[$(date '+%H:%M:%S')] ℹ  $1${NC}"; }
warn() { echo -e "${YELLOW}[$(date '+%H:%M:%S')] ⚠️  $1${NC}"; }

echo ""
echo "╔════════════════════════════════════════╗"
echo "║   🦅 OpenClaw — Instalação VPS          ║"
echo "╚════════════════════════════════════════╝"
echo ""

# ── 1. Verifica usuário ────────────────────────────────────
if [ "$EUID" -eq 0 ]; then
  warn "Rodando como root. O OpenClaw funciona melhor como usuário normal."
  warn "Recomendado: execute como o usuário 'deploy' ou seu usuário padrão."
  read -p "Continuar como root mesmo assim? [s/N] " confirm
  [[ "$confirm" =~ ^[Ss]$ ]] || exit 1
fi

INSTALL_USER="${SUDO_USER:-$(whoami)}"
info "Instalando para o usuário: $INSTALL_USER"

# ── 2. Instala Node.js 22 (LTS) ───────────────────────────
log "Verificando Node.js..."
NODE_VERSION=$(node --version 2>/dev/null | grep -oP '\d+' | head -1 || echo "0")

if [ "$NODE_VERSION" -lt 22 ]; then
  log "Instalando Node.js 22 LTS..."
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
  log "Node.js $(node --version) instalado!"
else
  log "Node.js $(node --version) já instalado (OK)"
fi

# ── 3. Instala OpenClaw via npm ────────────────────────────
log "Instalando OpenClaw via npm..."
npm install -g openclaw@latest

log "OpenClaw $(openclaw --version 2>/dev/null || echo 'instalado') ✓"

# ── 4. Firewall — garante porta NÃO exposta publicamente ──
log "Verificando firewall (porta 18789 deve ficar fechada para internet)..."
if command -v ufw &>/dev/null; then
  # Garante que a porta NÃO está exposta (só acessível via SSH tunnel)
  ufw deny 18789/tcp 2>/dev/null || true
  log "UFW: porta 18789 bloqueada externamente ✓ (acesso só via SSH tunnel)"
fi

# ── 5. Onboarding ──────────────────────────────────────────
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  PRÓXIMO PASSO: Configuração Inicial"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
info "Execute o comando abaixo para configurar o OpenClaw:"
echo ""
echo -e "  ${CYAN}openclaw onboard --install-daemon${NC}"
echo ""
echo "  Isso vai:"
echo "  • Criar um token de autenticação seguro"
echo "  • Instalar o daemon systemd (início automático)"
echo "  • Configurar os canais (Telegram, WhatsApp, etc.)"
echo ""
info "Quando terminar, use o SSH tunnel para acessar do seu PC:"
echo -e "  ${CYAN}ssh -N -L 18789:127.0.0.1:18789 deploy@SEU_IP${NC}"
echo ""

# ── 6. Instala o serviço systemd system-wide ──────────────
log "Criando serviço systemd para inicialização automática..."

cat > /etc/systemd/system/openclaw.service << 'EOF'
[Unit]
Description=OpenClaw AI Assistant Gateway
Documentation=https://docs.openclaw.ai
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
# Troque "deploy" pelo seu usuário se necessário
User=deploy
Environment=HOME=/home/deploy
Environment=NODE_ENV=production
ExecStart=/usr/bin/openclaw gateway --port 18789
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=openclaw

# Segurança: bind apenas em localhost (NUNCA expor publicamente)
# O acesso externo é feito via SSH tunnel

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
log "Serviço systemd criado (inicie após o onboarding)"

echo ""
echo "╔════════════════════════════════════════════╗"
echo "║  ✅ Instalação concluída!                   ║"
echo "╚════════════════════════════════════════════╝"
echo ""
echo "📋 PRÓXIMOS PASSOS:"
echo "  1. openclaw onboard --install-daemon    (configuração inicial)"
echo "  2. systemctl enable --now openclaw      (ativa daemon)"
echo "  3. No SEU PC: bash tunnel-openclaw.sh   (abre o tunnel)"
echo "  4. Abra:      http://127.0.0.1:18789    (interface web)"
echo ""
echo "📊 Comandos úteis:"
echo "  openclaw status                        (status do gateway)"
echo "  openclaw doctor                        (diagnóstico)"
echo "  journalctl -u openclaw -f              (logs em tempo real)"
echo ""
