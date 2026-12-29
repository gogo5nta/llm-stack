# llm-stack
Ollama + OpenCode + Open WebUI + Langfuse 連携構築

**更新日:** 2026/12/30 01:30JST
**version:** 0.1.1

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
| `docker compose down` | コンテナとネットワークを削除します。プロジェクト内のデータフォルダーは保持します。 |

データはDocker Named Volumeではなく、リポジトリ直下のフォルダーに保存されます。コンテナを削除してもフォルダー内のデータは残りますが、フォルダーを削除するとデータも失われます。

| ホスト側フォルダー | コンテナ内のマウント先 |
| --- | --- |
| `./ollama_data` | `/root/.ollama` |
| `./open_webui_data` | `/app/backend/data` |
| `./postgres_data` | `/var/lib/postgresql`（DB本体は`data/pgdata`サブディレクトリー） |
| `./clickhouse_data` | `/var/lib/clickhouse` |
| `./clickhouse_logs` | `/var/log/clickhouse-server` |
| `./rustfs_data` | `/data` |
| `./rustfs_logs` | `/logs` |

既存のDocker Named Volumeを使っていた場合、その中のデータはフォルダーへ自動で移行されません。切替前にNamed Volumeのデータを対応するフォルダーへコピーしてください。旧データの確認には `docker volume inspect <volume名>` を使用できます。

```bash
# ollama_dataの例
docker volume inspect ollama_data
```

インストーラーはClickHouseのデータフォルダーをコンテナ内の実行ユーザー（UID 101）に所有させます。PostgreSQLは`./postgres_data`を`/var/lib/postgresql`にマウントし、`PGDATA`を`/var/lib/postgresql/data/pgdata`に設定しています。起動に失敗した場合は、各サービスのログを確認してください。

```bash
docker compose logs --tail=100 postgres
docker compose logs --tail=100 clickhouse
```

PostgreSQLのデータは、ホスト側の`postgres_data/data/pgdata`に保存します。`.gitkeep`などが置かれたマウントルートとDBデータを分け、`initdb`が空のデータディレクトリーを初期化できるようにしています。既存Composeに`PGDATA`設定がない場合、インストーラーが設定を追加します。旧パス直下に`PG_VERSION`がある場合は、既存データを保護するため自動変更せず停止します。

PostgreSQLが`unhealthy`の場合は、ログで原因を確認してください。`postgres_data`全体を再帰的に`chown`すると、Gitの操作に必要な権限を失うことがあります。既存データを保持するため、ログで対象と原因を確認せずに所有者を変更したり、フォルダーを削除したりしないでください。

ClickHouseのヘルスチェックは起動直後の60秒間を猶予期間とし、`.env`で設定したユーザーとパスワードで接続します。


# 3. 完了メッセージと次の操作（選択範囲）を表示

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
  ./postgres_data   -> /var/lib/postgresql (database files in data/pgdata/)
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

- Open:
  - Langfuse:    http://localhost:3000
  - Open WebUI:  http://localhost:8081
  - Ollama API:  http://localhost:11434

- Open: ※PC_NAME: B760-PRO-RS
  - Langfuse:    http://B760-PRO-RS:3000
  - Open WebUI:  http://B760-PRO-RS:8081
  - Ollama API:  http://B760-PRO-RS:11434

# 4. 各コンテナ接続

## 4.1 ollamaへ接続

> ターミナルで、以下のコマンドにより、docker コンテナ内へ

```bash
# ollama内のbashを起動
docker exec -it ollama bash
```
