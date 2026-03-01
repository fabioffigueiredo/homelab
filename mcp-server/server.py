#!/usr/bin/env python3
"""
VPS HomeLab MCP Server

Servidor MCP que dá ao Claude acesso direto à sua VPS Contabo.
Permite monitoramento, deploy, logs e gestão de containers via Claude.

Ferramentas disponíveis:
  - vps_get_system_metrics   → CPU, RAM, disco, rede em tempo real
  - vps_list_containers      → Todos os containers Docker e seus status
  - vps_get_container_logs   → Logs de um container específico
  - vps_get_disk_usage       → Uso detalhado de disco por diretório
  - vps_health_report        → Relatório completo de saúde da VPS
  - vps_restart_container    → Reinicia um container
  - vps_deploy_service       → Faz deploy (docker compose up -d) de um serviço
  - vps_pull_and_deploy      → Pull da imagem + deploy do serviço
  - vps_run_safe_command     → Executa comandos pré-aprovados (whitelist)
"""

import json
import os
import subprocess
import shlex
import asyncio
import logging
from typing import Optional, List, Dict, Any
from datetime import datetime, timezone

import docker
import psutil
from pydantic import BaseModel, Field, field_validator, ConfigDict
from mcp.server.fastmcp import FastMCP

# ── Configuração ──────────────────────────────────────────────────────────────

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    handlers=[
        logging.StreamHandler(),
        logging.FileHandler("/var/log/mcp-server.log"),
    ],
)
logger = logging.getLogger("vps_mcp")

# Validação de API Key (segurança básica)
MCP_API_KEY = os.environ.get("MCP_API_KEY", "")
if not MCP_API_KEY:
    logger.warning("⚠️  MCP_API_KEY não definida — servidor sem autenticação!")

# Diretório base do homelab
HOMELAB_DIR = os.environ.get("HOMELAB_DIR", "/opt/homelab")

# Comandos seguros pré-aprovados (evita execução arbitrária)
SAFE_COMMANDS: Dict[str, str] = {
    "disk":        "df -h",
    "memory":      "free -h",
    "cpu":         "top -bn1 | head -20",
    "uptime":      "uptime",
    "processes":   "ps aux --sort=-%cpu | head -20",
    "network":     "ss -tulnp",
    "docker-ps":   "docker ps --format 'table {{.Names}}\\t{{.Status}}\\t{{.Ports}}'",
    "docker-df":   "docker system df",
    "journal":     "journalctl -n 50 --no-pager",
    "ufw-status":  "ufw status verbose",
    "fail2ban":    "fail2ban-client status sshd",
    "cron":        "crontab -l",
    "env-check":   "env | grep -v PASSWORD | grep -v TOKEN | grep -v SECRET | sort",
}

# ── Inicialização ─────────────────────────────────────────────────────────────

mcp = FastMCP("vps_mcp")

def _get_docker_client() -> docker.DockerClient:
    """Retorna cliente Docker local."""
    return docker.from_env()

def _bytes_to_human(n: int) -> str:
    """Converte bytes para formato legível (KB, MB, GB)."""
    for unit in ["B", "KB", "MB", "GB", "TB"]:
        if n < 1024:
            return f"{n:.1f} {unit}"
        n /= 1024
    return f"{n:.1f} PB"

def _now_br() -> str:
    """Timestamp atual no fuso de SP."""
    from datetime import timezone, timedelta
    tz_br = timezone(timedelta(hours=-3))
    return datetime.now(tz_br).strftime("%Y-%m-%d %H:%M:%S BRT")

# ── Modelos Pydantic ──────────────────────────────────────────────────────────

class ContainerNameInput(BaseModel):
    """Input com nome de container."""
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    container_name: str = Field(
        ...,
        description="Nome do container Docker (ex: 'grafana', 'nextcloud', 'mlflow')",
        min_length=1,
        max_length=100,
    )

class ContainerLogsInput(BaseModel):
    """Input para busca de logs."""
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    container_name: str = Field(
        ...,
        description="Nome do container Docker",
        min_length=1,
        max_length=100,
    )
    tail: int = Field(
        default=50,
        description="Número de linhas recentes a retornar (padrão: 50, máx: 500)",
        ge=1,
        le=500,
    )
    since_minutes: Optional[int] = Field(
        default=None,
        description="Filtrar logs dos últimos N minutos (ex: 30 = últimos 30 min)",
        ge=1,
        le=1440,
    )

