# Ollama で Muse Glimmer 1.5 30B (2-bit) ＋ 下書き役 (DFlash-2) を作成する方法

[Ollama](https://ollama.com/) の `Modelfile` にある `DRAFT` 命令（および `draft_num_predict` パラメータ）を使うと、2-bit 量子化した **Muse Glimmer 1.5 30B** をメインモデルにしつつ、**DFlash-2** ドラフトモデルを下書き役として組み込んだカスタムモデル（投機的デコーディング / Speculative Decoding 構成）を作成できます。

> **前提条件**
> * Ollama が **v0.40.25 以降**（Muse Glimmer 1.5 および DFlash-2 対応版）に更新されていること（最新リリースは [Ollama GitHub Releases](https://github.com/ollama/ollama/releases) を参照）。
> * メインモデル（2-bit）約 10〜11 GB ＋ DFlash-2 ドラフトモデル 約 1.9 GB ＋ KV キャッシュ分のメモリ（VRAM / 統合メモリ）が確保できること。

---

## 1. 必要な GGUF ファイルを用意する

[Hugging Face](https://huggingface.co/models) などから、以下の 2 つの GGUF ファイルをダウンロードし、任意の作業ディレクトリ（例：`~/muse-glimmer-2bit`）に配置します。

1. **メインモデル（2-bit 量子化）**
   * 例：`Muse-Glimmer-1.5-30B-IQ2_M.gguf`（または `UD-IQ2_XXS` 等）
   * 配布元の例：[Hugging Face（AtomicChat / bartowski / unsloth 等のリポジトリ検索）](https://huggingface.co/models?search=Muse-Glimmer-1.5-30B-GGUF)
2. **下書き役モデル（DFlash-2 ドラフト）**
   * 例：`Muse-Glimmer-1.5-DFlash-2-Q8_0.gguf`（約 1.9 GB / `arch: dflash`）
   * メインモデルと同じ配布元のリポジトリから取得するのが確実です。
3. **（任意）画像入力用プロジェクタ**
   * Vision 機能を使いたい場合のみ、`mmproj-Muse-Glimmer-1.5-30B-BF16.gguf`（または F16）もダウンロードします。

```bash
mkdir -p ~/muse-glimmer-2bit
cd ~/muse-glimmer-2bit
# ここに上記の .gguf ファイルを配置
```

---

## 2. Modelfile を作成する

作業ディレクトリ内に `Modelfile` という名前のファイルを作成し、以下の内容を記述します（構文の基本は [Ollama Modelfile ドキュメント](https://github.com/ollama/ollama/blob/main/docs/modelfile.md) を参照）。

```dockerfile
# メインモデル（2-bit 量子化 GGUF）
FROM ./Muse-Glimmer-1.5-30B-IQ2_M.gguf

# 下書き役（DFlash-2 ドラフトモデル）
DRAFT ./Muse-Glimmer-1.5-DFlash-2-Q8_0.gguf

# 画像入力を使う場合のみコメントアウトを解除
# ADAPTER ./mmproj-Muse-Glimmer-1.5-30B-BF16.gguf

# 推奨のサンプリング設定
PARAMETER temperature 1.0
PARAMETER top_k 64
PARAMETER top_p 0.95

# コンテキスト長（VRAM に合わせて調整）
PARAMETER num_ctx 8192

# 下書き役が一度に先読みする最大トークン数（任意：通常は 5〜7 前後）
PARAMETER draft_num_predict 7
```

### パラメータのポイント
* **`DRAFT`**: Ollama のバックエンド（llama-server 経由）にドラフトモデルを渡す命令です。`dflash` アーキテクチャの GGUF を指定すると投機的デコーディングが有効になります。
* **`draft_num_predict`**: 1 ステップで下書き役が提案するトークン数です。コード生成や定型文では大きめ（`7` など）が効きやすいですが、自由な文章生成では `3〜5` に下げたほうが速い場合があります。`0` にすると下書き役をオフにできます。
* **`num_ctx`**: 2-bit 量子化は主に 8GB〜12GB VRAM 等の省メモリ環境で使われることが多いため、まずは `8192` 程度から試すのが安全です。

---

## 3. モデルを作成して実行する

`Modelfile` を置いたディレクトリで `ollama create` を実行し、任意のモデル名（例：`muse-glimmer-1.5:2bit-dflash`）を登録します。

```bash
ollama create muse-glimmer-1.5:2bit-dflash -f Modelfile
```

作成が完了したら、通常の Ollama モデルと同じように起動できます。

```bash
# 推論（思考モード）ありで起動
ollama run muse-glimmer-1.5:2bit-dflash

# 応答速度を優先して思考モードをオフにする場合
ollama run muse-glimmer-1.5:2bit-dflash --think=false
```

---

## 4. トラブルシューティング・補足

* **`DRAFT` 命令が認識されない / エラーが出る場合**
  * Ollama のバージョンが古い可能性があります。[Ollama 公式サイト](https://ollama.com/download) または GitHub から最新バージョンへアップデートしてください。
  * また、`DRAFT` は公式 Modelfile リファレンスに明記されていない内部サポート命令のため、ビルドや環境によっては期待通りに動作しないことがあります。
* **より確実に DFlash-2 の設定を制御したい場合**
  * KV キャッシュの量子化（`--cache-type-k q4_0 --cache-type-v q4_0`）や `--spec-type draft-dflash2` を明示的に指定して速度を追い込みたい場合は、Ollama ではなく [llama.cpp](https://github.com/ggml-org/llama.cpp) の `llama-server` を直接起動する構成のほうが確実です。

```bash
# 参考：llama-server で直接起動する例
./llama-server \
  -m ./Muse-Glimmer-1.5-30B-IQ2_M.gguf \
  -md ./Muse-Glimmer-1.5-DFlash-2-Q8_0.gguf \
  --spec-type draft-dflash2 \
  -c 8192 -ngl 99 -fa on \
  --cache-type-k q4_0 --cache-type-v q4_0 \
  --temp 1.0 --top-p 0.95 --top-k 64 \
  --jinja --host 127.0.0.1 --port 8080
```

---

## 参考リンク
* [Ollama 公式サイト](https://ollama.com/)
* [Ollama ダウンロードページ](https://ollama.com/download)
* [Ollama GitHub Releases](https://github.com/ollama/ollama/releases)
* [Ollama Modelfile ドキュメント](https://github.com/ollama/ollama/blob/main/docs/modelfile.md)
* [llama.cpp（GitHub）](https://github.com/ggml-org/llama.cpp)
* [Hugging Face: Muse-Glimmer-1.5-30B-GGUF 検索](https://huggingface.co/models?search=Muse-Glimmer-1.5-30B-GGUF)