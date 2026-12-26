#!/bin/bash
# Muse-Glimmer 30B (dense, IQ3_XXS + Q8_0 vision) on RX 9070 XT (16 GiB VRAM) / Ryzen 5 5600.
# Tuned for single-user interactive use: 32K ctx by default (override CTX=65536 or 131072),
# q8 KV (KV is tiny due to sliding-window attention, so keep quality), --fit keeps VRAM headroom.
# Usage: CTX=65536 ./muse-glimmer-30b.sh   |   HOST=0.0.0.0 PORT=8081 ./muse-glimmer-30b.sh

set -euo pipefail

LLAMA_BIN="${LLAMA_BIN:-$HOME/llama.cpp/build/bin/llama-server}"
MODEL_DIR="${MODEL_DIR:-$HOME/models/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS}"

CTX="${CTX:-131072}"                 # prompt+reply budget; 131072 only if you really need it
BATCH="${BATCH:-2048}"             # logical batch (prefill chunking)
UBATCH="${UBATCH:-512}"           # physical batch: 1024 costs ~450 MiB extra compute buffers
KV_K="${KV_K:-q8_0}"
KV_V="${KV_V:-q8_0}"             # try q4_0 for V only if VRAM gets tight (K stays q8_0)
IMAGE_MAX_TOKENS="${IMAGE_MAX_TOKENS:-1024}"  # was 4096: vision prefill is expensive
HOST="${HOST:-0.0.0.0}"        # was 0.0.0.0 (exposed to LAN); set HOST=0.0.0.0 to share
PORT="${PORT:-8081}"
REASONING_EFFORT="${REASONING_EFFORT:-xhigh}"

exec "$LLAMA_BIN" \
  --model "$MODEL_DIR/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS.gguf" \
  --mmproj "$MODEL_DIR/mmproj-Muse-Glimmer-1.5-30B-Q8_0.gguf" \
  --image-max-tokens "$IMAGE_MAX_TOKENS" \
  --device Vulkan0 \
  --fit on \
  --fit-target 1024 \
  --load-mode mmap \
  -fa on \
  -ctk "$KV_K" \
  -ctv "$KV_V" \
  -c "$CTX" \
  -b "$BATCH" \
  -ub "$UBATCH" \
  -np 1 \
  -t 6 \
  -tb 6 \
  --cache-ram 4096 \
  --reasoning-effort "$REASONING_EFFORT" \
  --jinja \
  --metrics \
  --host "$HOST" \
  --port "$PORT"
