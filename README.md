# llm-stack
Ollama + OpenCode + Open WebUI + Langfuse 連携構築

**version:** 0.0.2

---

# 1. install

> 初回、実行する場合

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

# 2. docker Composeの使い方

`docker-compose.yml` があるリポジトリのルートで実行します。PC再起動後にサービスを起動する場合は、次のコマンドを実行します。

[参考_261228_docker_compose_basic_guide.md](./docs/261228/261228_docker_compose_basic_guide.md)

```bash
cd /path/to/llm-stack
docker compose up -d
docker compose ps
```

| コマンド | 用途 |
| :--- | :--- |
| `docker compose up -d` | サービスをバックグラウンドで起動。構成変更があれば該当サービスを再作成します。 |
| `docker compose ps` | コンテナの起動状態を確認します。 |
| `docker compose logs -f` | 全サービスのログを継続表示します。終了は `Ctrl+C`。 |
| `docker compose logs -f clickhouse` | 指定したサービスのログを表示します。 |
| `docker compose stop` | コンテナを停止します。データとコンテナは保持します。 |
| `docker compose down` | コンテナとネットワークを削除します。名前付きvolumeのデータは保持します。 |

`docker compose down -v` は名前付きvolumeも削除し、Ollamaのモデルや各サービスの保存データを失うため、通常は実行しないでください。

# 3. 完了メッセージと次の操作（選択範囲）を表示

> 完了メッセージ

```text
Installation complete.

Open:
  Langfuse:    http://localhost:3000
  Open WebUI:  http://localhost:8081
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
  ```

- Open:
  - Langfuse:    http://localhost:3000
  - Open WebUI:  http://localhost:8081
  - Ollama API:  http://localhost:11434

- Open: ※PC_NAME: B760-PRO-RS
  - Langfuse:    http://B760-PRO-RS:3000
  - Open WebUI:  http://B760-PRO-RS:8081
  - Ollama API:  http://B760-PRO-RS:11434