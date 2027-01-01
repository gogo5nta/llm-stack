# Ollama で Muse Glimmer 1.5 30B (2-bit) ＋ 下書き役 (DFlash-2) を作成する方法

Ollama の `Modelfile` にある `DRAFT` 命令（および `draft_num_predict` パラメータ）を使うと、2-bit 量子化した **Muse Glimmer 1.5 30B** をメインモデルにしつつ、公式・コミュニティで配布されている **DFlash-2** ドラフトモデルを下書き役として組み込んだカスタムモデルを作成できます。

> **前提条件**
> * Ollama が **v0.40.25 以降**（Muse Glimmer 1.5 および DFlash-2 対応版）に更新されていること。
> * メインモデル（2-bit）約 10〜11 GB ＋ DFlash-2 ドラフトモデル 約 1.9 GB ＋ KV キャッシュ分のメモリ（VRAM / 統合メモリ）が確保できること。

---

## 1. 必要なGGUFファイルを用意

Hugging Face などから、以下の 2 つの GGUF ファイルをダウンロードし、任意の作業ディレクトリ（例：`~/muse-glimmer-2bit`）に配置します。

1. **メインモデル（2-bit 量子化）**
   * 例：`Muse-Glimmer-1.5-30B-IQ2_M.gguf`（または `UD-IQ2_XXS` 等）
   * 配布元の例：Hugging Face の `AtomicChat/Muse-Glimmer-1.5-30B-GGUF` や `bartowski` / `unsloth` のリポジトリ

2. **下書き役モデル（DFlash-2 ドラフト）**
   * 例：`Muse-Glimmer-1.5-DFlash-2-Q8_0.gguf`（約 1.9 GB / `arch: dflash`）
   * メインモデルと同じ配布元のリポジトリから取得するのが確実です。

3. **（任意）画像入力用プロジェクタ**
   * Vision 機能を使いたい場合のみ、`mmproj-Muse-Glimmer-1.5-30B-BF16.gguf`（または F16）もダウンロードします。

## 1.1 hfでGGUFファイルを入手

```bash
#!/bin/bash

# 作業ディレクトリの作成と移動
mkdir -p ~/muse-glimmer-2bit && cd ~/muse-glimmer-2bit

# 2ファイルをまとめて指定フォルダ（./models）へダウンロード
hf download AtomicChat/Muse-Glimmer-1.5-30B-GGUF \
  Muse-Glimmer-1.5-30B-IQ2_M.gguf \
  dflash-Muse-Glimmer-1.5-30B-Q8_0.gguf \
  mmproj-Muse-Glimmer-1.5-30B-BF16.gguf \  
  --local-dir ./models
```

• hf コマンドが入っていない場合。 pip install -U huggingface_hub または uvx hf download ... で実行できます。
• キャッシュディレクトリへ保存する場合。 --local-dir ./models を省略すると ~/.cache/huggingface/hub 配下に保存されます。

## 1.2 curlでGGUFファイルを入手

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

### 1.2.1 `curl -L -C - -o` コマンド解説

`curl -L -C - -o Muse-Glimmer-1.5-30B-IQ2_M.gguf` は、大容量のAIモデルファイルを途中再開（レジューム）を有効にしながら、指定したファイル名でダウンロードするためのコマンドです。

### 1.2.2 コマンド・オプション一覧

| コマンド / オプション | 意味・役割 | 補足（なぜ必要か） |
|---|---|---|
| **`curl`** | URLを指定してデータをダウンロード・転送するコマンド | LinuxやmacOS、Windowsのターミナルで標準的に使われます。 |
| **`-L`** (`--location`) | リダイレクト（転送）先に自動で追従する | Hugging Faceなどのモデル配布サイトでは、実体ファイルが別のCDNサーバーへ転送されることが多いため必須です。 |
| **`-C -`** (`--continue-at -`) | ダウンロードが途中で切れた場合、続きから再開する | 数GB〜数十GBあるGGUFファイルのダウンロード中に通信が途切れても、最初からやり直さずに済みます。 |
| **`-o`** (`--output`) | 保存するファイル名を指定する | このオプションがないと、ダウンロードしたバイナリデータがターミナル画面に直接表示されてしまいます。 |
| **`Muse-Glimmer-1.5-30B-IQ2_M.gguf`** | ローカルに保存する際のファイル名 | 実際に実行する際は、この後ろにダウンロード元のURLをスペースで区切って記述します。 |

