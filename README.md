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