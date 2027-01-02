# Docker Compose で Ollama + LiteLLM + Langfuse を起動し、VS Code から参照してログを記録する方法

調査日: 2027-01-02

VS Code（GitHub Copilot Chat / Cline / Continue 等）からローカルの **Ollama** を利用する際、中間に OpenAI 互換の LLM ゲートウェイである **LiteLLM Proxy** を挟み、コールバック機能で **Langfuse** へトレースを送信することで、VS Code 側の複雑なトレース実装なしにプロンプト・応答・トークン消費量・レイテンシを一元記録できます。

---

## 1. 全体アーキテクチャと通信の流れ

```text
[VS Code (Cline / Copilot BYOK / Continue)]
   │
   │  (OpenAI 互換 API: http://localhost:4000/v1)
   ▼
[LiteLLM Proxy (Docker: 4000)] ──(success_callback: ["langfuse"])──> [Langfuse Web (Docker: 3000)]
   │                                                                        │
   │  (api_base: http://ollama:11434)                                       ▼
   ▼                                                               [ClickHouse / Postgres / MinIO / Redis]
[Ollama (Docker: 11434)]
```

- **Ollama**: ローカル LLM の推論エンジン（ポート `11434`）。
- **LiteLLM Proxy**: 複数の LLM プロバイダーを OpenAI 互換 API（ポート `4000`）として統一提供し、API キー（Master Key / Virtual Key）管理や Langfuse への自動ロギングを担当。
- **Langfuse**: LLM 可観測性プラットフォーム（ポート `3000`）。LiteLLM からのコールバックを受け取り、トレース・トークン数・レイテンシを可視化・保存。

---

## 2. Docker Compose と設定ファイルの構成

### 2.1 ディレクトリ構成例

```text
llm-gateway-stack/
├── docker-compose.yml
├── litellm_config.yaml
└── .env
```

### 2.2 `.env` ファイルの例

Langfuse でプロジェクトを作成して発行した API キー（`pk-lf-...` / `sk-lf-...`）と、LiteLLM 用のキーを設定します。

```env
# --- LiteLLM 設定 ---
LITELLM_MASTER_KEY=sk-litellm-master-change-me
LITELLM_SALT_KEY=sk-litellm-salt-change-me
LITELLM_DB_USER=llmproxy
LITELLM_DB_PASSWORD=dbpassword_change_me
LITELLM_DB_NAME=litellm

# --- Langfuse 連携設定（Langfuse Web UI で発行後に記入） ---
LANGFUSE_PUBLIC_KEY=pk-lf-xxxxxxxx
LANGFUSE_SECRET_KEY=sk-lf-xxxxxxxx
# 同一 Docker Compose ネットワーク内から送信するためコンテナ名を指定
LANGFUSE_HOST=http://langfuse-web:3000

# --- Langfuse v3 基盤設定 ---
POSTGRES_USER=postgres
POSTGRES_PASSWORD=postgres_change_me
POSTGRES_DB=langfuse
CLICKHOUSE_USER=clickhouse
CLICKHOUSE_PASSWORD=clickhouse_change_me
REDIS_AUTH=redis_change_me
MINIO_ROOT_USER=minio
MINIO_ROOT_PASSWORD=minio_change_me
NEXTAUTH_SECRET=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
SALT=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210
ENCRYPTION_KEY=0000000000000000000000000000000000000000000000000000000000000000
```

このリポジトリの `src/install.sh` は、`.env` に `LITELLM_MASTER_KEY` が未設定または空の場合、ランダムなキーを自動生成します。手動で設定する場合はリポジトリのルートで次を実行してください。キーを Git に登録しないでください。

```bash
printf '\nLITELLM_MASTER_KEY=sk-%s\n' "$(openssl rand -hex 32)" >> .env
```

### 2.3 `litellm_config.yaml` の設定例

Ollama のモデルを登録し、`litellm_settings` で Langfuse へのコールバックを有効化します。

```yaml
model_list:
  - model_name: qwen3-local
    litellm_params:
      # Ollama のチャットモデルには ollama_chat/ プレフィックスを推奨
      model: ollama_chat/qwen3:8b
      api_base: "http://ollama:11434"

  - model_name: qwen2.5-coder-local
    litellm_params:
      model: ollama_chat/qwen2.5-coder:7b
      api_base: "http://ollama:11434"

litellm_settings:
  drop_params: true
  # 成功したリクエストを Langfuse へ送信
  success_callback: ["langfuse"]
  # 失敗時も記録したい場合や OTEL 連携を使う場合（Langfuse 公式推奨の新方式）:
  # callbacks: ["langfuse_otel"]
  redact_user_api_key_info: true
```

