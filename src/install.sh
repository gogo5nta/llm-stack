#!/bin/bash
# update 2027.01.02 21:00JST
# version 0.2.6

# エラー発生時に安全にスクリプトを停止する
set -Eeuo pipefail

# スクリプトとプロジェクトのディレクトリを取得する
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OPENCODE_DIR="${HOME}/.config/opencode"
OPENCODE_CONFIG="${OPENCODE_DIR}/opencode.json"
LANGFUSE_CONFIG="${OPENCODE_DIR}/opencode-langfuse.json"
LITELLM_CONFIG="${PROJECT_DIR}/litellm_config.yml"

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
  Open WebUI:  http://localhost:8081
  Ollama API:  http://localhost:11434
  Litellm:     http://localhost:4000

Persistent data directories (host -> container):
  ./ollama_data     -> /root/.ollama
  ./open_webui_data -> /app/backend/data
  ./postgres_data   -> /var/lib/postgresql/data (database files in pgdata/)
  ./clickhouse_data -> /var/lib/clickhouse
  ./clickhouse_logs -> /var/log/clickhouse-server
  ./rustfs_data     -> /data
  ./rustfs_logs     -> /logs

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
LITELLM_CONFIG="${PROJECT_DIR}/litellm_config.yml"

# 環境変数ファイルがない場合、または--force指定時にランダムシークレットを生成する
if [[ ! -f "$ENV_FILE" || "$FORCE" == true ]]; then
  cat >"$ENV_FILE" <<EOF
# ==========================================
# PostgreSQL
# ==========================================
POSTGRES_USER=postgres
POSTGRES_PASSWORD=$(random_hex 24)
POSTGRES_DB=langfuse

# ==========================================
# ClickHouse
# ==========================================
CLICKHOUSE_USER=clickhouse
CLICKHOUSE_PASSWORD=$(random_hex 24)

# ==========================================
# Redis
# ==========================================
REDIS_AUTH=$(random_hex 24)

# ==========================================
# MinIO (S3 compatible storage)
# ==========================================
MINIO_ROOT_USER=minio
MINIO_ROOT_PASSWORD=$(random_hex 24)

# ==========================================
# Langfuse authentication and encryption
# ==========================================
NEXTAUTH_SECRET=$(random_hex 32)
SALT=$(random_hex 32)
ENCRYPTION_KEY=$(random_hex 32)

# ==========================================
# Langfuse API Keys for LiteLLM Proxy
# ==========================================
LANGFUSE_PUBLIC_KEY=${PUBLIC_KEY}
LANGFUSE_SECRET_KEY=${SECRET_KEY}
LANGFUSE_HOST="http://langfuse-web:3000"

# ==========================================
# LiteLLM Proxy authentication
# Replace with a unique secret, for example: sk-<output of openssl rand -hex 32>
# ==========================================
EOF
  echo "Created ${ENV_FILE}"
else
  echo "Kept existing ${ENV_FILE}"
fi

# LiteLLM Proxy always requires an authentication key; preserve an existing non-empty key
if ! grep -q '^LITELLM_MASTER_KEY=.' "$ENV_FILE"; then
  if grep -q '^LITELLM_MASTER_KEY=' "$ENV_FILE"; then
    sed -i "s|^LITELLM_MASTER_KEY=.*|LITELLM_MASTER_KEY=sk-$(random_hex 32)|" "$ENV_FILE"
  else
    printf '\nLITELLM_MASTER_KEY=sk-%s\n' "$(random_hex 32)" >>"$ENV_FILE"
  fi
  echo "Generated LITELLM_MASTER_KEY in ${ENV_FILE}"
fi

# APIキー指定時は既存の.envもLiteLLM用設定へ反映する
if [[ -n "$PUBLIC_KEY" && -n "$SECRET_KEY" ]]; then
  sed -i \
    -e "s|^LANGFUSE_PUBLIC_KEY=.*|LANGFUSE_PUBLIC_KEY=${PUBLIC_KEY}|" \
    -e "s|^LANGFUSE_SECRET_KEY=.*|LANGFUSE_SECRET_KEY=${SECRET_KEY}|" \
    "$ENV_FILE"
fi
grep -Fq 'LANGFUSE_HOST=' "$ENV_FILE" \
  || printf '\nLANGFUSE_HOST="http://langfuse-web:3000"\n' >>"$ENV_FILE"

# Composeファイルがない場合、または--force指定時に構成を生成する
if [[ ! -f "$COMPOSE_FILE" || "$FORCE" == true ]]; then
  COMPOSE_TEMPLATE="${PROJECT_DIR}/src/temp.docker-compose.yml"
  [[ -f "$COMPOSE_TEMPLATE" ]] || {
    echo "Error: Compose template not found: ${COMPOSE_TEMPLATE}" >&2
    exit 1
  }
  if [[ "$COMPOSE_TEMPLATE" != "$COMPOSE_FILE" ]]; then
    cp "$COMPOSE_TEMPLATE" "$COMPOSE_FILE"
  fi
  echo "Created ${COMPOSE_FILE}"
else
  echo "Kept existing ${COMPOSE_FILE}"
fi

# Litellm設定ファイルがない場合、または--force指定時に構成を生成する
if [[ ! -f "$LITELLM_CONFIG" || "$FORCE" == true ]]; then
  LITELLM_TEMPLATE="${PROJECT_DIR}/src/temp.litellm_config.yml"
  [[ -f "$LITELLM_TEMPLATE" ]] || {
    echo "Error: Litellm template not found: ${LITELLM_TEMPLATE}" >&2
    exit 1
  }
  if [[ "$LITELLM_TEMPLATE" != "$LITELLM_CONFIG" ]]; then
    cp "$LITELLM_TEMPLATE" "$LITELLM_CONFIG"
  fi
  sed -i "s|model: ollama_chat/.*|model: ollama_chat/${MODEL}|;" "$LITELLM_CONFIG"
  echo "Created ${LITELLM_CONFIG}"
