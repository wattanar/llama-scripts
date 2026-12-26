#!/usr/bin/env bash
# Muse-Glimmer 30B (dense, IQ3_XXS + Q8_0 vision) on RX 9070 XT (16 GiB VRAM) / Ryzen 5 5600.
# Tuned for single-user interactive use: 131072 ctx by default, q8 KV (KV is
# tiny due to sliding-window attention, so keep quality), --fit keeps VRAM headroom.
# Usage: CTX=65536 ./muse-glimmer-30b.sh   |   HOST=127.0.0.1 PORT=8081 ./muse-glimmer-30b.sh
#        ./muse-glimmer-30b.sh --check      # validate + print command, do not start
# All settings are env-overridable; see --help for the full list.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
    cat <<'EOF'
Usage: ./muse-glimmer-30b.sh [--check|--dry-run|--help]

Environment overrides (defaults in brackets):
  LLAMA_BIN    [~/llama.cpp/build/bin/llama-server]
  MODEL_DIR    [~/models/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS]
  HOST         [127.0.0.1]   # use 0.0.0.0 only with API_KEY set
  PORT         [8081]
  API_KEY      []             # optional; required if HOST is not loopback
  CTX          [131072]      # prompt+reply budget
  BATCH        [2048]        # logical batch (prefill chunking)
  UBATCH       [512]         # physical batch: 1024 costs ~450 MiB extra buffers
  KV_K, KV_V   [q8_0]       # try q4_0 for V only if VRAM gets tight
  IMAGE_MAX_TOKENS [1024]   # vision prefill is expensive
  THREADS      [6]
  THREADS_BATCH [6]         # defaults to THREADS when unset
  PARALLEL     [1]
  DEVICE       [Vulkan0]
  FIT          [on]         # --fit on/off
  FIT_TARGET   [1024]       # MiB margin kept free on the device
  LOAD_MODE    [mmap]
  CACHE_RAM    [4096]       # MiB prompt-cache budget
  REASONING_EFFORT [xhigh]
EOF
}
USAGE_FN=usage
common_parse_args "$@"

LLAMA_BIN="${LLAMA_BIN:-$HOME/llama.cpp/build/bin/llama-server}"
MODEL_DIR="${MODEL_DIR:-$HOME/models/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS}"
MODEL_FILE="$MODEL_DIR/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS.gguf"
MMPROJ_FILE="$MODEL_DIR/mmproj-Muse-Glimmer-1.5-30B-Q8_0.gguf"

HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8081}"
API_KEY="${API_KEY:-}"
CTX="${CTX:-131072}"
BATCH="${BATCH:-2048}"
UBATCH="${UBATCH:-512}"
KV_K="${KV_K:-q8_0}"
KV_V="${KV_V:-q8_0}"
IMAGE_MAX_TOKENS="${IMAGE_MAX_TOKENS:-1024}"
THREADS="${THREADS:-6}"
THREADS_BATCH="${THREADS_BATCH:-$THREADS}"
PARALLEL="${PARALLEL:-1}"
DEVICE="${DEVICE:-Vulkan0}"
FIT="${FIT:-on}"
FIT_TARGET="${FIT_TARGET:-1024}"
LOAD_MODE="${LOAD_MODE:-mmap}"
CACHE_RAM="${CACHE_RAM:-4096}"
REASONING_EFFORT="${REASONING_EFFORT:-xhigh}"

# Validate before starting anything.
require_executable "$LLAMA_BIN"
require_file "$MODEL_FILE"
require_file "$MMPROJ_FILE"
require_nonempty HOST "$HOST"
require_port PORT "$PORT"
require_positive_int CTX "$CTX"
require_positive_int BATCH "$BATCH"
require_positive_int UBATCH "$UBATCH"
require_positive_int IMAGE_MAX_TOKENS "$IMAGE_MAX_TOKENS"
require_positive_int THREADS "$THREADS"
require_positive_int THREADS_BATCH "$THREADS_BATCH"
require_positive_int PARALLEL "$PARALLEL"
require_positive_int FIT_TARGET "$FIT_TARGET"
require_positive_int CACHE_RAM "$CACHE_RAM"
require_nonempty DEVICE "$DEVICE"
require_choice KV_K "$KV_K" f32 f16 bf16 f8_e4m3 q8_0 q4_0 q4_1 iq4_nl q5_0 q5_1
require_choice KV_V "$KV_V" f32 f16 bf16 f8_e4m3 q8_0 q4_0 q4_1 iq4_nl q5_0 q5_1
require_choice FIT "$FIT" on off
require_choice REASONING_EFFORT "$REASONING_EFFORT" default minimal low medium high xhigh max
warn_if_exposed "$HOST" "$API_KEY"

ARGS=(
    --model "$MODEL_FILE"
    --mmproj "$MMPROJ_FILE"
    --image-max-tokens "$IMAGE_MAX_TOKENS"
    --device "$DEVICE"
    --fit "$FIT"
    --fit-target "$FIT_TARGET"
    --load-mode "$LOAD_MODE"
    -fa on
    -ctk "$KV_K"
    -ctv "$KV_V"
    -c "$CTX"
    -b "$BATCH"
    -ub "$UBATCH"
    -np "$PARALLEL"
    -t "$THREADS"
    -tb "$THREADS_BATCH"
    --cache-ram "$CACHE_RAM"
    --reasoning-effort "$REASONING_EFFORT"
    --jinja
    --metrics
    --host "$HOST"
    --port "$PORT"
)
[[ -n "$API_KEY" ]] && ARGS+=(--api-key "$API_KEY")

print_config LLAMA_BIN "$LLAMA_BIN"
print_config MODEL "$MODEL_FILE"
print_config MMPROJ "$MMPROJ_FILE"
print_config HOST "$HOST"
print_config PORT "$PORT"
print_config CTX "$CTX"
finish_dry_run "$LLAMA_BIN" "${ARGS[@]}"

exec "$LLAMA_BIN" "${ARGS[@]}"
