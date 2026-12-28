#!/bin/bash

# エラー発生時に安全にスクリプトを停止する
set -Eeuo pipefail

# スクリプトとプロジェクトのディレクトリを取得する
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# デフォルト設定とコマンドライン引数を保持する
MODEL="qwen3.5"
PUBLIC_KEY=""
SECRET_KEY=""
FORCE=false
SHOW_INFO=false

# ヘルプメッセージを表示する
usage() {
  cat <<EOF
Usage: bash ./install.sh [options]

Options:
  --model <name>          Ollama model to pull (default: qwen3.5)
  --public-key <key>      Langfuse public key
  --secret-key <key>      Langfuse secret key
  --force                 Overwrite generated .env and OpenCode config files
  --info, --show          Display installation endpoints and volume information
  -h, --help              Show this help
EOF
}

# 完了メッセージと次の操作（選択範囲）を表示する
show_summary() {
  cat <<EOF

Installation complete.

Open:
  Langfuse:    http://localhost:3000
  Open WebUI:  http://localhost:8080
  Ollama API:  http://localhost:11434

Docker volumes:
  ollama_data     -> /root/.ollama
  open_webui_data -> /app/backend/data
  postgres_data   -> /var/lib/postgresql/data
  clickhouse_data -> /var/lib/clickhouse
  clickhouse_logs -> /var/log/clickhouse-server
  minio_data      -> /data/minio

Next:
  1. Create the Langfuse account and project.
  2. Issue public and secret API keys.
  3. Add the keys to Open WebUI > Functions using host http://langfuse-web:3000.
  4. For OpenCode, rerun with --public-key and --secret-key, or edit:
     ${LANGFUSE_CONFIG}
EOF
}

# コマンドライン引数を解析する
while (($#)); do
  case "$1" in
    --model)
      # 取得するOllamaモデル名を設定する
      MODEL="${2:-}"
      [[ -n "$MODEL" ]] || { echo "Error: --model requires a value" >&2; exit 2; }
      shift 2
      ;;
    --public-key)
      # Langfuseの公開キーを設定する
      PUBLIC_KEY="${2:-}"
      [[ -n "$PUBLIC_KEY" ]] || { echo "Error: --public-key requires a value" >&2; exit 2; }
      shift 2
      ;;
    --secret-key)
      # Langfuseのシークレットキーを設定する
      SECRET_KEY="${2:-}"
      [[ -n "$SECRET_KEY" ]] || { echo "Error: --secret-key requires a value" >&2; exit 2; }
      shift 2
      ;;
    --force)
      # 既存の生成済みファイルも上書きする
      FORCE=true
      shift
      ;;
    --info|--show)
      # 選択範囲やエンドポイント情報を再表示する
      SHOW_INFO=true
      shift
      ;;
    -h|--help)
      # ヘルプを表示して終了する
      usage
      exit 0
      ;;
    *)
      # 不明な引数をエラーとして扱う
      echo "Error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

# Langfuseキーは公開キーとシークレットキーを対で指定する
if [[ -n "$PUBLIC_KEY" || -n "$SECRET_KEY" ]]; then
  if [[ -z "$PUBLIC_KEY" || -z "$SECRET_KEY" ]]; then
    echo "Error: --public-key and --secret-key must be specified together" >&2
    exit 2
  fi
fi

# Dockerが利用可能か確認する
command -v docker >/dev/null 2>&1 || {
  echo "Error: Docker is not installed or is not in PATH." >&2
  exit 1
}

# Docker Compose v2が利用可能か確認する
docker compose version >/dev/null 2>&1 || {
  echo "Error: Docker Compose v2 is not available (required: docker compose)." >&2
  exit 1
}

# シークレット生成に必要なopensslを確認する
command -v openssl >/dev/null 2>&1 || {
  echo "Error: openssl is required to generate secrets." >&2
  exit 1
}

# 指定バイト数のランダムな16進文字列を生成する
random_hex() {
  openssl rand -hex "$1"
}

# 生成対象ファイルのパスを設定する
ENV_FILE="${PROJECT_DIR}/.env"
COMPOSE_FILE="${PROJECT_DIR}/docker-compose.yml"

# 環境変数ファイルがない場合、または--force指定時にランダムシークレットを生成する
if [[ ! -f "$ENV_FILE" || "$FORCE" == true ]]; then
  cat >"$ENV_FILE" <<EOF
# PostgreSQL
POSTGRES_USER=postgres
POSTGRES_PASSWORD=$(random_hex 24)
POSTGRES_DB=langfuse

