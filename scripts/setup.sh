#!/bin/bash
# ============================================================
# SETUP INICIAL VPS HOMELAB — Ubuntu 24.04 LTS
# Execute como root ou com sudo
# Uso: sudo bash setup.sh
# ============================================================

set -euo pipefail
LOG_FILE="/var/log/homelab-setup.log"
exec > >(tee -a "$LOG_FILE") 2>&1

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

log()  { echo -e "${GREEN}[$(date '+%H:%M:%S')] ✅ $1${NC}"; }
warn() { echo -e "${YELLOW}[$(date '+%H:%M:%S')] ⚠️  $1${NC}"; }
err()  { echo -e "${RED}[$(date '+%H:%M:%S')] ❌ $1${NC}"; exit 1; }

echo ""
echo "╔═══════════════════════════════════════╗"
echo "║   🏠 VPS HOMELAB — Setup Inicial       ║"
echo "╚═══════════════════════════════════════╝"
echo ""

# ------ 1. ATUALIZAÇÃO DO SISTEMA ------
log "Atualizando sistema..."
apt update && apt upgrade -y
apt install -y curl wget git vim htop ncdu net-tools ufw fail2ban \
  ca-certificates gnupg software-properties-common jq tree unzip rsync \
  apache2-utils  # Para gerar senhas htpasswd

# ------ 2. TIMEZONE BRASIL ------
log "Configurando timezone para São Paulo..."
timedatectl set-timezone America/Sao_Paulo

# ------ 3. USUÁRIO DE DEPLOY ------
log "Criando usuário 'deploy'..."
if ! id "deploy" &>/dev/null; then
  useradd -m -s /bin/bash -G sudo,docker deploy 2>/dev/null || true
  echo "deploy ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/deploy
  chmod 440 /etc/sudoers.d/deploy
  mkdir -p /home/deploy/.ssh
  chmod 700 /home/deploy/.ssh
  log "Usuário 'deploy' criado. IMPORTANTE: configure as chaves SSH!"
else
  warn "Usuário 'deploy' já existe, pulando..."
fi

# ------ 4. HARDENING SSH ------
log "Aplicando hardening no SSH..."
SSH_CONFIG="/etc/ssh/sshd_config"
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin no/' "$SSH_CONFIG"
sed -i 's/^#*X11Forwarding.*/X11Forwarding no/' "$SSH_CONFIG"
# Desabilitando autenticação por senha (ATENÇÃO: configure chave SSH antes!)
# sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication no/' "$SSH_CONFIG"
warn "SSH: autenticação por senha MANTIDA. Configure chave SSH primeiro, depois desative!"
systemctl restart sshd

# ------ 5. FIREWALL (UFW) ------
log "Configurando firewall UFW..."
ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp    comment 'SSH'
ufw allow 80/tcp    comment 'HTTP'
ufw allow 443/tcp   comment 'HTTPS'
ufw allow 9000/tcp  comment 'Portainer HTTP'
ufw allow 9443/tcp  comment 'Portainer HTTPS'
ufw allow 3000/tcp  comment 'Grafana'
ufw allow 8080/tcp  comment 'Traefik Dashboard'
ufw allow 8888/tcp  comment 'Jupyter'
ufw allow 5000/tcp  comment 'MLflow'
ufw allow 8083/tcp  comment 'Nextcloud'
ufw --force enable
log "Firewall configurado!"

# ------ 6. FAIL2BAN ------
log "Configurando Fail2Ban (proteção contra brute force)..."
cat > /etc/fail2ban/jail.local << 'EOF'
[DEFAULT]
bantime  = 3600
findtime = 600
maxretry = 5
backend  = systemd

[sshd]
enabled  = true
port     = ssh
maxretry = 3

[nginx-http-auth]
enabled  = true
EOF
systemctl enable --now fail2ban
log "Fail2Ban ativo!"

# ------ 7. SWAP ------
log "Configurando swap..."
if [ ! -f /swapfile ]; then
  RAM_MB=$(free -m | awk '/^Mem:/{print $2}')
  SWAP_SIZE="${RAM_MB}M"
  [ "$RAM_MB" -gt 4096 ] && SWAP_SIZE="4096M"
  fallocate -l "$SWAP_SIZE" /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
  log "Swap de ${SWAP_SIZE} criado!"
else
  warn "Swap já existe, pulando..."
fi

# ------ 8. DOCKER ------
log "Verificando Docker..."
if ! command -v docker &>/dev/null; then
  log "Instalando Docker..."
  curl -fsSL https://get.docker.com | sh
  usermod -aG docker deploy 2>/dev/null || true
  systemctl enable docker
  log "Docker instalado!"
else
  warn "Docker já instalado: $(docker --version)"
fi

# ------ 9. ESTRUTURA DE DIRETÓRIOS ------
log "Criando estrutura de diretórios do lab..."
mkdir -p /opt/homelab/{services,data/{databases,backups,uploads},scripts,logs}
chmod -R 755 /opt/homelab
chown -R deploy:deploy /opt/homelab 2>/dev/null || true

# ------ 10. ALIASES ÚTEIS ------
log "Configurando aliases do lab..."
cat >> /home/deploy/.bashrc << 'ALIASES'

# === HOMELAB ALIASES ===
alias lab-status='docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"'
alias lab-logs='docker compose logs -f'
alias lab-disk='docker system df -v'
alias lab-clean='docker system prune -f'
alias lab-ip='curl -s ifconfig.me && echo ""'

# Navegar pelos serviços
alias go-core='cd /opt/homelab/core'
alias go-monitoring='cd /opt/homelab/monitoring'
alias go-nextcloud='cd /opt/homelab/nextcloud'
alias go-mlops='cd /opt/homelab/mlops'
ALIASES

# ------ 11. SERVIÇO SYSTEMD ------
log "Criando serviço systemd para auto-inicialização..."
cat > /etc/systemd/system/homelab.service << 'EOF'
[Unit]
Description=HomeLab Docker Services
After=docker.service network-online.target
Requires=docker.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/homelab
ExecStart=/opt/homelab/scripts/start-all.sh
ExecStop=/opt/homelab/scripts/stop-all.sh
User=deploy

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable homelab.service

echo ""
echo "╔═══════════════════════════════════════╗"
echo "║   ✅ Setup concluído com sucesso!      ║"
echo "╚═══════════════════════════════════════╝"
echo ""
echo "📋 PRÓXIMOS PASSOS:"
echo "  1. cp .env.example .env && vim .env   # Configure suas senhas"
echo "  2. bash scripts/start-all.sh          # Inicie todos os serviços"
echo "  3. Acesse http://$(curl -s ifconfig.me 2>/dev/null || echo 'SEU_IP'):9000 (Portainer)"
echo ""