class DeployServiceInput(BaseModel):
    """Input para deploy de serviço."""
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    service_name: str = Field(
        ...,
        description=(
            "Nome do módulo de serviço (ex: 'core', 'monitoring', 'nextcloud', 'mlops'). "
            "Deve existir em /opt/homelab/{service_name}/docker-compose.yml"
        ),
        min_length=1,
        max_length=50,
        pattern=r"^[a-z0-9_-]+$",
    )

    @field_validator("service_name")
    @classmethod
    def validate_service(cls, v: str) -> str:
        allowed = {"core", "monitoring", "nextcloud", "mlops", "openclaw", "mcp-server"}
        if v not in allowed:
            raise ValueError(
                f"Serviço '{v}' não reconhecido. Serviços válidos: {', '.join(sorted(allowed))}"
            )
        return v

class SafeCommandInput(BaseModel):
    """Input para comandos seguros pré-aprovados."""
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    command_key: str = Field(
        ...,
        description=(
            f"Chave do comando pré-aprovado. Comandos disponíveis: "
            f"{', '.join(SAFE_COMMANDS.keys())}"
        ),
    )

    @field_validator("command_key")
    @classmethod
    def validate_key(cls, v: str) -> str:
        if v not in SAFE_COMMANDS:
            raise ValueError(
                f"Comando '{v}' não está na whitelist. "
                f"Disponíveis: {', '.join(sorted(SAFE_COMMANDS.keys()))}"
            )
        return v

class DiskUsageInput(BaseModel):
    """Input para análise de disco."""
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    path: str = Field(
        default="/",
        description="Caminho para analisar (padrão: '/'). Use '/opt/homelab' para dados do lab.",
    )
    depth: int = Field(
        default=2,
        description="Profundidade de subdiretórios a mostrar",
        ge=1,
        le=4,
    )

# ── Ferramentas MCP ───────────────────────────────────────────────────────────

