# 270102_vscode_copilot_agent_ollama_langfuse_trace.md

VS Code（GitHub Copilot Chat Agent）× Ollama × Langfuse トレース構築ガイド

VS CodeのGitHub Copilot Chat（Agentモード）からローカルのOllamaを利用する際、Docker Composeで構築した LiteLLM Proxy を中継サーバーとして間に挟むことで、プロンプト・応答・トークン消費量・ツール呼び出し（Tool Calls）の履歴をすべて自動で Langfuse に記録できます。


--------------------------------------------------------------------------------

1. システム構成と通信フロー

VS CodeとOllamaにはLangfuseへ直接トレースデータを送信する機能が標準搭載されていないため、OpenAI互換のAPIゲートウェイであるLiteLLM ProxyをDockerネットワーク内に配置して通信を中継します。

Docker内部通信のポイント: コンテナ間は localhost ではなく、Docker Composeで定義されたサービス名（ollama や langfuse-web）を使って通信します。

Agentモードの記録: Agentモードの自律タスクで発生する複数回の推論ステップやツール呼び出し引数も、LiteLLM Proxy経由でLangfuseの「Traces」画面に時系列で記録されます。


--------------------------------------------------------------------------------

2. LiteLLM Proxy 設定ファイル（litellm_config.yaml）の作成

既存の docker-compose.yml と同じディレクトリに、以下の内容で litellm_config.yaml を作成します。

## 設定のポイント

ollama_chat/ プレフィックス: 通常の ollama/（/api/generate）ではなく ollama_chat/（/api/chat）を指定することで、チャット形式およびTool Calling（関数呼び出し）の応答精度が向上します。

対応モデルの選定: Agentモードを機能させるには、qwen3-coder:30b や devstral-small-2:24b など、Tool Callingに対応したモデルを指定してください。


--------------------------------------------------------------------------------

3. docker-compose.yml への LiteLLM サービス追加

OllamaとLangfuseが稼働している docker-compose.yml の services: セクションに、litellm コンテナを追記します。

※OllamaとLangfuseを別々の docker-compose.yml で管理している場合は、networks: セクションで共通の外部ブリッジネットワークを指定し、3つのコンテナが相互に名前解決できるように構成してください。

## コンテナの起動コマンド

起動後、http://localhost:4000/v1/models にアクセス（または curl http://localhost:4000/v1/models を実行）し、ollama-agent が返却されれば中継プロキシの準備は完了です。


--------------------------------------------------------------------------------

4. VS Code（GitHub Copilot Chat）側の BYOK 設定

VS CodeのBYOK（Bring Your Own Key）機能を使い、カスタムエンドポイントとしてLiteLLM Proxyを登録します。

VS Codeのチャットパネル上部にあるモデルピッカーを開き、「Manage Language Models」（またはコマンドパレットから Chat: Manage Language Models）を選択します。

「Add Models」 ➔ 「Custom Endpoint」 を選択し、API種別で 「Chat Completions」 を選びます。

画面に表示される入力欄または chatLanguageModels.json で、以下のように設定します。

API Key: 認証プロンプトが表示された場合は、任意のダミー文字列（例: sk-dummy）を入力します。

toolCalling: true の必須設定: Agentモードでファイル検索・編集やターミナルコマンド実行ツールを使わせるため、必ず toolCalling を true に設定してください。また、maxInputTokens はOllama側で確保しているコンテキスト長（num_ctx）に合わせて調整します。


--------------------------------------------------------------------------------

5. 連携アプローチの比較


--------------------------------------------------------------------------------

6. 参考ドキュメント・公式リンク

Open Source Observability for LiteLLM Proxy - Langfuse Docs

Langfuse Tracing for LiteLLM: Setup - LiteLLM Docs

Ollama with LiteLLM: OpenAI-Compatible API - LiteLLM Docs

GitHub Copilot用の独自のキーを持ち込む（BYOK） - GitHub Docs

GitHub Copilot BYOK：VS CodeとCLIの設定 - Ofox
