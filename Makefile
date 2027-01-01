# Makefile
# update: 2027/01/01 22:00JST
# version: 0.0.3

SHELL := /bin/bash
.DEFAULT_GOAL := help

# 環境の切り替え（デフォルト: home / プロキシ環境: ENV=proxy）
ENV ?= home
ifeq ($(ENV),proxy)
	ENV_FILE := .env.proxy
else
	ENV_FILE := .env
endif

# Docker Composeコマンドの定義
COMPOSE := docker compose --env-file $(ENV_FILE)

# ollamaコンテナの名前
OLLAMA_CONTAINER_NAME := ollama

# ollamaモデルの指定（デフォルト: qwen3.5）
MODEL ?= qwen3.5

# open webuiコンテナの名前
OPEN_WEBUI_CONTAINER_NAME := open-webui

# langfuseコンテナの名前
LANGFUSE_CONTAINER_NAME := langfuse

.PHONY: help up down stop restart ps ps_simple logs logs-service config ollama ollama_bash ollama_pull ollama_list ollama_ps health update-ca clean

# --- docker compose コマンド ---

help: ## 利用可能なコマンド一覧を表示
	@grep -hE '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-16s\033[0m %s\n", $$1, $$2}'

up: ## コンテナをバックグラウンドで起動 (例: make up ENV=proxy)
	@echo "Using env file: $(ENV_FILE)"
	$(COMPOSE) up -d

down: ## コンテナを停止・削除
	$(COMPOSE) down

stop: ## コンテナを停止
	$(COMPOSE) stop

restart: ## コンテナを再起動
	$(COMPOSE) restart

ps: ## 起動中のコンテナ一覧と状態を表示
	$(COMPOSE) ps

ps_simple: ## 起動中のコンテナ一覧を簡易表示
	docker ps --format "table {{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"

logs: ## 全サービスまたは指定サービスのログを表示 (例: make logs S=ollama)
	$(COMPOSE) logs -f $(S)

logs-service: ## 必須引数付きで特定サービスのログを表示 (例: make logs-service svc=langfuse-web)
ifndef svc
	$(error 引数 svc が指定されていません。例: make logs-service svc=ollama)
endif
	$(COMPOSE) logs -f $(svc)

config: ## 展開後の docker compose 設定を確認
	$(COMPOSE) config

# --- ollama関連 ---

ollama: ## Ollamaコンテナに対して任意のollamaコマンドを実行 (例: make ollama args="run qwen3.5")
	docker exec -it $(OLLAMA_CONTAINER_NAME) ollama $(args)

ollama_bash: ## Ollamaコンテナにbashでログイン
	docker exec -it $(OLLAMA_CONTAINER_NAME) bash

ollama_pull: ## Ollamaモデルを取得 (例: make ollama_pull MODEL=qwen3.5)
	docker exec -it $(OLLAMA_CONTAINER_NAME) ollama pull $(MODEL)

ollama_list: ## Ollamaにロード・保存されているモデル一覧を確認
	docker exec -it $(OLLAMA_CONTAINER_NAME) ollama list

ollama_ps: ## Ollamaにロードされているモデルの状態を確認
	docker exec -it $(OLLAMA_CONTAINER_NAME) ollama ps

# --- その他 ---

health: ## 各サービス (Ollama / Open WebUI / Langfuse) の疎通確認
	@echo "--- Ollama (11434) ---"
	@curl -sf http://localhost:11434/api/tags >/dev/null && echo "OK" || echo "NG"
	@echo "--- Open WebUI (8080) ---"
	@curl -sf http://localhost:8080 >/dev/null && echo "OK" || echo "NG"
	@echo "--- Langfuse (3000) ---"
	@curl -sf http://localhost:3000/api/public/health >/dev/null && echo "OK" || echo "NG"

update-ca: ## [プロキシ環境向け] Ollamaコンテナ内の社内ルート証明書を更新して再起動
	docker exec -it $(OLLAMA_CONTAINER_NAME) update-ca-certificates
	$(COMPOSE) restart $(OLLAMA_CONTAINER_NAME)

clean: ## コンテナとボリュームを完全削除（確認あり）
	@read -p "すべてのコンテナとデータ(Ollama/DB等)を削除しますか？ [y/N]: " ans; \
	if [ "$$ans" = "y" ] || [ "$$ans" = "Y" ]; then \
		$(COMPOSE) down -v; \
	else \
		echo "キャンセルしました。"; \
	fi