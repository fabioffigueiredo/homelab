# ============================================================
# VPS MCP Server — Dockerfile
# Python 3.12 slim + acesso ao Docker socket
# ============================================================

FROM python:3.12-slim AS base

WORKDIR /app

# Dependências do sistema
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    procps \
    && rm -rf /var/lib/apt/lists/*

# Instala dependências Python
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copia o servidor
COPY server.py .

# Cria diretório de logs
RUN mkdir -p /var/log && touch /var/log/mcp-server.log

# Usuário não-root (mas precisa de acesso ao docker socket)
RUN useradd -m -u 1000 mcpuser && \
    chown -R mcpuser:mcpuser /app /var/log/mcp-server.log

USER mcpuser

EXPOSE 7777

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
    CMD curl -sf http://localhost:7777/health || exit 1

CMD ["python", "server.py"]
