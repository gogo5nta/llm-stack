# Makefile
# update: 2026/12/30 20:20JST
# version: 0.0.1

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

# ollamaモデルの指定（デフォルト: qwen3.5）
# MODEL ?= qwen3.5
MODEL ?= qwen3.5

.PHONY: help up down restart ps logs logs-service config pull model-status health update-ca clean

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

dps: ## 起動中のコンテナ一覧を簡易表示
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

pull: ## Ollamaモデルを取得 (例: make pull MODEL=qwen3.5)
	docker exec -it ollama ollama pull $(MODEL)

model-status: ## Ollamaにロード・保存されているモデル一覧を確認
	docker exec -it ollama ollama list

model-ps: ## Ollamaにロードされているモデルの状態を確認
	docker exec -it ollama ollama ps

health: ## 各サービス (Ollama / Open WebUI / Langfuse) の疎通確認
	@echo "--- Ollama (11434) ---"
	@curl -sf http://localhost:11434/api/tags >/dev/null && echo "OK" || echo "NG"
	@echo "--- Open WebUI (8080) ---"
	@curl -sf http://localhost:8080 >/dev/null && echo "OK" || echo "NG"
	@echo "--- Langfuse (3000) ---"
	@curl -sf http://localhost:3000/api/public/health >/dev/null && echo "OK" || echo "NG"

update-ca: ## [プロキシ環境向け] Ollamaコンテナ内の社内ルート証明書を更新して再起動
	docker exec -it ollama update-ca-certificates
	$(COMPOSE) restart ollama

clean: ## コンテナとボリュームを完全削除（確認あり）
	@read -p "すべてのコンテナとデータ(Ollama/DB等)を削除しますか？ [y/N]: " ans; \
	if [ "$$ans" = "y" ] || [ "$$ans" = "Y" ]; then \
		$(COMPOSE) down -v; \
	else \
		echo "キャンセルしました。"; \
	fi