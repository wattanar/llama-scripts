#!/bin/bash

# Tested on RAM 32GB GPU AMD RX 9070XT 16GB

set -euo pipefail

cd ~/llama.cpp/build/bin && ./llama-server \
  --model ~/models/Qwen4-35B-A3B-UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf \
  --device Vulkan0 \
  -ngl 99 \
  --n-cpu-moe 25 \
  --load-mode none \
  --lazy-mode on \
  -ot per_layer_token_embd=CPU \
  -fa on \
  -ctk q8_0 \
  -ctv q8_0 \
  -c 131072 \
  -b 4096 \
  -ub 1024 \
  -np 1 \
  --jinja \
  --host 0.0.0.0 \
  --port 8081 \
  --temp 1.0 \
  --top-p 0.95 \
  --top-k 20 \
  --min-p 0
