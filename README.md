# README.md for llm-stack
<!-- encoding: utf-8 -->

***概要**: Ollama + OpenCode + Open WebUI + Langfuse 連携構築  
**更新日:** 2026/12/30 18:00JST  
**version:** 0.2.3  

---

# 1. 全体アーキテクチャ

クライアント（OpenCode / Open WebUI）ごとにLangfuseへのトレース送信ルートを分ける設計です。

```text
[OpenCode (ホストPC)] ──(1. Ollama接続: localhost:11434)──> [Ollama (Docker)]
       │
       └──(2. 公式プラグイン: localhost:3000)──────┐
                                                 ├──> [Langfuse v3 (Docker)]
[Open WebUI (Docker)] ──(3. Filter機能: langfuse-web:3000)─┘
       │
       └──(4. Ollama接続: ollama:11434)────────────> [Ollama (Docker)]

[VS Code (Copilot Chat Agent)] ──(http://localhost:4000/v1)──> [LiteLLM Proxy コンテナ (ポート 4000)]
                                                                      ├──▶ [Ollama コンテナ (http://ollama:11434)]
                                                                      └──▶ [Langfuse Web コンテナ (http://langfuse-web:3000)]
```

* **OpenCode**: `@langfuse/opencode-observability-plugin` を使用し、ホスト側から `localhost:3000` へトレースを送信。
* **Open WebUI**: Filter機能（Valve設定）を使用し、Docker内部ネットワーク経由で `http://langfuse-web:3000` へトレースを送信。

# 2. 環境構築

## 2.1 install

> **事前にmakeやbuild-essentialをUbuntuに構築しておく事**

```text
# -------------------
# for make and build-essential
# -------------------
echo "install make only"
sudo apt update && sudo apt install -y make

echo "install build-essential （gcc, make, etc.）"
sudo apt update && sudo apt install -y build-essential
```

<br/>

> **初回、実行する場合**

```bash
# git clone
git clone https://github.com/gogo5nta/llm-stack

# changeDir
cd src

# install
bash ./install.sh
```

LangfuseのS3互換オブジェクトストレージにはRustFSを使用し、`langfuse`バケットは起動時に自動作成されます。インストール後に接続先やDocker volumeを再表示するには、次を実行します。

```bash
bash ./install.sh --info
```

<br/>

## 2.2 LangfuseのAPIキー発行

1. ブラウザで、Langfuseの `http://localhost:3000` にアクセスし、<BR>アカウントとプロジェクトを作成。
2. **Project Settings > API Keys** から以下のキーを発行。
   * Public Key (`pk-lf-...`)
   * Secret Key (`sk-lf-...`)

## 2.3 Open WebUI の連携設定

1. ブラウザで、OpenWebUIの`http://localhost:8081` にアクセス

2. Open WebUIの「管理者パネル > 関数（Functions または Pipelines）」から<BR>Langfuse用のFilter Functionを追加・有効化。