# ClickHouse
CLICKHOUSE_USER=clickhouse
CLICKHOUSE_PASSWORD=$(random_hex 24)

# Redis
REDIS_AUTH=$(random_hex 24)

# MinIO (S3 compatible storage)
MINIO_ROOT_USER=minio
MINIO_ROOT_PASSWORD=$(random_hex 24)

# Langfuse authentication and encryption
NEXTAUTH_SECRET=$(random_hex 32)
SALT=$(random_hex 32)
ENCRYPTION_KEY=$(random_hex 32)
EOF
  echo "Created ${ENV_FILE}"
else
  echo "Kept existing ${ENV_FILE}"
fi

# Composeファイルがない場合、または--force指定時に構成を生成する
if [[ ! -f "$COMPOSE_FILE" || "$FORCE" == true ]]; then
  cat >"$COMPOSE_FILE" <<'EOF'
services:
  ollama:
    image: ollama/ollama:latest
    container_name: ollama
    restart: unless-stopped
    ports:
      - "11434:11434"
    volumes:
      - ollama_data:/root/.ollama
    # NVIDIA GPU を使う場合は deploy セクションのコメントを解除してください
    # deploy:
    #   resources:
    #     reservations:
    #       devices:
    #         - driver: nvidia
    #           count: all
    #           capabilities: [gpu]

  open-webui:
    image: ghcr.io/open-webui/open-webui:main
    container_name: open-webui
    restart: unless-stopped
    ports:
      - "8080:8080"
    environment:
      OLLAMA_BASE_URL: http://ollama:11434
      WEBUI_AUTH: "true"
    volumes:
      - open_webui_data:/app/backend/data
    depends_on:
      - ollama

  langfuse-web:
    image: docker.io/langfuse/langfuse:3
    container_name: langfuse-web
    restart: unless-stopped
    ports:
      - "3000:3000"
    environment: &langfuse-env
      DATABASE_URL: postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@postgres:5432/${POSTGRES_DB}
      NEXTAUTH_URL: http://localhost:3000
      NEXTAUTH_SECRET: ${NEXTAUTH_SECRET}
      SALT: ${SALT}
      ENCRYPTION_KEY: ${ENCRYPTION_KEY}
      TELEMETRY_ENABLED: "false"
      CLICKHOUSE_MIGRATION_URL: clickhouse://clickhouse:9000
      CLICKHOUSE_URL: http://clickhouse:8123
      CLICKHOUSE_USER: ${CLICKHOUSE_USER}
      CLICKHOUSE_PASSWORD: ${CLICKHOUSE_PASSWORD}
      CLICKHOUSE_CLUSTER_ENABLED: "false"
      LANGFUSE_S3_EVENT_UPLOAD_BUCKET: langfuse
      LANGFUSE_S3_EVENT_UPLOAD_REGION: auto
      LANGFUSE_S3_EVENT_UPLOAD_ACCESS_KEY_ID: ${MINIO_ROOT_USER}
      LANGFUSE_S3_EVENT_UPLOAD_SECRET_ACCESS_KEY: ${MINIO_ROOT_PASSWORD}
      LANGFUSE_S3_EVENT_UPLOAD_ENDPOINT: http://minio:9000
      LANGFUSE_S3_EVENT_UPLOAD_FORCE_PATH_STYLE: "true"
      REDIS_HOST: redis
      REDIS_PORT: 6379
      REDIS_AUTH: ${REDIS_AUTH}
    depends_on:
      postgres:
        condition: service_healthy
      clickhouse:
        condition: service_healthy
      minio:
        condition: service_healthy
      redis:
        condition: service_healthy

  langfuse-worker:
    image: docker.io/langfuse/langfuse-worker:3
    container_name: langfuse-worker
    restart: unless-stopped
    environment:
      <<: *langfuse-env
    depends_on:
      postgres:
        condition: service_healthy
      clickhouse:
        condition: service_healthy
      minio:
        condition: service_healthy
      redis:
        condition: service_healthy

  postgres:
    image: docker.io/postgres:17
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER}"]
      interval: 3s
      timeout: 3s
      retries: 10

  clickhouse:
    image: docker.io/clickhouse/clickhouse-server:latest
    restart: unless-stopped
    user: "101:101"
    environment:
      CLICKHOUSE_DB: default
      CLICKHOUSE_USER: ${CLICKHOUSE_USER}
      CLICKHOUSE_PASSWORD: ${CLICKHOUSE_PASSWORD}
    volumes:
      - clickhouse_data:/var/lib/clickhouse
      - clickhouse_logs:/var/log/clickhouse-server
    healthcheck:
      test: wget --no-verbose --tries=1 --spider http://localhost:8123/ping || exit 1
      interval: 5s
      timeout: 5s
      retries: 10

  minio:
    image: docker.io/minio/minio:latest
    restart: unless-stopped
    entrypoint: sh
    command: -c 'mkdir -p /data/langfuse && minio server --address ":9000" --console-address ":9001" /data'
    environment:
      MINIO_ROOT_USER: ${MINIO_ROOT_USER}
      MINIO_ROOT_PASSWORD: ${MINIO_ROOT_PASSWORD}
    volumes:
      - minio_data:/data
    healthcheck:
      test: ["CMD", "mc", "ready", "local"]
      interval: 1s
      timeout: 5s
      retries: 5

  redis:
    image: docker.io/redis:7
    restart: unless-stopped
    command: --requirepass ${REDIS_AUTH}
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 3s
      timeout: 10s
      retries: 10

