#!/bin/bash
# update 2026.12.28 15:05JST
# version 0.2.0

# エラー発生時に安全にスクリプトを停止する
set -Eeuo pipefail

# スクリプトとプロジェクトのディレクトリを取得する
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OPENCODE_DIR="${HOME}/.config/opencode"
OPENCODE_CONFIG="${OPENCODE_DIR}/opencode.json"
LANGFUSE_CONFIG="${OPENCODE_DIR}/opencode-langfuse.json"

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
  rustfs_data     -> /data
  rustfs_logs     -> /logs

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

# --info/--show は Docker や OpenSSL がなくても情報を再表示できる
if [[ "$SHOW_INFO" == true ]]; then
  show_summary
  exit 0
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
      LANGFUSE_S3_EVENT_UPLOAD_ENDPOINT: http://rustfs:9000
      LANGFUSE_S3_EVENT_UPLOAD_FORCE_PATH_STYLE: "true"
      REDIS_HOST: redis
      REDIS_PORT: 6379
      REDIS_AUTH: ${REDIS_AUTH}
    depends_on:
      postgres:
        condition: service_healthy
      clickhouse:
        condition: service_healthy
      rustfs:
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
      rustfs:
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
      test: ["CMD", "clickhouse-client", "--query", "SELECT 1"]
      interval: 5s
      timeout: 5s
      retries: 10

  rustfs:
    image: rustfs/rustfs:latest
    restart: unless-stopped
    depends_on:
      rustfs-volume-permission-helper:
        condition: service_completed_successfully
    environment:
      RUSTFS_VOLUMES: /data
      RUSTFS_ADDRESS: 0.0.0.0:9000
      RUSTFS_CONSOLE_ADDRESS: 0.0.0.0:9001
      RUSTFS_CONSOLE_ENABLE: "true"
      RUSTFS_ACCESS_KEY: ${MINIO_ROOT_USER}
      RUSTFS_SECRET_KEY: ${MINIO_ROOT_PASSWORD}
      RUSTFS_OBS_LOGGER_LEVEL: error
      RUSTFS_OBS_LOG_DIRECTORY: /logs
      RUSTFS_BOOTSTRAP_ENDPOINT: http://rustfs:9000
    volumes:
      - rustfs_data:/data
      - rustfs_logs:/logs
      - ./rustfs-bootstrap/buckets.json:/etc/rustfs/bootstrap/buckets.json:ro
    healthcheck:
      test: ["CMD-SHELL", "curl --fail --silent http://localhost:9000/health/ready >/dev/null"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 40s

  rustfs-volume-permission-helper:
    image: alpine:3.24
    network_mode: none
    volumes:
      - rustfs_data:/data
      - rustfs_logs:/logs
    command: >
      sh -ec '
        for dir in /data /logs; do
          if [ "$$(stat -c %u:%g "$$dir")" != "10001:10001" ]; then
            chown -R 10001:10001 "$$dir"
          fi
        done
      '
    restart: "no"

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
  rustfs_data:
  rustfs_logs:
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
show_summary


# --- 更新歴 ---
# [0.0.2] 2026-12-28:
# - 情報再表示: インストール後に接続先やvolume一覧を確認したい要望に対応。
#   --info/--showを追加し、DockerやOpenSSLの有無を検査する前に概要を表示して終了する。
#
# - オブジェクトストレージ: docker.io/minio/minio:latestの取得が
#   「pull access denied / repository does not exist」で失敗。認証の問題ではなく、
#   MinIOの公開イメージを取得できないため、S3互換のrustfs/rustfs:latestへ変更した。
#   Langfuseの接続先と資格情報をRustFS用に設定し、起動時にlangfuseバケットを作成する。
#   RustFSの実行ユーザー(10001:10001)がvolumeへ書き込めるよう、権限調整用サービスを追加。
#   既存のminio_dataは削除せず、新しいrustfs_data/rustfs_logsを使う。
#
# - ClickHouse起動判定: 文字列形式のwgetヘルスチェックがシェル起動を要求したが、
#   ClickHouseコンテナに/bin/shがなく、OCI runtimeの「stat /bin/sh: no such file or directory」
#   で失敗。その結果clickhouseがunhealthyとなり、Langfuseの依存サービスも起動できなかった。
#   シェルを介さないexec形式のclickhouse-client --query "SELECT 1"に変更し、
#   実行中コンテナでクエリ成功を確認した。