- Filter関数は、[langfuse_v3_filter_pipeline.py](https://github.com/open-webui/pipelines/blob/039f9c54f8e9f9bcbabde02c2c853e80d25c79e4/examples/filters/langfuse_v3_filter_pipeline.py)をコピー
  - [参考: Langfuse Integration with OpenWebUI](https://langfuse.com/integrations/no-code/openwebui)

3. FilterのValve設定に以下を入力。

```text
# OpwnWebUI > 管理者パネル > 関数 > 歯車 > バルブ(Valuve)の設定
Public Key : pk-xxxxxxxx　　※2.2で発行したキー
Secret Key : sk-xxxxxxxx　　※2.2で発行したキー
      Host : http://langfuse-web:3000
 ※【注意】Dockerコンテナ間通信のため、Hostは **`localhost` ではなくサービス名**を指定
```

4. トークン数を正確に記録するため、モデル設定の **Capabilities > Usage** にチェックを入れます。

## 2.4 LiteLLM の設定

[270102_vscode_copilot_agent_ollama_langfuse_trace_detail.md](docs/270102_langfuse_vscode_LiteLLM/270102_vscode_copilot_agent_ollama_langfuse_trace_detail.md)<BR>を参考に、litellm_config.ymlを修正

LiteLLM Proxyの起動にはマスターキーが必要です。`src/install.sh` は `.env` にキーがない場合、自動でランダムなキーを生成します。既存の `.env` に手動で設定する場合は、リポジトリのルートで次を実行してください（キーはGitに登録しないでください）。

```bash
printf '\nLITELLM_MASTER_KEY=sk-%s\n' "$(openssl rand -hex 32)" >> .env
```

既存の `docker-compose.yml` を使う場合は、`litellm` サービスの `environment` に次の設定が必要です。

```yaml
LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY:?Set LITELLM_MASTER_KEY in .env}
```

VS Code の Custom Endpoint では、この値を `apiKey` に設定し、モデルの `requestHeaders` に
`"Authorization": "Bearer ${apiKey}"` を指定してください。`apiKey` にはキー本体（`sk-...`）だけを設定し、
`Bearer ` は含めません。これにより LiteLLM が要求する Authorization ヘッダー形式で送信されます。
設定例は[VS Code の LiteLLM 接続手順](docs/270102_langfuse_vscode_LiteLLM/270102_vscode_copilot_agent_ollama_langfuse_trace_detail.md)を参照してください。

### 2.4.1 VSCodeで呼び出す例

[270102_LiteLLM_Proxy.md](docs/270102_langfuse_vscode_LiteLLM/270102_LiteLLM_Proxy.md)を参照

```json
[
  {
    "name": "LiteLLM Proxy Local",
    "vendor": "customendpoint",
    "apiKey": "${input:chat.lm.secret.3ae28723}",
    "apiType": "chat-completions",
    "models": [
      {
        "id": "ollama_chat/qwen3-coder-16k:latest",
        "name": "qwen3-coder-16k:latest",
        "url": "http://localhost:4000/v1/chat/completions",
        "toolCalling": true,
        "vision": true,
        "maxInputTokens": 128000,
        "maxOutputTokens": 16000
      },
      {
        "id": "ollama_chat/llm-jp-4.2-8b-64k:latest",
        "name": "llm-jp-4.2-8b-64k:latest",
        "url": "http://localhost:4000/v1/chat/completions",
        "toolCalling": true,
        "vision": true,
        "maxInputTokens": 128000,
        "maxOutputTokens": 16000
      }
    ]
  }
]
```

## 2.5 OpenCode の連携設定（ホストPC側）

ホストPCの `~/.config/opencode/` 配下に2つの設定ファイルを作成・編集します。

* **`~/.config/opencode/opencode.json`**
  ```json
  {
    "$schema": "https://opencode.ai/config.json",
    "plugin": ["@langfuse/opencode-observability-plugin@latest"],
    "provider": {
      "ollama": {
        "npm": "@ai-sdk/openai-compatible",
        "options": {
          "baseURL": "http://localhost:11434/v1"
        },
        "models": {
          "qwen3.5": {
            "name": "qwen3.5"
          }
        }
      }
    }
  }
  ```

* **`~/.config/opencode/opencode-langfuse.json`**
  ```json
  {
    "publicKey": "pk-lf-xxxxxxxx",
    "secretKey": "sk-lf-xxxxxxxx",
    "baseUrl": "http://localhost:3000",
    "environment": "opencode-local"
  }
  ```

---

# 3. docker Composeの使い方

`docker-compose.yml` があるリポジトリのルートで実行します。PC再起動後にサービスを起動する場合は、次のコマンドを実行します。

[参考_261228_docker_compose_basic_guide.md](./docs/261228/261228_docker_compose_basic_guide.md)

```bash
cd /path/to/llm-stack
docker compose up -d
docker compose ps
```

## 3.1 docker composeの主なコマンド

> docker composeの主なコマンドを表示

| コマンド | 用途 |
| :--- | :--- |
| `docker compose up -d` | サービスをバックグラウンドで起動。構成変更があれば該当サービスを再作成します。 |
| `docker compose ps` | コンテナの起動状態を確認します。 |
| `docker compose logs -f` | 全サービスのログを継続表示します。終了は `Ctrl+C`。 |
| `docker compose logs -f clickhouse` | 指定したサービスのログを表示します。 |
| `docker compose stop` | コンテナを停止します。データとコンテナは保持します。 |
| `docker compose down` | コンテナとネットワークを削除します。プロジェクト内のデータフォルダーは保持します。 |

<BR>

> docker compose logsの例: litellmのログの末端から100行取得

```bash
# docker compose logsの例: litellmのログの末端から100行取得
docker compose logs --tail=100 litellm
```


## 3.2 docker compose上でのフォルダマウント

データはDocker Named Volumeではなく、リポジトリ直下のフォルダーに保存されます。コンテナを削除してもフォルダー内のデータは残りますが、フォルダーを削除するとデータも失われます。

| ホスト側フォルダー | コンテナ内のマウント先 |
| --- | --- |
| `./ollama_data` | `/root/.ollama` |
| `./open_webui_data` | `/app/backend/data` |
| `./postgres_data` | `/var/lib/postgresql/data`（DB本体は`pgdata`サブディレクトリー） |
| `./clickhouse_data` | `/var/lib/clickhouse` |
| `./clickhouse_logs` | `/var/log/clickhouse-server` |
| `./rustfs_data` | `/data` |
| `./rustfs_logs` | `/logs` |

## 3.3 完了メッセージと次の操作（選択範囲）

> 完了メッセージ

```text
Installation complete.

Open:
  Langfuse:    http://localhost:3000
  Open WebUI:  http://localhost:8081
  Ollama API:  http://localhost:11434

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
```

<BR>

> **参考情報**

- Open: localhost
  - Langfuse:    http://localhost:3000
  - Open WebUI:  http://localhost:8081
  - Ollama API:  http://localhost:11434
  - Litellm:     http://localhost:4000

<BR>

- Open: B760-PRO-RS (PC_NAME)
  - Langfuse:    http://B760-PRO-RS:3000
  - Open WebUI:  http://B760-PRO-RS:8081
  - Ollama API:  http://B760-PRO-RS:11434
  - Litellm:     http://B760-PRO-RS:4000

<BR>

## 3.4  既存のDocker Named Volumeからの移行およびPostgreSQL移行の手順

<details>
<summary><b>既存のDocker Named Volumeからの移行およびPostgreSQL移行の手順について（クリックして展開）</b></summary>

既存のDocker Named Volumeを使っていた場合、その中のデータはフォルダーへ自動で移行されません。切替前にNamed Volumeのデータを対応するフォルダーへコピーしてください。旧データの確認には `docker volume inspect <volume名>` を使用できます。

```bash
# ollama_dataの例
docker volume inspect ollama_data
```

インストーラーはPostgreSQLの`postgres_data/pgdata`を実行ユーザー（UID 999）に、ClickHouseのデータフォルダーをUID 101に所有させます。PostgreSQLは`./postgres_data`を`/var/lib/postgresql/data`にマウントし、`PGDATA`を`/var/lib/postgresql/data/pgdata`に設定しています。起動に失敗した場合は、各サービスのログを確認してください。

```bash
docker compose logs --tail=100 postgres
docker compose logs --tail=100 clickhouse
```

PostgreSQLのデータは、ホスト側の`postgres_data/pgdata`に保存します。`.gitkeep`などが置かれたマウントルートとDBデータを分け、`initdb`が空のデータディレクトリーを初期化できるようにしています。既存Composeに`PGDATA`設定がない場合、インストーラーが設定を追加します。旧パス直下に`PG_VERSION`がある場合は、既存データを保護するため自動変更せず停止します。

`postgres:17`イメージは`/var/lib/postgresql/data`を匿名Volumeとして宣言しています。以前のComposeでは親ディレクトリーをbind mountし、その内側の匿名Volumeに実データが保存されていました。`docker compose down`は匿名Volumeを削除しませんが、次の`up`で同じ匿名Volumeが再利用される保証はなく、新しいDBに接続してログイン情報が消えたように見えることがあります。現在はbind mountを`/var/lib/postgresql/data`そのものにし、匿名Volumeを上書きしてホスト側へ永続化します。

旧Composeから移行する場合は、最初の一度だけ、現在のPostgreSQLコンテナが保持しているDBをホストへコピーしてから再作成してください。`docker compose down -v`や旧コンテナ・Volumeの削除は実行しないでください。コピー先に既に`PG_VERSION`がある場合は上書きせず、先にバックアップとデータの照合を行ってください。

```bash
POSTGRES_CONTAINER=$(docker compose ps -q postgres)
docker compose stop langfuse-web langfuse-worker postgres
mkdir -p ./postgres_data/pgdata
docker cp "${POSTGRES_CONTAINER}:/var/lib/postgresql/data/pgdata/." ./postgres_data/pgdata/
sudo chown -R 999:999 ./postgres_data/pgdata
sed -i 's|./postgres_data:/var/lib/postgresql$|./postgres_data:/var/lib/postgresql/data|' docker-compose.yml
docker compose up -d
```

PostgreSQLが`unhealthy`の場合はログで原因を確認してください。`postgres_data`のマウントルート全体を再帰的に`chown`すると、Gitの操作に必要な権限を失うことがあります。所有者を修正する場合もDB本体の`postgres_data/pgdata`だけを対象にしてください。

ClickHouseのヘルスチェックは起動直後の60秒間を猶予期間とし、`.env`で設定したユーザーとパスワードで接続します。

</details>

<BR>


# 4. Makefile

docker compose等のコマンドを簡易化するため、Makefileを利用。
本環境では、Repositoryのトップで、以下のコマンドをサポート。
詳細は、[261230_docker_compose_makefile_all_in_one.md](./docs/261230_docker_compose_Makefile/261230_docker_compose_makefile_all_in_one.md)を参照

## 4.1 Makefileがサポートするコマンド

| コマンド | 内容 |
| --- | --- |
| `make help` | 利用可能なコマンド一覧を表示 <BR> （例: make [コマンド]） |
| `make up` | コンテナをバックグラウンドで起動 (例: `make up ENV=proxy`) |
| `make down` | コンテナを停止・削除 |
| `make stop` | コンテナを停止 |
| `make restart` | コンテナを再起動 |
| `make ps` | 起動中のコンテナ一覧と状態を表示 |
| `make dps` | 起動中のコンテナ一覧を簡易表示 |
| `make logs` | 全サービスまたは指定サービスのログを表示 (例: `make logs S=ollama`) |
| `make logs-service` | 必須引数付きで特定サービスのログを表示 (例: `make logs-service svc=langfuse-web`) |
| `make config` | 展開後の docker compose 設定を確認 |
| `make pull` | Ollamaモデルを取得 (例: `make pull MODEL=qwen3.5`) |
| `make model-status` | Ollamaにロード・保存されているモデル一覧を確認 |
| `make model-ps` | Ollamaにロードされているモデルの状態を確認 |
| `make health` | 各サービス (Ollama / Open WebUI / Langfuse) の疎通確認 |
| `make update-ca` | [プロキシ環境向け] Ollamaコンテナ内の社内ルート証明書を更新して再起動 |
| `make clean` | コンテナとボリュームを完全削除（確認あり） |

### 4.2 Makefileを用いた、基本的な実行コマンド例

```bash
# コマンド一覧を確認
make

# 自宅環境で起動し、モデルをダウンロードして疎通確認
make up
make pull
make health

# 会社のプロキシ環境で起動（設定展開結果の確認も含む）
make config ENV=proxy
make up ENV=proxy

# 別モデルを取得・一覧確認
make pull MODEL=llama3.2
make model-status

# 特定サービス（例: langfuse-web）のログだけ確認
make logs S=langfuse-web
```

<BR>

---

# 5. 各コンテナ接続

## 5.1 ollama

以下コマンドで、ollamaコンテナにbashで接続

```bash
docker exec -it ollama bash
```

以下のollamaコマンドを実行

<details>
<summary><b>クリックでコマンド表示</b></summary>

| コマンド | 用途・概要 |
| --- | --- |
| `ollama bash ` | bashでollamaのコンテナ接続
| `ollama run <モデル名> [プロンプト]` | 対話チャットを開始（未取得なら自動DL、文を付けると単発実行） |
| `ollama pull <モデル名>` | モデルをダウンロード・更新 |
| `ollama list`（別名 `ls`） | 取得済みモデルの一覧・サイズ・更新日を表示 |
| `ollama ps` | メモリ（VRAM/RAM）に載っているモデルやGPU/CPU配分を確認 |
| `ollama stop <モデル名>` | モデルを即座にメモリから解放 |
| `ollama rm <モデル名>` | モデルを削除（複数指定可） |
| `ollama show <モデル名>` | アーキテクチャ、コンテキスト長、量子化、ライセンスなどを表示 |
| `ollama create <名前> -f <ファイル>` | Modelfile などからカスタムモデルを作成 |
| `ollama cp <元> <先>` | 別名を付けてモデルを複製 |
| `ollama push <名前>` | [ollama.com](http://ollama.com/) へモデルを公開 |
| `ollama serve` | APIサーバーを起動（通常はアプリやサービスが自動起動） |
| `ollama launch <ツール>` | 対応する外部ツールをOllama連携で起動 |
| `ollama signin` / `signout` | ollama.com へのサインイン／サインアウト |
| `ollama -v` / `--version` | バージョン表示 |
| `ollama help` / `-h` | コマンド一覧・ヘルプ表示 |

</details>

## 5.2 ollamaでMakefileからモデルをcreate

[参考_270101_ollama_model.md](docs/270101_ollama_model/270101_ollama_model.md)

<BR>

---

# 6 各バックアップ手順

## 6.1 バックアップ対象

| 対象 | バックアップするもの | 含まれるデータ |
| --- | --- | --- |
| Ollama | `ollama_data/` | ダウンロードしたモデルとOllamaの設定 |
| Langfuse | `postgres_data/`、`clickhouse_data/`、`rustfs_data/`、`.env`、`docker-compose.yml` | PostgreSQLにはユーザー・ログイン情報やプロジェクト設定、ClickHouseにはトレース等の分析データ、RustFSにはイベントファイル、`.env`にはDBパスワードや暗号化キーがあります |
| OpenCode | `~/.config/opencode/` | Ollamaプロバイダー、Langfuse連携、追加したユーザー設定。Langfuse設定にはSecret Keyが含まれます |

Langfuseを完全に復元するには、PostgreSQLだけでなくClickHouseとRustFSも一緒にバックアップしてください。`.env`の`NEXTAUTH_SECRET`、`SALT`、`ENCRYPTION_KEY`を失うと、ログインや保存済みデータの復号に影響することがあります。

## 6.2 Ollama・Langfuseのバックアップ

DBやモデルの書き込み中にコピーしないよう、サービスを停止してから、データフォルダーと設定を1つのアーカイブにまとめます。例ではホームディレクトリーに保存しますが、より安全に保管するには、十分な空き容量がある外部ディスク上のパスを`BACKUP_DIR`に指定してください。Ollamaのモデルを含むため、アーカイブは大きくなる場合があります。

```bash
cd /path/to/llm-stack
BACKUP_DIR="$HOME/llm-stack-backups"
BACKUP_FILE="$BACKUP_DIR/llm-stack-$(date +%Y%m%d-%H%M%S).tar.gz"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

docker compose stop
sudo tar --numeric-owner -czf "$BACKUP_FILE" \
  -C "$PWD" \
  .env docker-compose.yml \
  ollama_data open_webui_data postgres_data \
  clickhouse_data clickhouse_logs rustfs_data rustfs_logs
sudo chown "$(id -u):$(id -g)" "$BACKUP_FILE"
chmod 600 "$BACKUP_FILE"
tar -tzf "$BACKUP_FILE" >/dev/null
docker compose start
```

`docker compose stop`はコンテナを停止するだけで、データは削除しません。バックアップが完了したら`docker compose start`で再開します。アーカイブ作成に失敗した場合も、サービスを再開してください。`docker compose down -v`やデータフォルダーの削除はバックアップ手順に含めないでください。

アーカイブには`.env`の認証情報・暗号化キーやOpen WebUIのデータも含まれます。アクセス制限された場所に保管し、別のPCや外部媒体へコピーする場合は暗号化してください。復元時は、作成時と同じCompose設定と`.env`を使うのが基本です。

## 6.3 OpenCode設定のバックアップ

OpenCode本体の設定とLangfuse連携設定は、Dockerのデータフォルダーとは別に`~/.config/opencode/`へ保存されます。設定ファイルだけでなく、同じ場所に置いた追加設定もまとめてバックアップします。LangfuseのSecret Keyなどが含まれるため、アクセス権を制限してください。

```bash
BACKUP_DIR="$HOME/llm-stack-backups/opencode-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
cp -a "$HOME/.config/opencode" "$BACKUP_DIR/"
chmod -R go-rwx "$BACKUP_DIR/opencode"
```

リポジトリーや個別プロジェクトにOpenCode用の設定・エージェント・コマンドを追加している場合は、それらの`opencode.json`や`.opencode/`も別途バックアップしてください。

## 6.4 復元

復元先のllm-stackディレクトリーでサービスを停止し、バックアップアーカイブを展開します。既存データを上書きするため、復元前に現在のデータも退避してください。

```bash
cd /path/to/llm-stack
docker compose stop
sudo tar --numeric-owner --same-owner -xzf "$HOME/llm-stack-backups/llm-stack-YYYYMMDD-HHMMSS.tar.gz" -C "$PWD"
docker compose up -d
docker compose ps
```

`YYYYMMDD-HHMMSS`は復元するアーカイブの実際の日時に置き換えます。OpenCodeの設定も復元する場合は、バックアップ時の日時に置き換えて次を実行します。

```bash
OPENCODE_BACKUP_DIR="$HOME/llm-stack-backups/opencode-YYYYMMDD-HHMMSS"
mkdir -p "$HOME/.config/opencode"
cp -a "$OPENCODE_BACKUP_DIR/opencode/." "$HOME/.config/opencode/"
chmod -R go-rwx "$HOME/.config/opencode"
```

復元後はLangfuseのログイン、プロジェクト、トレース、およびOllamaモデルが戻っていることを確認してください。

<BR>