volumes:
  ollama_data:
  open_webui_data:
  postgres_data:
  clickhouse_data:
  clickhouse_logs:
  minio_data:
EOF
  echo "Created ${COMPOSE_FILE}"
else
  echo "Kept existing ${COMPOSE_FILE}"
fi

# Docker Composeで全サービスをバックグラウンド起動する
echo "Starting Docker Compose services..."
docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" up -d

# Ollamaコンテナの起動を最大60秒待機する
echo "Waiting for Ollama..."
for _ in {1..30}; do
  if docker exec ollama ollama list >/dev/null 2>&1; then
    break
  fi
  sleep 2
done
if ! docker exec ollama ollama list >/dev/null 2>&1; then
  echo "Error: Ollama container did not become ready." >&2
  exit 1
fi

# 指定したOllamaモデルをコンテナ内で取得する
echo "Pulling Ollama model: ${MODEL}"
docker exec ollama ollama pull "$MODEL"

# OpenCode設定ファイルの保存先を設定する
OPENCODE_DIR="${HOME}/.config/opencode"
OPENCODE_CONFIG="${OPENCODE_DIR}/opencode.json"
LANGFUSE_CONFIG="${OPENCODE_DIR}/opencode-langfuse.json"

# OpenCode本体のプロバイダー設定を作成する
if [[ ! -f "$OPENCODE_CONFIG" || "$FORCE" == true ]]; then
  mkdir -p "$OPENCODE_DIR"
  cat >"$OPENCODE_CONFIG" <<EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "plugin": ["@langfuse/opencode-observability-plugin@latest"],
  "provider": {
    "ollama": {
      "npm": "@ai-sdk/openai-compatible",
      "options": {
        "baseURL": "http://localhost:11434/v1"
      },
      "models": {
        "${MODEL}": {
          "name": "${MODEL}"
        }
      }
    }
  }
}
EOF
  echo "Created ${OPENCODE_CONFIG}"
else
  echo "Kept existing ${OPENCODE_CONFIG}"
fi

# Langfuseキー指定時にトレース送信設定を作成する
if [[ -n "$PUBLIC_KEY" && -n "$SECRET_KEY" ]]; then
  if [[ ! -f "$LANGFUSE_CONFIG" || "$FORCE" == true ]]; then
    mkdir -p "$OPENCODE_DIR"
    cat >"$LANGFUSE_CONFIG" <<EOF
{
  "publicKey": "${PUBLIC_KEY}",
  "secretKey": "${SECRET_KEY}",
  "baseUrl": "http://localhost:3000",
  "environment": "opencode-local"
}
EOF
    echo "Created ${LANGFUSE_CONFIG}"
  else
    echo "Kept existing ${LANGFUSE_CONFIG}"
  fi
fi

# 完了メッセージと次の操作を表示する
cat <<EOF

Installation complete.

Open:
  Langfuse:    http://localhost:3000
  Open WebUI:  http://localhost:8080
  Ollama API:  http://localhost:11434

Docker volumes:
  ollama_data     -> /root/.ollama
  open_webui_data -> /app/backend/data
  postgres_data   -> /var/lib/postgresql/data
  clickhouse_data -> /var/lib/clickhouse
  clickhouse_logs -> /var/log/clickhouse-server
  minio_data      -> /data/minio

Next:
  1. Create the Langfuse account and project.
  2. Issue public and secret API keys.
  3. Add the keys to Open WebUI > Functions using host http://langfuse-web:3000.
  4. For OpenCode, rerun with --public-key and --secret-key, or edit:
     ${LANGFUSE_CONFIG}
EOF

