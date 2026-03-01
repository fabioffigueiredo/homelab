#!/bin/bash
# ============================================================
# OPENCLAW — SSH Tunnel (execute no SEU PC LOCAL)
# Conecta com segurança ao OpenClaw rodando na VPS
#
# COMO USAR:
#   bash tunnel-openclaw.sh
#   (depois abra http://127.0.0.1:18789 no navegador)
#
# PERSONALIZAÇÃO:
#   Edite as variáveis abaixo com os dados da sua VPS
# ============================================================

# ── Configuração — EDITE AQUI ──────────────────────────────
VPS_IP="${VPS_IP:-SEU_IP_AQUI}"       # IP da sua Contabo VPS
VPS_USER="${VPS_USER:-deploy}"         # Usuário SSH na VPS
VPS_PORT="${VPS_PORT:-22}"             # Porta SSH (padrão: 22)
LOCAL_PORT="${LOCAL_PORT:-18789}"      # Porta local (não altere)
REMOTE_PORT="${REMOTE_PORT:-18789}"    # Porta remota (não altere)
# ──────────────────────────────────────────────────────────

GREEN='\033[0;32m'; CYAN='\033[0;36m'; YELLOW='\033[1;33m'; NC='\033[0m'

if [ "$VPS_IP" = "SEU_IP_AQUI" ]; then
  echo -e "${YELLOW}⚠️  Configure o VPS_IP no topo do arquivo tunnel-openclaw.sh${NC}"
  echo "   Ou execute: VPS_IP=1.2.3.4 bash tunnel-openclaw.sh"
  exit 1
fi

echo ""
echo "╔═══════════════════════════════════════════════╗"
echo "║   🔒 OpenClaw SSH Tunnel                       ║"
echo "╚═══════════════════════════════════════════════╝"
echo ""
echo -e "${CYAN}  VPS:    ${VPS_USER}@${VPS_IP}:${VPS_PORT}${NC}"
echo -e "${CYAN}  Tunnel: localhost:${LOCAL_PORT} → VPS:${REMOTE_PORT}${NC}"
echo ""

# Verifica se a porta local já está em uso
if lsof -Pi ":${LOCAL_PORT}" -sTCP:LISTEN -t &>/dev/null 2>&1; then
  echo -e "${YELLOW}⚠️  Porta ${LOCAL_PORT} já está em uso localmente.${NC}"
  echo "   Já existe um tunnel ativo? Verifique: lsof -i :${LOCAL_PORT}"
  echo ""
fi

echo -e "${GREEN}✅ Abrindo SSH tunnel...${NC}"
echo -e "   Pressione ${YELLOW}Ctrl+C${NC} para fechar o tunnel"
echo ""
echo -e "   Acesse: ${CYAN}http://127.0.0.1:${LOCAL_PORT}${NC}"
echo ""

# Abre o tunnel SSH
# -N  → não executa comando remoto (só encaminha porta)
# -L  → encaminha porta local → remota
# -o ServerAliveInterval=60 → mantém conexão viva
# -o ExitOnForwardFailure=yes → falha se não conseguir criar tunnel
ssh \
  -N \
  -L "${LOCAL_PORT}:127.0.0.1:${REMOTE_PORT}" \
  -p "${VPS_PORT}" \
  -o ServerAliveInterval=60 \
  -o ServerAliveCountMax=3 \
  -o ExitOnForwardFailure=yes \
  -o StrictHostKeyChecking=accept-new \
  "${VPS_USER}@${VPS_IP}"

echo ""
echo "🔴 Tunnel encerrado."
