270102_vscode_ollama_Langfuse.md

---

Docker Composeで稼働しているOllamaとLangfuseを連携させ、GitHub Copilot ChatのAgentモードで使用する際のトレース環境を構築するには、同じDockerネットワーク内に「LiteLLM Proxy」コンテナを追加して中継させる構成が最もシンプルで確実です。
Agentモードでは1回のタスクでツール呼び出し（ファイル読み書きやコマンド実行）を伴う複数回のLLMリクエストが連続発生しますが、LiteLLM Proxyを挟むことで、それらのやり取りや使用ツール情報（Tool Calls）もまとめてLangfuseのTraces画面に記録できます。

# 全体の構成イメージ（Dockerネットワーク内）

```text
VS Code (Copilot Chat Agent) ➔ localhost:4000 (LiteLLM) ➔ http://ollama:11434 (Ollama)
　　　　　　　　　　　　　　　　　　　　　　　　　　　　┗ ➔ http://langfuse-web:3000 (Langfuse)
```

※コンテナ同士は localhost ではなく Docker Composeのサービス名（ollama や langfuse-web）で通信します。

<br>

---

# 1. LiteLLM用の設定ファイル（litellm_config.yaml）を作成

既存の docker-compose.yml と同じディレクトリに、以下の内容で litellm_config.yml を保存します。

```yml
model_list:
  - model_name: ollama-agent  # VS Code側で指定するモデル表示名
    litellm_params:
      # 実際に使用するOllamaのモデル名（ollama_chat/ を付けるとツール呼び出しの互換性が高まります）
      model: ollama_chat/qwen3-coder:30b
      # Docker Compose内のOllamaサービス名を指定
      api_base: http://ollama:11434

litellm_settings:
  success_callback: ["langfuse"]
  failure_callback: ["langfuse"]
  # AgentモードのTool Callsや引数を欠落なくLangfuseへ送る設定
  drop_params: true
```

※Agentモードを使う場合は、モデル指定のプレフィックスを ollama/ ではなく ollama_chat/ にし、ツール呼び出し（Function Calling）に対応したモデル（qwen3-coder:30b や devstral-small-2:24b など）を指定するのがポイントです。

<br>

---

2. docker-compose.yml に LiteLLM サービスを追記

LangfuseとOllamaが定義されている docker-compose.yml の services: セクションに、以下の litellm コンテナを追加します。

```yml
services:
  # ... 既存の langfuse-web や ollama の定義 ...

  litellm:
    image: ghcr.io/berriai/litellm:main-latest
    container_name: litellm-proxy
    restart: unless-stopped
    ports:
      - "4000:4000"
    volumes:
      - ./litellm_config.yml:/app/config.yaml
    command: ["--config", "/app/config.yaml", "--port", "4000"]
    environment:
      # LiteLLM Proxyのマスターキー（.envで管理し、Gitには登録しません）
      LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY:?Set LITELLM_MASTER_KEY in .env}
      # Langfuseのダッシュボード（http://localhost:3000）で発行したAPIキーを設定
      LANGFUSE_PUBLIC_KEY: "pk-lf-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
      LANGFUSE_SECRET_KEY: "sk-lf-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
      # Docker内部ネットワーク上のLangfuseのURL（サービス名が langfuse-web の場合）
      LANGFUSE_HOST: "http://langfuse-web:3000"
    depends_on:
      - ollama
      - langfuse-web
```

リポジトリのルートにある `.env` に、マスターキーを設定します。新しいキーを生成する場合は、次のコマンドを使用できます。

```bash
printf '\nLITELLM_MASTER_KEY=sk-%s\n' "$(openssl rand -hex 32)" >> .env
```

このリポジトリの `src/install.sh` は、`.env` に `LITELLM_MASTER_KEY` が未設定または空の場合、ランダムなキーを自動生成します。既存のキーがある場合は保持されます。キーを Git に登録しないでください。

※もしOllamaとLangfuseを別々の docker-compose.yml で起動している場合は、litellm コンテナが両方と通信できるよう、外部ネットワーク（networks:）で同じブリッジネットワークに参加させてください。

設定後、以下のコマンドでLiteLLMコンテナを起動します。

```bash
docker compose up -d litellm
```

# 3. VS Code（GitHub Copilot Chat）側の BYOK 設定

VS Code のコマンドパレットから **Chat: Manage Language Models** を実行し、**Add Models > Custom Endpoint** を選択します。API Type は **Chat Completions** にします。
生成された `chatLanguageModels.json` の設定で、API キーには `.env` の `LITELLM_MASTER_KEY` の値そのものを指定します（`sk-...`。`Bearer ` は付けません）。
LiteLLM が期待する Bearer 認証ヘッダーを確実に送るため、モデルの `requestHeaders` も明示します。

```json
[
  {
    "name": "LiteLLM Proxy (Local)",
    "vendor": "customendpoint",
    "apiKey": "${input:litellmMasterKey}",
    "apiType": "chat-completions",
    "models": [
      {
        "id": "ollama-agent",
        "name": "ollama-agent",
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

`${input:litellmMasterKey}` は VS Code がキー入力を求めるための変数です。すでに UI で API キーを登録済みの場合は、`apiKey` の値をそのキー本体に置き換えてください。`requestHeaders` に `Authorization` を指定すると VS Code の既定認証ヘッダーを上書きします。

この設定で引き続き `401` / `Malformed API Key` が発生する場合は、VS Code の `chatLanguageModels.json` を確認し、`requestHeaders.Authorization` が `Bearer ` で始まり、その後ろに正しい `LITELLM_MASTER_KEY` が続くことを確認してください。`.env` を変更した場合は LiteLLM コンテナを再作成します。

```bash
docker compose up -d --force-recreate litellm
```

<BR>

---

# 4. Agentモード実行時の注意点とトレース確認

- Tool Calling（関数呼び出し）の有効化: Copilot ChatのBYOK設定画面（または settings.json の github.copilot.chat.byok 関連設定）で、追加したモデルに対して Tool Calling（ツール利用）が有効 になっていることを確認してください。これが無効だとAgentモードのモデル一覧に表示されない、またはファイル編集などのツールが動作しません。

- トレースの確認方法: Copilot Chatを Agent モードに切り替えて指示を送ると、Langfuseの Traces 画面にリクエストが記録されます。Agentが自律的に複数回推論を回した場合は、それぞれのステップが独立したトレース（またはGeneration）として時系列で並び、渡されたシステムプロンプトやツール定義も確認できます。
現在の環境に合わせてさらに具体的に調整できますので、よろしければ教えてください。

- Docker Composeの構成（OllamaとLangfuseは同じ docker-compose.yml 内か、別ファイルか）

- 使用予定のOllamaモデル名（例：qwen3-coder:30b、gemma4:26b など）