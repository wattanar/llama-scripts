#!/bin/bash

# Tested on RAM 32GB / GPU AMD RX 9070 XT 16GB
# Model: https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF

#!/bin/bash

set -euo pipefail

cd ~/llama.cpp/build/bin && ./llama-server \
  --model ~/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf \
  --mmproj ~/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS/mmproj-Qwen4-35B-A3B-BF16.gguf \
  --device Vulkan0 \
  -ngl 999 \
  --n-cpu-moe 9 \
  --load-mode none \
  -ot per_layer_token_embd=CPU \
  -fa on \
  --lazy-mode auto \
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
