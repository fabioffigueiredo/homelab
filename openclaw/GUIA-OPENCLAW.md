# 🦅 OpenClaw na VPS — Guia Completo

## Por que instalar na VPS (e não no PC)?

| Critério | PC Local | VPS ✅ |
|---|---|---|
| Disponibilidade | Só quando PC está ligado | 24/7 sempre ativo |
| Automações agendadas | Interrompem quando PC dorme | Rodam sem parar |
| Segurança | Exposto na sua rede local | Isolado, acessado via SSH |
| Notificações Telegram | Para quando fecha o PC | Chegam sempre |
| Deploy de containers | Precisa de acesso remoto | Acessa Docker direto |

---

## Arquitetura de Segurança

```
SEU PC (local)                    VPS CONTABO
┌─────────────────┐               ┌─────────────────────────┐
│  Browser/Terminal│               │  OpenClaw Gateway       │
│  http://localhost│ ← SSH Tunnel → │  127.0.0.1:18789        │
│  :18789          │               │  (só localhost — NUNCA  │
└─────────────────┘               │   exposto na internet)  │
                                  │                         │
                                  │  systemd daemon         │
                                  │  sempre ativo           │
                                  └─────────────────────────┘
```

**O segredo de segurança:** O OpenClaw escuta APENAS em `127.0.0.1:18789` na VPS.
Você acessa via **SSH Tunnel** — o tráfego vai encriptado pelo SSH e chega como
se fosse localhost. **Nenhuma porta fica aberta na internet.**

---

## Passo a Passo: Instalação na VPS

### 1. Copie o script para a VPS

```bash
# Na sua máquina local, envie o script:
scp openclaw/install-openclaw.sh deploy@SEU_IP:/tmp/

# Ou copie o conteúdo e cole no terminal da VPS
```

### 2. Execute a instalação

```bash
# Na VPS (como root ou sudo):
sudo bash /tmp/install-openclaw.sh
```

O script automaticamente:
- Instala Node.js 22 LTS (se não tiver)
- Instala `openclaw` via npm global
- Bloqueia a porta 18789 no UFW (segurança)
- Cria o serviço systemd

### 3. Configure o OpenClaw (onboarding)

```bash
# Execute como usuário normal (não root):
openclaw onboard --install-daemon
```

Durante o onboarding, você vai:
- Criar seu token de autenticação
- Conectar ao Telegram (opcional mas recomendado)
- Escolher o modelo de IA (Claude, GPT-4, etc.)

### 4. Ative o daemon

```bash
# Inicia e habilita na inicialização do sistema:
sudo systemctl enable --now openclaw

# Verifica se está rodando:
sudo systemctl status openclaw
openclaw status
```

---

## Passo a Passo: Acesso do seu PC

### Linux / macOS

```bash
# Execute o script de tunnel:
bash tunnel-openclaw.sh

# Ou diretamente:
ssh -N -L 18789:127.0.0.1:18789 deploy@SEU_IP
```

### Windows (PowerShell)

```powershell
.\tunnel-openclaw.ps1
```

### Alias permanente (Linux/macOS) — muito útil!

Adicione no `~/.bashrc` ou `~/.zshrc`:

```bash
# Alias para abrir o tunnel do OpenClaw com um comando só
alias openclaw-tunnel='ssh -N -L 18789:127.0.0.1:18789 deploy@SEU_IP &'
alias openclaw-open='openclaw-tunnel && sleep 2 && open http://127.0.0.1:18789'
```

Depois: `source ~/.bashrc` e use `openclaw-open` para abrir tudo de uma vez.

---

## Comandos Úteis (na VPS)

```bash
# Status do daemon
openclaw status
sudo systemctl status openclaw

# Logs em tempo real
journalctl -u openclaw -f

# Reiniciar se travar
sudo systemctl restart openclaw

# Diagnóstico completo
openclaw doctor

# Ver token de autenticação
openclaw config get token

# Verificar versão
openclaw --version

# Atualizar para a versão mais recente
npm update -g openclaw
```

---

## Integrando OpenClaw com seu HomeLab

Uma vez instalado, o OpenClaw pode gerenciar os containers Docker da VPS. Configure nas habilidades (skills) do OpenClaw:

```
# No chat do OpenClaw (via Telegram ou dashboard):
"Verificar status dos containers Docker"
"Reiniciar o container grafana"
"Mostrar logs do MLflow"
"Como está a memória da VPS?"
```

Para isso, o usuário que roda o OpenClaw precisa estar no grupo docker:

```bash
sudo usermod -aG docker deploy
# (reinicie a sessão para aplicar)
```

---

## Resolução de Problemas

### Tunnel fecha sozinho
```bash
# Adicione keepalive mais agressivo:
ssh -N -L 18789:127.0.0.1:18789 \
  -o ServerAliveInterval=30 \
  -o ServerAliveCountMax=6 \
  deploy@SEU_IP
```

### OpenClaw não inicia
```bash
openclaw doctor       # Diagnóstico automático
journalctl -u openclaw --no-pager -n 50   # Ver erros
```

### Porta já em uso localmente
```bash
# Mata o processo usando a porta:
kill $(lsof -ti:18789)
# Depois tenta o tunnel de novo
```