### 1.2.3 実際の実行例

コマンドの末尾に実際のダウンロードURL（`https://...`）を付けて実行します。

```bash
curl -L -C - -o Muse-Glimmer-1.5-30B-IQ2_M.gguf "https://huggingface.co..."
```

### 1.2.4 参考リンク

* [curl 公式ドキュメント (Manpage)](https://curl.se)

<BR>

## 1.3 参考

[huggingface: Muse-Glimmer-1.5-30B-GGUF](https://huggingface.co/models?search=Muse-Glimmer-1.5-30B-GGUF)

[atomic.chat: Muse Glimmer 1.5 30Bをローカルで実行する方法：GGUF、ハードウェア、ベンチマーク](https://atomic.chat/ja/blog/guides/how-to-run-muse-glimmer-1-5-30b-locally)

[atomic.chat: Muse-Glimmer-1.5-30B-IQ2_M.gguf](https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-GGUF/blob/main/Muse-Glimmer-1.5-30B-IQ2_M.gguf)

[atomic.chat: dflash-Muse-Glimmer-1.5-30B-Q8_0.gguf](https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF/resolve/main/dflash-Muse-Glimmer-1.5-30B-Q8_0.gguf)

---

# 2. Modelfile を作成する
作業ディレクトリ内に Modelfile という名前のファイルを作成し、以下の内容を記述します。

```Makefile
# メインモデル（2-bit 量子化 GGUF）
FROM ./Muse-Glimmer-1.5-30B-IQ2_M.gguf

# 下書き役（DFlash-2 ドラフトモデル）
DRAFT ./Muse-Glimmer-1.5-DFlash-2-Q8_0.gguf

# 画像入力を使う場合のみコメントアウトを解除（※現在のOllamaバージョン(0.40.26)ではアダプター機能が制限されているため通常はコメントアウト）
# 参考: [LoRAアダプタのGGUF変換とOllamaでの ADAPTER 動的適用](https://qiita.com/yam_dev/items/190371437a941a0fef0d)
# ADAPTER ./mmproj-Muse-Glimmer-1.5-30B-BF16.gguf

# Meta 推奨のサンプリング設定
PARAMETER temperature 1.0
PARAMETER top_k 64
PARAMETER top_p 0.95

# コンテキスト長（VRAM に合わせて調整）
PARAMETER num_ctx 8192

# 下書き役が一度に先読みする最大トークン数（任意：通常は 5〜7 前後）
PARAMETER draft_num_predict 7
```

パラメータのポイント
- DRAFT: Ollama のバックエンド（llama-server 経由）にドラフトモデルを渡す命令です。dflash アーキテクチャの GGUF を指定すると投機的デコーディングが有効になります。

- draft_num_predict: 1 ステップで下書き役が提案するトークン数です。コード生成や定型文では大きめ（7 など）が効きやすいですが、自由な文章生成では 3〜5 に下げたほうが速い場合があります。0 にすると下書き役をオフにできます。

- num_ctx: 2-bit 量子化は主に 8GB〜12GB VRAM 等の省メモリ環境で使われることが多いため、まずは 8192 程度から試すのが安全です。

--- 

# 3. モデルを作成して実行する

Modelfile を置いたディレクトリで ollama create を実行し、任意のモデル名（例：muse-glimmer-1.5:2bit-dflash）を登録します。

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

# 4. トラブルシューティング・補足

DRAFT 命令が認識されない / エラーが出る場合

Ollama のバージョンが古い可能性があります。最新バージョンへアップデートしてください。

また、DRAFT は公式 Modelfile リファレンスに明記されていない内部サポート命令のため、ビルドや環境によっては期待通りに動作しないことがあります。

より確実に DFlash-2 の設定を制御したい場合

KV キャッシュの量子化（--cache-type-k q4_0 --cache-type-v q4_0）や --spec-type draft-dflash2 を明示的に指定して速度を追い込みたい場合は、Ollama ではなく llama.cpp の llama-server を直接起動する構成のほうが確実です。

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
