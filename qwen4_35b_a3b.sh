#!/usr/bin/env bash
# Qwen4 35B-A3B (MoE, IQ3_XXS + BF16 vision) on 32 GiB RAM / AMD RX 9070 XT 16 GiB.
# Model: https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF
# MoE tuning: all layers on GPU (-ngl 999) except the first N_CPU_MOE layers'
# experts kept on CPU, per-layer embeddings on CPU, lazy on-demand tensor loading.
# The --model path points at shard 00001; llama.cpp loads the remaining shards
# automatically from the same directory.
# Usage: ./qwen4_35b_a3b.sh [--check|--dry-run|--help]
# All settings are env-overridable; see --help for the full list.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
    cat <<'EOF'
Usage: ./qwen4_35b_a3b.sh [--check|--dry-run|--help]

Environment overrides (defaults in brackets):
  LLAMA_BIN    [~/llama.cpp/build/bin/llama-server]
  MODEL_DIR    [~/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS]
  HOST         [127.0.0.1]   # use 0.0.0.0 only with API_KEY set
  PORT         [8081]
  API_KEY      []             # optional; required if HOST is not loopback
  CTX          [131072]
  BATCH        [4096]
  UBATCH       [1024]
  KV_K, KV_V   [q8_0]
  NGL         [999]          # layers offloaded to GPU
  N_CPU_MOE    [9]          # first N MoE layers' experts kept on CPU
  LOAD_MODE    [none]
  LAZY_MODE    [auto]
  THREADS      []            # unset: llama.cpp default (all cores)
  THREADS_BATCH []          # unset: same as THREADS
  TEMP        [1.0]
  TOP_P       [0.95]
  TOP_K       [20]
  MIN_P       [0]
  DEVICE      [Vulkan0]
EOF
}
USAGE_FN=usage
common_parse_args "$@"

LLAMA_BIN="${LLAMA_BIN:-$HOME/llama.cpp/build/bin/llama-server}"
MODEL_DIR="${MODEL_DIR:-$HOME/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS}"
MODEL_FILE="$MODEL_DIR/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf"
MMPROJ_FILE="$MODEL_DIR/mmproj-Qwen4-35B-A3B-BF16.gguf"

HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8081}"
API_KEY="${API_KEY:-}"
CTX="${CTX:-131072}"
BATCH="${BATCH:-4096}"
UBATCH="${UBATCH:-1024}"
KV_K="${KV_K:-q8_0}"
KV_V="${KV_V:-q8_0}"
NGL="${NGL:-999}"
N_CPU_MOE="${N_CPU_MOE:-9}"
LOAD_MODE="${LOAD_MODE:-none}"
LAZY_MODE="${LAZY_MODE:-auto}"
THREADS="${THREADS:-}"
THREADS_BATCH="${THREADS_BATCH:-$THREADS}"
TEMP="${TEMP:-1.0}"
TOP_P="${TOP_P:-0.95}"
TOP_K="${TOP_K:-20}"
MIN_P="${MIN_P:-0}"
DEVICE="${DEVICE:-Vulkan0}"

# Validate before starting anything.
require_executable "$LLAMA_BIN"
require_file "$MODEL_FILE"
require_file "$MMPROJ_FILE"
require_nonempty HOST "$HOST"
require_port PORT "$PORT"
require_positive_int CTX "$CTX"
require_positive_int BATCH "$BATCH"
require_positive_int UBATCH "$UBATCH"
require_positive_int NGL "$NGL"
require_positive_int N_CPU_MOE "$N_CPU_MOE"
require_nonempty DEVICE "$DEVICE"
require_nonempty LOAD_MODE "$LOAD_MODE"
require_nonempty LAZY_MODE "$LAZY_MODE"
require_choice KV_K "$KV_K" f32 f16 bf16 f8_e4m3 q8_0 q4_0 q4_1 iq4_nl q5_0 q5_1
require_choice KV_V "$KV_V" f32 f16 bf16 f8_e4m3 q8_0 q4_0 q4_1 iq4_nl q5_0 q5_1
# Sampling values must be plain numbers; range-checked loosely here,
# llama.cpp rejects out-of-range values at startup.
for pair in "TEMP:$TEMP" "TOP_P:$TOP_P" "TOP_K:$TOP_K" "MIN_P:$MIN_P"; do
    [[ "${pair#*:}" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "${pair%%:*} must be a number, got: '${pair#*:}'"
done
[[ -z "$THREADS" || "$THREADS" =~ ^[0-9]+$ ]] || die "THREADS must be a positive integer, got: '$THREADS'"
[[ -z "$THREADS_BATCH" || "$THREADS_BATCH" =~ ^[0-9]+$ ]] || die "THREADS_BATCH must be a positive integer, got: '$THREADS_BATCH'"
warn_if_exposed "$HOST" "$API_KEY"

ARGS=(
    --model "$MODEL_FILE"
    --mmproj "$MMPROJ_FILE"
    --device "$DEVICE"
    -ngl "$NGL"
    --n-cpu-moe "$N_CPU_MOE"
    --load-mode "$LOAD_MODE"
    -ot per_layer_token_embd=CPU
    -fa on
    --lazy-mode "$LAZY_MODE"
    -ctk "$KV_K"
    -ctv "$KV_V"
    -c "$CTX"
    -b "$BATCH"
    -ub "$UBATCH"
    -np 1
    --jinja
    --metrics
    --host "$HOST"
    --port "$PORT"
    --temp "$TEMP"
    --top-p "$TOP_P"
    --top-k "$TOP_K"
    --min-p "$MIN_P"
)
[[ -n "$THREADS" ]] && ARGS+=(-t "$THREADS")
[[ -n "$THREADS_BATCH" ]] && ARGS+=(-tb "$THREADS_BATCH")
[[ -n "$API_KEY" ]] && ARGS+=(--api-key "$API_KEY")

print_config LLAMA_BIN "$LLAMA_BIN"
print_config MODEL "$MODEL_FILE"
print_config MMPROJ "$MMPROJ_FILE"
print_config HOST "$HOST"
print_config PORT "$PORT"
print_config CTX "$CTX"
finish_dry_run "$LLAMA_BIN" "${ARGS[@]}"

exec "$LLAMA_BIN" "${ARGS[@]}"