> **補足（OpenTelemetry 方式の注意点）**:  
> Langfuse 公式ドキュメント（[Open Source Observability for LiteLLM Proxy](https://langfuse.com/integrations/gateways/litellm)）では、`callbacks: ["langfuse_otel"]` と `LANGFUSE_OTEL_HOST` を使う方法も案内されています。もし `LITELLM_OTEL_V2=true` を有効にしている場合は、HTTP・DB・ヘルスチェック等の余分なスパンが大量送信されるのを防ぐため、`LITELLM_OTEL_LANGFUSE_SPAN_SCOPE=llm_only` を併せて設定することが推奨されています。

### 2.4 `docker-compose.yml` の統合構成例

Ollama、LiteLLM（+ 専用 PostgreSQL）、および Langfuse v3（Web / Worker / Postgres / ClickHouse / MinIO / Redis）を同一ネットワークで起動する構成です。

```yaml
services:
  # ==========================================
  # 1. Ollama (ローカルLLM推論エンジン)
  # ==========================================
  ollama:
    image: ollama/ollama:latest
    container_name: ollama
    restart: unless-stopped
    ports:
      - "11434:11434"
    volumes:
      - ollama_data:/root/.ollama
    environment:
      # エージェント用途向けにコンテキスト長を拡張（推奨: 64K 以上）
      - OLLAMA_CONTEXT_LENGTH=64000
    # NVIDIA GPU を使う場合はコメントアウトを解除
    # deploy:
    #   resources:
    #     reservations:
    #       devices:
    #         - driver: nvidia
    #           count: all
    #           capabilities: [gpu]

  # ==========================================
  # 2. LiteLLM Proxy & 専用 DB
  # ==========================================
  litellm-db:
    image: postgres:16
    container_name: litellm-db
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${LITELLM_DB_USER}
      POSTGRES_PASSWORD: ${LITELLM_DB_PASSWORD}
      POSTGRES_DB: ${LITELLM_DB_NAME}
    volumes:
      - litellm_db_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${LITELLM_DB_USER} -d ${LITELLM_DB_NAME}"]
      interval: 5s
      timeout: 5s
      retries: 10

  litellm:
    image: ghcr.io/berriai/litellm:main-stable
    container_name: litellm
    restart: unless-stopped
    ports:
      - "4000:4000"
    volumes:
      - ./litellm_config.yaml:/app/config.yaml:ro
    command: ["--config", "/app/config.yaml", "--port", "4000"]
    environment:
      DATABASE_URL: postgresql://${LITELLM_DB_USER}:${LITELLM_DB_PASSWORD}@litellm-db:5432/${LITELLM_DB_NAME}
      LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY:?Set LITELLM_MASTER_KEY in .env}
      LITELLM_SALT_KEY: ${LITELLM_SALT_KEY}
      STORE_MODEL_IN_DB: "True"
      LANGFUSE_PUBLIC_KEY: ${LANGFUSE_PUBLIC_KEY}
      LANGFUSE_SECRET_KEY: ${LANGFUSE_SECRET_KEY}
      LANGFUSE_HOST: ${LANGFUSE_HOST}
    depends_on:
      litellm-db:
        condition: service_healthy
      ollama:
        condition: service_started
      langfuse-web:
        condition: service_started

  # ==========================================
  # 3. Langfuse v3 (Web / Worker / 依存ミドルウェア)
  # ==========================================
  langfuse-web:
    image: docker.io/langfuse/langfuse:3
    container_name: langfuse-web
    restart: unless-stopped
    ports:
      - "3000:3000"
    environment: &langfuse-env
      DATABASE_URL: postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@langfuse-postgres:5432/${POSTGRES_DB}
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
      langfuse-postgres:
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
      langfuse-postgres:
        condition: service_healthy
      clickhouse:
        condition: service_healthy
      minio:
        condition: service_healthy
      redis:
        condition: service_healthy

  langfuse-postgres:
    image: docker.io/postgres:16
    container_name: langfuse-postgres
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    volumes:
      - langfuse_postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER} -d ${POSTGRES_DB}"]
      interval: 3s
      timeout: 3s
      retries: 10

  clickhouse:
    image: docker.io/clickhouse/clickhouse-server:latest
    container_name: clickhouse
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
      test: ["CMD-SHELL", "wget --no-verbose --tries=1 --spider http://localhost:8123/ping || exit 1"]
      interval: 5s
      timeout: 5s
      retries: 10

  minio:
    image: docker.io/minio/minio:latest
    container_name: minio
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
    container_name: redis
    restart: unless-stopped
    command: --requirepass ${REDIS_AUTH}
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 3s
      timeout: 10s
      retries: 10

volumes:
  ollama_data:
  litellm_db_data:
  langfuse_postgres_data:
  clickhouse_data:
  clickhouse_logs:
  minio_data:
```

> **※社内プロキシ環境で運用する場合の注意**:  
> `NO_PROXY` に `localhost,127.0.0.1,ollama,litellm,langfuse-web,langfuse-worker,langfuse-postgres,litellm-db,clickhouse,minio,redis` を必ず含め、コンテナ間通信が社内プロキシに迂回されないようにしてください。

---

## 3. 起動と初期セットアップ手順

1. **スタックを起動し、Ollama にモデルを取得する**:
   ```bash
   docker compose up -d
   docker exec -it ollama ollama pull qwen3:8b
   ```
2. **Langfuse で API キーを発行する**:
   - ブラウザで `http://localhost:3000` にアクセスし、アカウント・Organization・Project を作成します。
   - **Project Settings > API Keys** から `Public Key (pk-lf-...)` と `Secret Key (sk-lf-...)` を発行します。
3. **`.env` にキーを反映し、LiteLLM を再起動する**:
   ```bash
   # .env の LANGFUSE_PUBLIC_KEY / LANGFUSE_SECRET_KEY を更新後
   docker compose up -d litellm
   ```
4. **疎通確認（curl テスト）**:
   ```bash
   curl -X POST "http://localhost:4000/v1/chat/completions" \
     -H "Content-Type: application/json" \
     -H "Authorization: Bearer sk-litellm-master-change-me" \
     -d '{
       "model": "qwen3-local",
       "messages": [{"role": "user", "content": "1+1="}]
     }'
   ```
   この実行後、Langfuse の **Tracing** 画面に `litellm-acompletion` などのトレースが記録されていれば連携完了です。

---

## 4. VS Code から LiteLLM を参照する設定方法

VS Code の拡張機能や組み込み機能から、エンドポイントとして LiteLLM（`http://localhost:4000`）を指定します。用途に応じて以下の 3 パターンがあります。

### パターン A: GitHub Copilot Chat（BYOK: Custom Endpoint）を使う

VS Code の標準チャット／エージェント機能では、**Bring Your Own Key (BYOK)** の **Custom Endpoint** プロバイダーを利用して LiteLLM に接続できます（従来の `github.copilot.chat.customOAIModels` は非推奨となり、Custom Endpoint へ移行しています）。

1. VS Code でコマンドパレット（`Ctrl+Shift+P` / `Cmd+Shift+P`）を開き、**`Chat: Manage Language Models`** を実行。
2. **Add Models** > **Custom Endpoint** を選択し、API Type に **Chat Completions** を指定。
3. 開かれた `chatLanguageModels.json` に LiteLLM 用の設定を記述します。API キーには `.env` の `LITELLM_MASTER_KEY` の値そのもの（`sk-...`）を設定し、`Bearer ` は含めません。LiteLLM が要求する Bearer 認証ヘッダーを確実に送るため、`requestHeaders` を指定します。

```json
[
  {
    "name": "LiteLLM Proxy (Local)",
    "vendor": "customendpoint",
    "apiKey": "${input:litellmMasterKey}",
    "apiType": "chat-completions",
    "models": [
      {
        "id": "qwen3-local",
        "name": "Qwen3 8B (via LiteLLM)",
        "url": "http://localhost:4000/v1/chat/completions",
        "toolCalling": true,
        "vision": false,
        "maxInputTokens": 57344,
        "maxOutputTokens": 6592,
        "requestHeaders": {
          "Authorization": "Bearer ${apiKey}"
        }
      }
    ]
  }
]
```

`${input:litellmMasterKey}` は VS Code がキー入力を求めるための変数です。すでに UI で API キーを登録済みの場合は、`apiKey` をキー本体に置き換えてください。`requestHeaders` の `Authorization` 指定により VS Code の既定認証ヘッダーを上書きします。

- **ポイント**: エージェントセッション（Agent Mode）でモデルを選択肢に表示するには `"toolCalling": true` が必須です。また、タイトル生成などのバックグラウンド処理もローカル化したい場合は、VS Code 設定で `chat.utilityModel` / `chat.utilitySmallModel` / `chat.byokUtilityModelDefault` を調整します。なお、Copilot のインライン補完（Tab 補完）自体はローカルモデル非対応です。

`401` / `Malformed API Key` が発生する場合は、`requestHeaders.Authorization` が `Bearer ` で始まり、その後ろに正しい `LITELLM_MASTER_KEY` が続くことを確認してください。`.env` を変更した場合は LiteLLM コンテナを再作成します。

```bash
docker compose up -d --force-recreate litellm
```

### パターン B: Cline（自律型コーディングエージェント）を使う

Cline の設定画面から OpenAI 互換プロバイダーとして LiteLLM を指定します。

- **API Provider**: `OpenAI Compatible`
- **Base URL**: `http://localhost:4000/v1`（または `http://localhost:4000`）
- **API Key**: `.env` の `LITELLM_MASTER_KEY`（または LiteLLM で発行した Virtual Key）
- **Model ID**: `litellm_config.yaml` に定義した `model_name`（例: `qwen3-local`）

### パターン C: Continue.dev を使う（Chat + Tab 補完）

> **注意**: Continue リポジトリは 2026年6月の v2.0.0 リリースをもってアクティブな開発を終了し読み取り専用（メンテナンス終了）となっていますが、ローカルサーバーとの連携自体は引き続き動作します。

`~/.continue/config.yaml`（Windows は `%USERPROFILE%\.continue\config.yaml`）に `provider: openai` と `apiBase` を設定します。

```yaml
name: LiteLLM Local Config
version: 0.0.1
schema: v1
models:
  - name: Qwen3 8B (via LiteLLM)
    provider: openai
    model: qwen3-local
    apiBase: http://localhost:4000/v1
    apiKey: sk-litellm-master-change-me
    roles:
      - chat
      - edit
      - apply
    capabilities:
      - tool_use
  - name: Qwen2.5-Coder (Autocomplete)
    provider: openai
    model: qwen2.5-coder-local
    apiBase: http://localhost:4000/v1
    apiKey: sk-litellm-master-change-me
    roles:
      - autocomplete
```

---

## 5. 運用のポイント（Virtual Key とトレース活用）

- **Virtual Key によるアクセス・予算管理**: LiteLLM 管理画面（`http://localhost:4000/ui`）または `/key/generate` エンドポイントから開発者ごと・ツールごと（Cline 用、Copilot 用など）に **Virtual Key** を発行すると、利用可能モデルの制限やトークン上限（TPM/RPM）を設定でき、Langfuse 側でもユーザー／キー別の分析がしやすくなります。
- **コンテキスト長の確保**: コーディングエージェントはシステムプロンプトやファイル参照で大量のトークンを消費するため、Ollama 側で `OLLAMA_CONTEXT_LENGTH=64000` のように十分なコンテキスト長を確保しておくことが安定稼働の鍵になります。

---

## 6. 参考リンク一覧

1. [Open Source Observability for LiteLLM Proxy (Langfuse Documentation)](https://langfuse.com/integrations/gateways/litellm)
2. [Ollama Observability and Tracing for Local LLMs (Langfuse Documentation)](https://langfuse.com/integrations/model-providers/ollama)
3. [YAML configuration - LiteLLM documentation](https://docs.litellm.ai/docs/proxy/configs)
4. [config_settings - LiteLLM documentation](https://docs.litellm.ai/docs/proxy/config_settings)
5. [\[Docker\] LiteLLM + Langfuse をローカルにDockerで立ち上げる (Zenn)](https://zenn.dev/yakan_k/articles/7a8b6b9a2f66f8)
6. [LiteLLMを使ったLLMの集約 & 簡易的なKey管理 + langfuse添え (Zenn)](https://zenn.dev/vlntr_telco_rd/articles/litellm-key-and-ops)
7. [\[local LLMも\] LiteLLM Proxy x docker-composeでLLM共通基盤を整備する (Zenn)](https://zenn.dev/k5h/articles/ccaeb090354e71)
8. [VS Code Local LLM Setup: Copilot with Ollama, Custom Endpoints and Continue (VDF AI)](https://vdf.ai/blog/vscode-local-llm-setup/)
9. [LLMアプリのトレース設計まとめ(LiteLLM、OpenLLMetry、Langfuse、Instana) (Qiita)](https://qiita.com/daihiraoka/items/51722b83667653b9597e)
10. [Self-hosted AI stack with Docker Compose: what fits a VPS (DEV Community)](https://dev.to/thegdsks/self-hosted-ai-stack-with-docker-compose-what-fits-a-vps-21fh)
