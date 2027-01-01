# 270101_ollama_model.md

---
# おすすめモデル比較一覧表

| モデル名（Ollamaタグ） | サイズ目安 | 最大コンテキスト | 主な得意分野 | 24GB VRAMでの動作感 |
| :--- | :--- | :--- | :--- | :--- |
| **`qwen3.8:27b`** | 約18GB | 256K | 汎用・日本語・画像入力・開発 | VRAM内に収まり快適（100% GPU） |
| **`gemma4:26b`** | 約16〜19GB | 256K | 日本語文章生成・要約・翻訳 | VRAM内に収まり快適（100% GPU） |
| **`llm-jp-4.2-8b-thinking`** | 約5〜6GB | — | 国産モデル・日本語知識・STEM推論 | 非常に軽量・爆速（100% GPU） |
| **`qwen3-coder:30b`** | 約19GB | 256K | コーディング全般（MoE高速生成） | VRAM内に収まり高速（100% GPU） |
| **`devstral-small-2:24b`** | 約15〜17GB | 384K | 開発エージェント・複数ファイル編集 | コンテキストに余裕あり（100% GPU） |
| **`gpt-oss:20b`** | 約14GB | 128K | ツール呼び出し・軽量エージェント | 非常に軽く長時間文脈向き |
| **`qwen4:35b-a3b`** | 約36〜37GB | 1M | 最新世代の推論・超長文処理 | VRAM＋RAM併用（速度はやや低下） |

[参考_261229_ollama_rtx3060x2_models_and_config.md](../261228/261229_ollama_rtx3060x2_models_and_config.md)


# 1. 汎用・日本語性能重視

## 1.1 lm-jp-4.2-8b-thinking（Hugging Face GGUF経由で利用）

> ollama pull ※ollama createを使用しない場合

```bash
ollama pull hf.co/llm-jp/llm-jp-4.2-8b-thinking-GGUF:Q4_K_M
```

<BR>

> Modelfile.llmjp

```dockerfile
FROM hf.co/llm-jp/llm-jp-4.2-8b-thinking-gguf:Q4_K_M

# 軽量モデルのため64Kまで広げてもVRAMに十分な余裕あり
PARAMETER num_ctx 65536
PARAMETER temperature 0.6
```

<BR>

> ollama create ※ollama createを使用して詳細にモデル作成

```bash
ollama create llm-jp-4.2-8b-64k -f Modelfile.llmjp
```

## 1.2 Muse-Glimmer-1.5-30B_2bit

[270101_OllamaでMuseGlimmer1.5_30B(2-bit)＋下書き役(DFlash-2)を作成する方法.md](./270101_OllamaでMuseGlimmer1.5_30B(2-bit)＋下書き役(DFlash-2)を作成する方法.md)

> curlでGGUFファイルを入手
> ※[curl_muse-glimmer-2bit.sh](./curl_muse-glimmer-2bit.sh)と同じ

```bash
#!/bin/bash

# 作業ディレクトリの作成と移動
mkdir -p ~/muse-glimmer-2bit && cd ~/muse-glimmer-2bit

# 1. 本体モデル (IQ2_M / 約9.85GB)
curl -L -C - -o Muse-Glimmer-1.5-30B-IQ2_M.gguf \
  https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-GGUF/resolve/main/Muse-Glimmer-1.5-30B-IQ2_M.gguf

# 2. DFlash-2 ドラフター (Q8_0 / 約2.96GB)
curl -L -C - -o dflash-Muse-Glimmer-1.5-30B-Q8_0.gguf \
  https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF/resolve/main/dflash-Muse-Glimmer-1.5-30B-Q8_0.gguf

# 3. 画像入力 ( / 約3.85GB)

curl -L -C - -o mmproj-Muse-Glimmer-1.5-30B-BF16.gguf \
  https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF/resolve/main/mmproj-Muse-Glimmer-1.5-30B-Uncensored-BF16.gguf
```

<BR>

> Modelfile.Muse　※ollama createを使用して詳細にモデル作成

```Makefile
# メインモデル（2-bit 量子化 GGUF）
FROM ./Muse-Glimmer-1.5-30B-IQ2_M.gguf

# 下書き役（DFlash-2 ドラフトモデル）
DRAFT ./Muse-Glimmer-1.5-DFlash-2-Q8_0.gguf

# 画像入力を使う場合のみコメントアウトを解除
ADAPTER ./mmproj-Muse-Glimmer-1.5-30B-BF16.gguf

# Meta 推奨のサンプリング設定
PARAMETER temperature 1.0
PARAMETER top_k 64
PARAMETER top_p 0.95

# コンテキスト長（VRAM に合わせて調整）
# PARAMETER num_ctx 8192
# PARAMETER num_ctx 16384
PARAMETER num_ctx 32678

# 下書き役が一度に先読みする最大トークン数（任意：通常は 5〜7 前後）
PARAMETER draft_num_predict 7
```

<BR>

> ollama create

```bash
ollama create muse-glimmer-1.5-30B-IQ2_-dflash -f Modelfile.Muse
```

---

# 2. コーディング・開発エージェント重視（VS Code / エディタ連携など）

## 2.1 qwen3-coder:30b

> ollama pull ※ollama createを使用しない場合

```bash
ollama pull qwen3-coder:30b
```

<BR>

> Modelfile.coder　※ollama createを使用して詳細にモデル作成

```dockerfile
FROM qwen3-coder:30b

# モデル本体が大きいため16Kに抑えて100% GPU動作を死守
PARAMETER num_ctx 16384
# コーディング向けにランダム性を抑えた設定
PARAMETER temperature 0.2
PARAMETER top_p 0.95
```

<BR>

> ollama create

```bash
ollama create qwen3-coder-16k -f Modelfile.coder
```
