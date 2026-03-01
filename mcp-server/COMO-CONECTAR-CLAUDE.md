# 🤖 Como Conectar o Claude à sua VPS

Este guia explica como dar acesso direto ao Claude ao seu homelab via MCP Server.

---

## 🏗️ Arquitetura da Conexão

```
[Claude Code / Cowork]
        ↓ HTTP (MCP Protocol)
[VPS MCP Server :7777]
        ↓ Docker SDK / psutil
[Containers & Sistema Linux]
```

---

## 🚀 Passo 1 — Suba o MCP Server na VPS

```bash
# Na VPS, dentro do diretório do homelab:
cd /opt/homelab

# Adicione no .env:
MCP_API_KEY=gere_uma_chave_forte_aqui   # openssl rand -hex 32

# Suba o container:
docker compose -f mcp-server/docker-compose.yml up -d

# Verifique se está rodando:
curl http://localhost:7777/health
```

---

## 🔗 Passo 2A — Conectar via Claude Code (CLI)

Adicione no arquivo `~/.claude.json` (ou `.claude/settings.json`):

```json
{
  "mcpServers": {
    "vps-homelab": {
      "type": "http",
      "url": "http://SEU_IP_VPS:7777/mcp",
      "headers": {
        "Authorization": "Bearer SUA_MCP_API_KEY_AQUI"
      }
    }
  }
}
```

Depois, no terminal:
```bash
claude mcp list          # Deve listar "vps-homelab"
claude                   # Inicia sessão com acesso à VPS
```

---

## 🔗 Passo 2B — Conectar via Claude Cowork (Desktop)

1. Abra o Claude Desktop
2. Acesse **Configurações → Conectores MCP → Adicionar Conector**
3. Preencha:
   - **Nome**: VPS HomeLab
   - **URL**: `http://SEU_IP_VPS:7777/mcp`
   - **Header de Auth**: `Authorization: Bearer SUA_MCP_API_KEY`
4. Clique em **Testar Conexão**
5. ✅ Se aparecer "Conectado", o Claude já tem acesso à sua VPS!

---

## 🧪 Passo 3 — Testando o Acesso

Inicie uma conversa com o Claude e diga:

```
"Verifique o estado da minha VPS e me dê um relatório de saúde completo"
```

O Claude vai automaticamente usar `vps_health_report` e retornar algo como:

```
🟢 VPS HomeLab — Relatório de Saúde
Gerado em: 2026-03-01 14:32:00 BRT

Status Geral: 🟢 SAUDÁVEL

📊 Recursos do Sistema
| CPU   | 12% | 🟢 |
| RAM   | 34% | 🟢 |
| Disco | 45% | 🟢 |

🐳 Containers (8/8 rodando)
| 🟢 traefik    | running | traefik    |
| 🟢 portainer  | running | portainer  |
...
```

---

## 💬 Exemplos de Conversas com o Claude

### Monitoramento
```
"Como está a VPS agora?"
"Tem algum container parado?"
"Qual serviço está consumindo mais memória?"
```

### Diagnóstico
```
"Mostre os últimos logs do Nextcloud"
"O MLflow deu erro hoje?"
"Verifique o uso de disco detalhado"
```

### Deploy e Manutenção
```
"Reinicie o container do Grafana"
"Faça deploy do módulo de monitoramento"
"Atualize todos os serviços para as versões mais recentes"
```

### Insights e Sugestões
```
"Analise as métricas dos últimos dias e me dê sugestões de otimização"
"Quais containers deveria reiniciar para liberar memória?"
"Como está a saúde geral do lab? Tem algum risco?"
```

---

## 🔒 Segurança Importante

### Gere uma API Key forte
```bash
openssl rand -hex 32
# Exemplo: a3f8b2c9d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0
```

### Restrinja o acesso por IP (UFW)
```bash
# Só permite acesso ao MCP da sua máquina local
ufw allow from SEU_IP_RESIDENCIAL to any port 7777
ufw deny 7777  # Bloqueia todo o resto
```

### Quando tiver domínio, use HTTPS
```bash
# O Traefik cuida do SSL automaticamente
# URL será: https://mcp.seudominio.com.br/mcp
```

---

## 🛠️ Ferramentas Disponíveis para o Claude

| Ferramenta | O que faz |
|---|---|
| `vps_get_system_metrics` | CPU, RAM, disco, rede em tempo real |
| `vps_list_containers` | Status de todos os containers |
| `vps_get_container_logs` | Logs de um container específico |
| `vps_health_report` | Relatório completo com alertas |
| `vps_restart_container` | Reinicia um container |
| `vps_deploy_service` | Deploy de um módulo (docker compose up) |
| `vps_pull_and_deploy` | Atualiza imagens + deploy |
| `vps_run_safe_command` | Executa comandos seguros da whitelist |
