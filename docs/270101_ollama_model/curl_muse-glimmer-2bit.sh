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