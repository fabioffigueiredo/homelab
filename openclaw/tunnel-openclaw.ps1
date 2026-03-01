# ============================================================
# OPENCLAW — SSH Tunnel para Windows (PowerShell)
# Execute no seu PC local para acessar o OpenClaw na VPS
# ============================================================

# ── Configuração — EDITE AQUI ──────────────────────────────
$VPS_IP    = "SEU_IP_AQUI"   # IP da sua Contabo VPS
$VPS_USER  = "deploy"         # Usuário SSH
$VPS_PORT  = 22               # Porta SSH
$LOCAL_PORT  = 18789
$REMOTE_PORT = 18789
# ──────────────────────────────────────────────────────────

if ($VPS_IP -eq "SEU_IP_AQUI") {
  Write-Host "⚠️  Configure VPS_IP no topo do arquivo tunnel-openclaw.ps1" -ForegroundColor Yellow
  exit 1
}

Write-Host ""
Write-Host "╔═══════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║   🔒 OpenClaw SSH Tunnel (Windows)     ║" -ForegroundColor Cyan
Write-Host "╚═══════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host ""
Write-Host "  VPS: $VPS_USER@$VPS_IP`:$VPS_PORT" -ForegroundColor Green
Write-Host "  Tunnel: localhost:$LOCAL_PORT → VPS:$REMOTE_PORT" -ForegroundColor Green
Write-Host ""
Write-Host "  Acesse: http://127.0.0.1:$LOCAL_PORT" -ForegroundColor Cyan
Write-Host "  Pressione Ctrl+C para fechar o tunnel" -ForegroundColor Yellow
Write-Host ""

# Abre o SSH tunnel
ssh -N `
  -L "${LOCAL_PORT}:127.0.0.1:${REMOTE_PORT}" `
  -p $VPS_PORT `
  -o ServerAliveInterval=60 `
  -o ExitOnForwardFailure=yes `
  "${VPS_USER}@${VPS_IP}"
