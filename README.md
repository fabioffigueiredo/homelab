# 🏠 VPS HomeLab — Fabio Figueiredo

> Infraestrutura completa para homelab, hosting e laboratório MLOps em VPS Contabo (Ubuntu Server 24.04 LTS + Docker)

[![Docker](https://img.shields.io/badge/Docker-20.10+-blue?logo=docker)](https://docs.docker.com/)
[![Traefik](https://img.shields.io/badge/Traefik-v3-brightgreen?logo=traefikproxy)](https://traefik.io/)
[![MLflow](https://img.shields.io/badge/MLflow-2.x-orange?logo=mlflow)](https://mlflow.org/)
[![Nextcloud](https://img.shields.io/badge/Nextcloud-28-blue?logo=nextcloud)](https://nextcloud.com/)

---

## 📐 Arquitetura

```
Internet
    │
    ▼
 Traefik v3  (80 / 443)
    │
    ├── Portainer      → :9000 / :9443
    ├── Grafana        → :3000
    ├── Nextcloud      → :8083
    ├── MLflow         → :5000
    ├── JupyterLab     → :8888
    └── MCP Server     → :7777
         │
         └── Claude (acesso direto à VPS via MCP)

OpenClaw → instalado nativamente (npm) + systemd
         → acesso via SSH tunnel :18789
```

---

## 📦 Serviços

| Serviço         | Porta  | Descrição                            |
|-----------------|--------|--------------------------------------|
| Traefik         | 80/443 | Reverse proxy + SSL (Let's Encrypt)  |
| Portainer       | 9000   | Gerenciamento de containers          |
| Grafana         | 3000   | Dashboards de monitoramento          |
| Prometheus      | 9090   | Coleta de métricas                   |
| Node Exporter   | 9100   | Métricas do host                     |
| cAdvisor        | 8082   | Métricas de containers               |
| Nextcloud       | 8083   | Cloud pessoal                        |
| MLflow          | 5000   | Rastreamento de experimentos ML      |
| JupyterLab      | 8888   | Notebooks interativos                |
| MCP Server      | 7777   | API para acesso do Claude            |
| OpenClaw        | 18789  | AI Assistant (somente via SSH tunnel)|

---

## 🚀 Início Rápido

### 1. Configurar variáveis de ambiente
```bash
cp .env.example .env
nano .env   # preencha com seus valores
```

### 2. Executar setup inicial (uma vez)
```bash
sudo bash scripts/setup.sh
```

### 3. Subir todos os serviços
```bash
bash scripts/start-all.sh
```

---

## 📁 Estrutura do Projeto

```
vps-homelab/
├── .env.example          # Template de variáveis (nunca commitar .env!)
├── .gitignore
├── README.md
│
├── core/
│   └── docker-compose.yml       # Traefik + Portainer + homelab-network
│
├── monitoring/
│   ├── docker-compose.yml       # Prometheus + Grafana + Node Exporter + cAdvisor
│   ├── prometheus.yml
│   └── grafana/provisioning/    # Datasources auto-provisionados
│
├── nextcloud/
│   └── docker-compose.yml       # Nextcloud + MariaDB + Redis
│
├── mlops/
│   └── docker-compose.yml       # MLflow + JupyterLab + PostgreSQL
│
├── mcp-server/
│   ├── server.py                # FastMCP — 8 ferramentas para Claude
│   ├── requirements.txt
│   ├── Dockerfile
│   ├── docker-compose.yml
│   └── COMO-CONECTAR-CLAUDE.md
│
├── openclaw/
│   ├── install-openclaw.sh      # Instalação nativa (Node 22 + systemd)
│   ├── tunnel-openclaw.sh       # SSH tunnel (Linux/macOS)
│   ├── tunnel-openclaw.ps1      # SSH tunnel (Windows)
│   └── GUIA-OPENCLAW.md
│
├── scripts/
│   ├── setup.sh                 # Configuração inicial completa da VPS
│   ├── start-all.sh             # Inicia todos os serviços em ordem
│   ├── stop-all.sh              # Para todos os serviços
│   ├── backup.sh                # Backup automático (cron 2h diário)
│   ├── health-check.sh          # Health check + alertas Telegram
│   └── add-service.sh           # Adiciona novo serviço ao homelab
│
└── guia-homelab.html            # Guia interativo completo
```

---

## 🔐 Segurança

- **Segredos** em `.env` (nunca no Git — coberto pelo `.gitignore`)
- **MCP Server** protegido por API Key (`Authorization: Bearer`)
- **OpenClaw** acessível SOMENTE via SSH tunnel (porta 18789 bloqueada no UFW)
- **Fail2Ban** configurado contra brute force SSH
- **UFW** com apenas as portas necessárias abertas

### Gerar chaves seguras
```bash
# Gerar uma chave de 32 bytes (para MCP_API_KEY, por exemplo)
openssl rand -hex 32

# Ou use o gerador visual: gerador-api-key.html
```

---

## 🤖 Claude + MCP Server

O MCP Server permite que o Claude tenha acesso direto à VPS:

```json
{
  "mcpServers": {
    "vps-homelab": {
      "type": "http",
      "url": "http://SEU_IP:7777/mcp",
      "headers": { "Authorization": "Bearer SUA_MCP_API_KEY" }
    }
  }
}
```

Veja `mcp-server/COMO-CONECTAR-CLAUDE.md` para instruções completas.

---

## 📊 Dashboards Grafana Recomendados

| ID    | Dashboard                          |
|-------|------------------------------------|
| 1860  | Node Exporter Full                 |
| 193   | Docker & System Monitoring         |
| 11074 | Node Exporter for Prometheus       |
| 15120 | Docker Container & Host Metrics    |

---

## 🌐 Domínio & SSL

Quando você tiver um domínio, edite `core/docker-compose.yml` e descomente as linhas:
```yaml
# - "--certificatesresolvers.letsencrypt.acme.email=${ACME_EMAIL}"
# - "--certificatesresolvers.letsencrypt.acme.storage=/letsencrypt/acme.json"
# - "--certificatesresolvers.letsencrypt.acme.tlschallenge=true"
```

E no `.env`:
```env
DOMAIN=seudominio.com
ACME_EMAIL=seu@email.com
```

---

## 📄 Licença

MIT — uso livre para projetos pessoais e educacionais.

---

> Feito com ☕ e muita curiosidade por **Fabio Figueiredo**
> Cientista de Dados @ BB Asset | Pós-Graduando em ML/DL/IA