else
  echo "Kept existing ${LITELLM_CONFIG}"
fi


# PostgreSQLのデータをbind mount内のサブディレクトリーに保存する
if ! grep -Fq 'PGDATA: /var/lib/postgresql/data/pgdata' "$COMPOSE_FILE" \
  && grep -Fq 'POSTGRES_DB: ${POSTGRES_DB}' "$COMPOSE_FILE"; then
  if [[ -f "${PROJECT_DIR}/postgres_data/PG_VERSION" ]]; then
    echo "Error: PostgreSQL data already exists at the old mount path." >&2
    echo "Back up and migrate postgres_data before changing PGDATA." >&2
    exit 1
  fi
  sed -i '/POSTGRES_DB: ${POSTGRES_DB}/a\      PGDATA: /var/lib/postgresql/data/pgdata' "$COMPOSE_FILE"
  echo "Updated PostgreSQL to store its database in the pgdata subdirectory."
fi

# PostgreSQLイメージの匿名Volumeを避け、PGDATAをホスト側のbind mountへ永続化する
if grep -Eq '^[[:space:]]*-[[:space:]]+\./postgres_data:/var/lib/postgresql[[:space:]]*$' "$COMPOSE_FILE"; then
  if [[ ! -f "${PROJECT_DIR}/postgres_data/pgdata/PG_VERSION" ]]; then
    echo "Error: PostgreSQL data has not been migrated to postgres_data/pgdata." >&2
    echo "Follow the one-time migration steps in README.md before restarting services." >&2
    exit 1
  fi
  sed -i 's|^\([[:space:]]*-[[:space:]]*\./postgres_data:/var/lib/postgresql\)[[:space:]]*$|\1/data|' "$COMPOSE_FILE"
  echo "Updated PostgreSQL bind mount to persist PGDATA on the host."
fi

# Docker Composeのbind mount先となるデータ用フォルダーを作成する
DATA_DIRECTORIES=(
  ollama_data
  open_webui_data
  postgres_data
  clickhouse_data
  clickhouse_logs
  rustfs_data
  rustfs_logs
)

echo "Creating persistent data directories..."
for directory in "${DATA_DIRECTORIES[@]}"; do
  mkdir -p "${PROJECT_DIR}/${directory}"
  echo "Created or reused ${PROJECT_DIR}/${directory}"
done

# PostgreSQLのDB本体だけをコンテナユーザーに所有させ、リポジトリのマウントルートは変更しない
mkdir -p "${PROJECT_DIR}/postgres_data/pgdata"

# ClickHouseのコンテナユーザーにデータディレクトリーを所有させる
if command -v sudo >/dev/null 2>&1; then
  sudo chown 999:999 "${PROJECT_DIR}/postgres_data/pgdata"
  sudo chown 101:101 "${PROJECT_DIR}/clickhouse_data" "${PROJECT_DIR}/clickhouse_logs"
else
  echo "Error: sudo is required to set database directory ownership." >&2
  exit 1
fi

# Docker Composeで全サービスをバックグラウンド起動する
echo "Starting Docker Compose services..."
if ! docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" up -d; then
  echo "Error: Docker Compose failed to start services. Recent PostgreSQL logs:" >&2
  if ! docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" logs --no-color --tail=100 postgres >&2; then
    echo "Error: Could not retrieve PostgreSQL logs." >&2
  fi
  echo "Recent ClickHouse logs:" >&2
  if ! docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" logs --no-color --tail=100 clickhouse >&2; then
    echo "Error: Could not retrieve ClickHouse logs." >&2
  fi
  exit 1
fi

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
#
# [0.2.4] 2026-12-30:
# - PostgreSQL初期化: initdbがbind mount直下の隠しファイルを理由に初期化できないため、
#   PGDATAをdata/pgdataに分離。既存の旧パス直下にPG_VERSIONがある場合は、
#   データを誤って初期化しないよう移行案内を表示して停止する。
#
# - Git権限: Composeはpostgres_dataのNamed Volumeを使用しているため、
#   リポジトリー内の同名ディレクトリーをPostgreSQLのUIDにchownする処理を削除。
#   Gitのブランチ切り替え時に「cannot stat ... 許可がありません」となる問題を防ぐ。
#
# [0.2.5] 2027-01-02:
# - LiteLLM連携: VS Code Copilot ChatのAgentモードからOllamaへ接続する
#   litellmサービスとlitellm_config.ymlをComposeへ追加した。
# - LiteLLM設定生成: インストーラーがlitellm_config.ymlを生成し、
#   --modelで指定したOllamaモデルをollama_chatプレフィックス付きで設定する。
# - Langfuse連携: --public-keyと--secret-keyを.envへ反映し、
#   Docker内部のLangfuseホスト情報とともにLiteLLMコンテナへ渡す。
#
# [0.2.6] 2027-01-02:
# - LiteLLM認証: LiteLLM Proxyの必須認証キーを.envへ設定し、
#   新規生成時はLITELLM_MASTER_KEYを自動生成するようにした。
# - 認証キー保持: 既存の.envに有効なLITELLM_MASTER_KEYがある場合は
#   上書きせず、空または未設定の場合のみ新しいキーを生成する。
# - 接続先表示: インストール完了メッセージにLiteLLMのエンドポイント
#   http://localhost:4000を追加した。