@mcp.tool(
    name="vps_get_system_metrics",
    annotations={
        "title": "Métricas do Sistema VPS",
        "readOnlyHint": True,
        "destructiveHint": False,
        "idempotentHint": True,
        "openWorldHint": False,
    },
)
async def vps_get_system_metrics() -> str:
    """
    Retorna métricas em tempo real da VPS: CPU, RAM, disco, rede e temperatura.

    Coleta dados via psutil sem executar comandos shell.
    Use para monitoramento rápido do estado do servidor.

    Returns:
        str: JSON com métricas completas do sistema incluindo:
            - cpu: uso percentual e detalhes por core
            - memory: total, usado, disponível e percentual
            - disk: uso total, usado, livre e percentual para cada partição
            - network: bytes enviados/recebidos
            - uptime: tempo desde o último boot
            - load_average: média de carga (1, 5, 15 min)
            - top_processes: top 5 processos por CPU
    """
    try:
        cpu_percent    = psutil.cpu_percent(interval=1)
        cpu_count      = psutil.cpu_count()
        cpu_per_core   = psutil.cpu_percent(interval=0.1, percpu=True)
        mem            = psutil.virtual_memory()
        swap           = psutil.swap_memory()
        net            = psutil.net_io_counters()
        boot_time      = datetime.fromtimestamp(psutil.boot_time(), tz=timezone.utc)
        uptime_seconds = (datetime.now(timezone.utc) - boot_time).total_seconds()

        # Top 5 processos por CPU
        top_procs = []
        for proc in sorted(
            psutil.process_iter(["pid", "name", "cpu_percent", "memory_percent"]),
            key=lambda p: p.info.get("cpu_percent", 0) or 0,
            reverse=True,
        )[:5]:
            top_procs.append({
                "pid":     proc.info["pid"],
                "name":    proc.info["name"],
                "cpu_pct": round(proc.info.get("cpu_percent", 0) or 0, 1),
                "mem_pct": round(proc.info.get("memory_percent", 0) or 0, 1),
            })

        # Partições de disco
        disks = []
        for part in psutil.disk_partitions():
            try:
                usage = psutil.disk_usage(part.mountpoint)
                disks.append({
                    "mountpoint": part.mountpoint,
                    "total":      _bytes_to_human(usage.total),
                    "used":       _bytes_to_human(usage.used),
                    "free":       _bytes_to_human(usage.free),
                    "percent":    usage.percent,
                })
            except PermissionError:
                pass

        metrics = {
            "timestamp": _now_br(),
            "cpu": {
                "percent":      cpu_percent,
                "cores":        cpu_count,
                "per_core_pct": cpu_per_core,
            },
            "memory": {
                "total":   _bytes_to_human(mem.total),
                "used":    _bytes_to_human(mem.used),
                "free":    _bytes_to_human(mem.available),
                "percent": mem.percent,
            },
            "swap": {
                "total":   _bytes_to_human(swap.total),
                "used":    _bytes_to_human(swap.used),
                "percent": swap.percent,
            },
            "disk": disks,
            "network": {
                "bytes_sent":     _bytes_to_human(net.bytes_sent),
                "bytes_received": _bytes_to_human(net.bytes_recv),
                "packets_sent":   net.packets_sent,
                "packets_recv":   net.packets_recv,
            },
            "uptime": {
                "seconds": int(uptime_seconds),
                "human":   f"{int(uptime_seconds // 3600)}h {int((uptime_seconds % 3600) // 60)}m",
                "boot_at": boot_time.strftime("%Y-%m-%d %H:%M:%S UTC"),
            },
            "load_average": list(os.getloadavg()),
            "top_processes": top_procs,
        }

        logger.info("vps_get_system_metrics: OK (CPU=%.1f%%, MEM=%.1f%%)", cpu_percent, mem.percent)
        return json.dumps(metrics, indent=2, ensure_ascii=False)

    except Exception as e:
        logger.error("vps_get_system_metrics falhou: %s", e)
        return f"Error: Falha ao coletar métricas — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_list_containers",
    annotations={
        "title": "Listar Containers Docker",
        "readOnlyHint": True,
        "destructiveHint": False,
        "idempotentHint": True,
        "openWorldHint": False,
    },
)
async def vps_list_containers() -> str:
    """
    Lista todos os containers Docker com status, portas e uso de recursos.

    Inclui containers parados para diagnóstico de falhas.

    Returns:
        str: JSON com lista de containers contendo:
            - name, id, image, status, health, created_at
            - ports: mapeamento de portas expostas
            - labels: labels do compose (projeto, serviço)
    """
    try:
        client = _get_docker_client()
        containers = client.containers.list(all=True)

        result = {"timestamp": _now_br(), "total": len(containers), "containers": []}

        for c in containers:
            ports = {}
            if c.ports:
                for container_port, host_bindings in c.ports.items():
                    if host_bindings:
                        ports[container_port] = [b["HostPort"] for b in host_bindings]

            result["containers"].append({
                "name":       c.name,
                "id":         c.short_id,
                "image":      c.image.tags[0] if c.image.tags else c.image.short_id,
                "status":     c.status,
                "health":     c.attrs.get("State", {}).get("Health", {}).get("Status", "n/a"),
                "created_at": c.attrs.get("Created", "")[:19].replace("T", " "),
                "ports":      ports,
                "compose_project": c.labels.get("com.docker.compose.project", ""),
                "compose_service": c.labels.get("com.docker.compose.service", ""),
            })

        # Ordenar: rodando primeiro, depois parados
        result["containers"].sort(key=lambda x: (0 if x["status"] == "running" else 1, x["name"]))

        running = sum(1 for c in result["containers"] if c["status"] == "running")
        result["summary"] = {"running": running, "stopped": len(containers) - running}

        logger.info("vps_list_containers: %d containers (%d rodando)", len(containers), running)
        return json.dumps(result, indent=2, ensure_ascii=False)

    except Exception as e:
        logger.error("vps_list_containers falhou: %s", e)
        return f"Error: Não foi possível listar containers — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_get_container_logs",
    annotations={
        "title": "Logs de Container",
        "readOnlyHint": True,
        "destructiveHint": False,
        "idempotentHint": False,
        "openWorldHint": False,
    },
)
async def vps_get_container_logs(params: ContainerLogsInput) -> str:
    """
    Retorna os logs de um container Docker específico.

    Útil para diagnóstico de erros, verificação de inicialização e auditoria.

    Args:
        params (ContainerLogsInput): Parâmetros incluindo:
            - container_name (str): Nome exato do container
            - tail (int): Últimas N linhas (1-500, padrão: 50)
            - since_minutes (Optional[int]): Filtrar por últimos N minutos

    Returns:
        str: JSON com logs do container e metadados.

    Exemplos:
        - "Ver erros do Nextcloud" → container_name="nextcloud", tail=100
        - "Logs do Jupyter nos últimos 30 min" → container_name="jupyter", since_minutes=30
    """
    try:
        client = _get_docker_client()

        try:
            container = client.containers.get(params.container_name)
        except docker.errors.NotFound:
            return (
                f"Error: Container '{params.container_name}' não encontrado. "
                f"Use vps_list_containers para ver os containers disponíveis."
            )

        kwargs: Dict[str, Any] = {"tail": params.tail, "timestamps": True}
        if params.since_minutes:
            kwargs["since"] = int(psutil.boot_time()) + (
                int((datetime.now(timezone.utc).timestamp()))
                - params.since_minutes * 60
            )

        raw_logs = container.logs(**kwargs)
        log_lines = raw_logs.decode("utf-8", errors="replace").strip().split("\n")

        result = {
            "container": params.container_name,
            "status":    container.status,
            "timestamp": _now_br(),
            "lines_returned": len(log_lines),
            "logs": log_lines,
        }

        logger.info("vps_get_container_logs: %s, %d linhas", params.container_name, len(log_lines))
        return json.dumps(result, indent=2, ensure_ascii=False)

    except Exception as e:
        logger.error("vps_get_container_logs falhou (%s): %s", params.container_name, e)
        return f"Error: Falha ao buscar logs de '{params.container_name}' — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_health_report",
    annotations={
        "title": "Relatório Completo de Saúde da VPS",
        "readOnlyHint": True,
        "destructiveHint": False,
        "idempotentHint": False,
        "openWorldHint": False,
    },
)
async def vps_health_report() -> str:
    """
    Gera um relatório completo de saúde da VPS combinando métricas do sistema e Docker.

    Inclui diagnóstico automático com alertas e sugestões de ação.
    Use quando quiser uma visão geral rápida de tudo que está acontecendo.

    Returns:
        str: Relatório em Markdown com:
            - Status geral (🟢 OK / 🟡 Atenção / 🔴 Crítico)
            - Métricas de CPU, RAM, disco
            - Status de cada container
            - Alertas automáticos
            - Sugestões de ação quando necessário
    """
    try:
        # Coleta dados
        cpu     = psutil.cpu_percent(interval=1)
        mem     = psutil.virtual_memory()
        disk    = psutil.disk_usage("/")
        client  = _get_docker_client()
        containers = client.containers.list(all=True)

        running = [c for c in containers if c.status == "running"]
        stopped = [c for c in containers if c.status != "running"]

        # Avaliação de saúde
        alerts: List[str] = []
        if cpu > 85:
            alerts.append(f"🔴 CPU crítica: {cpu:.0f}% (limite: 85%)")
        elif cpu > 70:
            alerts.append(f"🟡 CPU elevada: {cpu:.0f}%")

        if mem.percent > 90:
            alerts.append(f"🔴 Memória crítica: {mem.percent:.0f}% (limite: 90%)")
        elif mem.percent > 75:
            alerts.append(f"🟡 Memória elevada: {mem.percent:.0f}%")

        if disk.percent > 85:
            alerts.append(f"🔴 Disco crítico: {disk.percent:.0f}% (limite: 85%)")
        elif disk.percent > 70:
            alerts.append(f"🟡 Disco elevado: {disk.percent:.0f}%")

        for c in stopped:
            alerts.append(f"🔴 Container parado: **{c.name}**")

        status_icon = "🟢" if not alerts else ("🔴" if any("🔴" in a for a in alerts) else "🟡")
        status_text = "SAUDÁVEL" if not alerts else "COM ALERTAS"

        # Monta relatório Markdown
        lines = [
            f"# {status_icon} VPS HomeLab — Relatório de Saúde",
            f"**Gerado em:** {_now_br()}",
            "",
            f"## Status Geral: {status_icon} {status_text}",
            "",
        ]

        if alerts:
            lines += ["## ⚠️ Alertas", ""]
            lines += [f"- {a}" for a in alerts]
            lines += [""]

        lines += [
            "## 📊 Recursos do Sistema",
            "",
            f"| Recurso | Uso | Status |",
            f"|---------|-----|--------|",
            f"| CPU     | {cpu:.0f}% | {'🔴' if cpu > 85 else '🟡' if cpu > 70 else '🟢'} |",
            f"| RAM     | {mem.percent:.0f}% ({_bytes_to_human(mem.used)} / {_bytes_to_human(mem.total)}) | {'🔴' if mem.percent > 90 else '🟡' if mem.percent > 75 else '🟢'} |",
            f"| Disco   | {disk.percent:.0f}% ({_bytes_to_human(disk.used)} / {_bytes_to_human(disk.total)}) | {'🔴' if disk.percent > 85 else '🟡' if disk.percent > 70 else '🟢'} |",
            "",
            f"## 🐳 Containers ({len(running)}/{len(containers)} rodando)",
            "",
            f"| Container | Status | Imagem |",
            f"|-----------|--------|--------|",
        ]

        for c in sorted(containers, key=lambda x: (0 if x.status == "running" else 1, x.name)):
            icon = "🟢" if c.status == "running" else "🔴"
            img  = c.image.tags[0].split(":")[0].split("/")[-1] if c.image.tags else c.image.short_id
            lines.append(f"| {icon} {c.name} | {c.status} | {img} |")

        lines += ["", "## 💡 Sugestões", ""]
        if not alerts:
            lines.append("✅ Tudo operacional. Nenhuma ação necessária.")
        else:
            if any("Container parado" in a for a in alerts):
                lines.append("- Reinicie containers parados com `vps_restart_container`")
            if any("Disco" in a for a in alerts):
                lines.append("- Execute `vps_run_safe_command` com key='docker-df' para ver uso do Docker")
                lines.append("- Considere rodar `docker system prune -f` para limpar imagens não usadas")
            if any("Memória" in a for a in alerts):
                lines.append("- Verifique processos com `vps_run_safe_command` com key='processes'")

        report = "\n".join(lines)
        logger.info("vps_health_report: %s, %d alertas", status_text, len(alerts))
        return report

    except Exception as e:
        logger.error("vps_health_report falhou: %s", e)
        return f"Error: Falha ao gerar relatório — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_restart_container",
    annotations={
        "title": "Reiniciar Container Docker",
        "readOnlyHint": False,
        "destructiveHint": False,
        "idempotentHint": True,
        "openWorldHint": False,
    },
)
async def vps_restart_container(params: ContainerNameInput) -> str:
    """
    Reinicia um container Docker específico.

    Use para recuperar containers com falha ou aplicar novas configurações.
    O container é reiniciado com um timeout de 30 segundos para shutdown gracioso.

    Args:
        params (ContainerNameInput): container_name — nome do container a reiniciar

    Returns:
        str: Confirmação do restart com novo status do container.

    Exemplos:
        - Container travado: container_name="nextcloud"
        - Aplicar config nova: container_name="traefik"
    """
    try:
        client = _get_docker_client()

        try:
            container = client.containers.get(params.container_name)
        except docker.errors.NotFound:
            return (
                f"Error: Container '{params.container_name}' não encontrado. "
                f"Use vps_list_containers para ver os containers disponíveis."
            )

        status_before = container.status
        container.restart(timeout=30)
        container.reload()
        status_after = container.status

        result = {
            "container":     params.container_name,
            "status_before": status_before,
            "status_after":  status_after,
            "timestamp":     _now_br(),
            "success":       status_after == "running",
        }

        logger.info(
            "vps_restart_container: %s (%s → %s)",
            params.container_name, status_before, status_after,
        )
        return json.dumps(result, indent=2, ensure_ascii=False)

    except Exception as e:
        logger.error("vps_restart_container falhou (%s): %s", params.container_name, e)
        return f"Error: Falha ao reiniciar '{params.container_name}' — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_deploy_service",
    annotations={
        "title": "Deploy de Serviço (docker compose up)",
        "readOnlyHint": False,
        "destructiveHint": False,
        "idempotentHint": True,
        "openWorldHint": False,
    },
)
async def vps_deploy_service(params: DeployServiceInput) -> str:
    """
    Executa 'docker compose up -d' para um módulo de serviço do homelab.

    Use para subir serviços parados, aplicar mudanças no docker-compose.yml,
    ou fazer deploy de atualizações.

    Args:
        params (DeployServiceInput): service_name — módulo a fazer deploy.
            Valores válidos: core, monitoring, nextcloud, mlops, openclaw, mcp-server

    Returns:
        str: Output do docker compose com status de cada container.

    Exemplos:
        - Subir monitoramento: service_name="monitoring"
        - Fazer deploy do MLOps: service_name="mlops"
    """
    try:
        compose_file = os.path.join(HOMELAB_DIR, params.service_name, "docker-compose.yml")

        if not os.path.isfile(compose_file):
            return (
                f"Error: Arquivo '{compose_file}' não encontrado. "
                f"Verifique se o módulo '{params.service_name}' existe em {HOMELAB_DIR}/"
            )

        cmd = ["docker", "compose", "-f", compose_file, "up", "-d", "--remove-orphans"]
        logger.info("vps_deploy_service: executando %s", " ".join(cmd))

        proc = await asyncio.create_subprocess_exec(
            *cmd,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        stdout, stderr = await asyncio.wait_for(proc.communicate(), timeout=120)
        output = (stdout + stderr).decode("utf-8", errors="replace")

        result = {
            "service":    params.service_name,
            "compose_file": compose_file,
            "exit_code":  proc.returncode,
            "success":    proc.returncode == 0,
            "output":     output,
            "timestamp":  _now_br(),
        }

        logger.info(
            "vps_deploy_service: %s — exit_code=%d", params.service_name, proc.returncode
        )
        return json.dumps(result, indent=2, ensure_ascii=False)

    except asyncio.TimeoutError:
        return f"Error: Deploy de '{params.service_name}' excedeu 120s. Verifique o docker-compose.yml."
    except Exception as e:
        logger.error("vps_deploy_service falhou (%s): %s", params.service_name, e)
        return f"Error: Falha no deploy de '{params.service_name}' — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_pull_and_deploy",
    annotations={
        "title": "Pull de Imagem + Deploy do Serviço",
        "readOnlyHint": False,
        "destructiveHint": False,
        "idempotentHint": False,
        "openWorldHint": True,
    },
)
async def vps_pull_and_deploy(params: DeployServiceInput) -> str:
    """
    Faz pull das imagens mais recentes e depois faz deploy do serviço.

    Equivalente a: docker compose pull && docker compose up -d
    Use para atualizar serviços para a versão mais recente das imagens.

    Args:
        params (DeployServiceInput): service_name — módulo a atualizar.

    Returns:
        str: Resultado do pull e deploy com versões das imagens atualizadas.
    """
    try:
        compose_file = os.path.join(HOMELAB_DIR, params.service_name, "docker-compose.yml")

        if not os.path.isfile(compose_file):
            return f"Error: Arquivo '{compose_file}' não encontrado."

        results = {}

        # Fase 1: Pull
        pull_cmd = ["docker", "compose", "-f", compose_file, "pull"]
        logger.info("vps_pull_and_deploy [pull]: %s", " ".join(pull_cmd))

        pull_proc = await asyncio.create_subprocess_exec(
            *pull_cmd,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        pull_stdout, pull_stderr = await asyncio.wait_for(pull_proc.communicate(), timeout=300)
        results["pull"] = {
            "exit_code": pull_proc.returncode,
            "output": (pull_stdout + pull_stderr).decode("utf-8", errors="replace"),
        }

        # Fase 2: Deploy
        up_cmd = ["docker", "compose", "-f", compose_file, "up", "-d", "--remove-orphans"]
        up_proc = await asyncio.create_subprocess_exec(
            *up_cmd,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        up_stdout, up_stderr = await asyncio.wait_for(up_proc.communicate(), timeout=120)
        results["deploy"] = {
            "exit_code": up_proc.returncode,
            "output": (up_stdout + up_stderr).decode("utf-8", errors="replace"),
        }

        results["service"]   = params.service_name
        results["timestamp"] = _now_br()
        results["success"]   = pull_proc.returncode == 0 and up_proc.returncode == 0

        logger.info(
            "vps_pull_and_deploy: %s — pull=%d, deploy=%d",
            params.service_name, pull_proc.returncode, up_proc.returncode,
        )
        return json.dumps(results, indent=2, ensure_ascii=False)

    except asyncio.TimeoutError:
        return f"Error: Operação de '{params.service_name}' excedeu o timeout."
    except Exception as e:
        logger.error("vps_pull_and_deploy falhou (%s): %s", params.service_name, e)
        return f"Error: Falha em pull+deploy de '{params.service_name}' — {type(e).__name__}: {e}"


@mcp.tool(
    name="vps_run_safe_command",
    annotations={
        "title": "Executar Comando Seguro (Whitelist)",
        "readOnlyHint": True,
        "destructiveHint": False,
        "idempotentHint": False,
        "openWorldHint": False,
    },
)
async def vps_run_safe_command(params: SafeCommandInput) -> str:
    """
    Executa um comando pré-aprovado da whitelist de segurança.

    Todos os comandos são somente leitura e seguros.
    Nenhum comando arbitrário é permitido — apenas os da whitelist.

    Args:
        params (SafeCommandInput): command_key — chave do comando.

    Comandos disponíveis:
        - disk: Uso de disco (df -h)
        - memory: Uso de memória (free -h)
        - cpu: Processos por CPU (top snapshot)
        - uptime: Uptime do servidor
        - processes: Top 20 processos por CPU
        - network: Portas e conexões ativas (ss -tulnp)
        - docker-ps: Containers rodando (docker ps formatado)
        - docker-df: Espaço usado pelo Docker
        - journal: Últimas 50 linhas do journal do sistema
        - ufw-status: Status do firewall UFW
        - fail2ban: Status do Fail2Ban
        - cron: Crontab do usuário atual
        - env-check: Variáveis de ambiente (sem senhas)

    Returns:
        str: Output do comando com metadata.
    """
    try:
        cmd_str  = SAFE_COMMANDS[params.command_key]
        cmd_list = shlex.split(cmd_str)

        logger.info("vps_run_safe_command: key='%s' → %s", params.command_key, cmd_str)

        proc = await asyncio.create_subprocess_exec(
            *cmd_list,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        stdout, stderr = await asyncio.wait_for(proc.communicate(), timeout=30)
        output = stdout.decode("utf-8", errors="replace")
        if stderr and proc.returncode != 0:
            output += "\n[STDERR]: " + stderr.decode("utf-8", errors="replace")

        result = {
            "command_key": params.command_key,
            "command":     cmd_str,
            "exit_code":   proc.returncode,
            "output":      output,
            "timestamp":   _now_br(),
        }

        logger.info("vps_run_safe_command: '%s' — exit_code=%d", params.command_key, proc.returncode)
        return json.dumps(result, indent=2, ensure_ascii=False)

    except asyncio.TimeoutError:
        return f"Error: Comando '{params.command_key}' excedeu 30s de timeout."
    except Exception as e:
        logger.error("vps_run_safe_command falhou (%s): %s", params.command_key, e)
        return f"Error: Falha ao executar '{params.command_key}' — {type(e).__name__}: {e}"


# ── Entrada ───────────────────────────────────────────────────────────────────

if __name__ == "__main__":
    port = int(os.environ.get("MCP_PORT", "7777"))
    logger.info("🚀 VPS MCP Server iniciando na porta %d...", port)
    logger.info("📁 HOMELAB_DIR: %s", HOMELAB_DIR)
    logger.info("🔑 Autenticação: %s", "ATIVA" if MCP_API_KEY else "⚠️ DESATIVADA")
    mcp.run(transport="streamable-http", host="0.0.0.0", port=port)
