#!/usr/bin/env bash
# Qwen4 35B-A3B (MoE, UD-Q4_K_XL + optional BF16 vision) on 32 GiB RAM / AMD RX 9070 XT 16 GiB.
# Model: https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF (UD-Q4_K_XL)
# MoE tuning: all layers on GPU (-ngl 99) except the first N_CPU_MOE layers'
# experts kept on CPU, per-layer embeddings on CPU, lazy on-demand tensor loading.
# Reserve VRAM for active experts rather than the vision projector. Keep mmap
# for lazy embeddings and let the CPU handle misses once the MoE cache fills.
# The --model path points at shard 00001; llama.cpp loads the remaining shards
# automatically from the same directory.
# Usage: ./qwen4_35b_a3b_q4_k_xl.sh [--check|--dry-run|--help]
# All settings are env-overridable; see --help for the full list.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
    cat <<'EOF'
Usage: ./qwen4_35b_a3b_q4_k_xl.sh [--check|--dry-run|--help]

Environment overrides (defaults in brackets):
  LLAMA_BIN    [~/llama.cpp/build/bin/llama-server]
  MODEL_DIR    [~/models/Qwen4-35B-A3B-UD-Q4_K_XL]
  HOST         [127.0.0.1]   # use 0.0.0.0 only with API_KEY set
  PORT         [8081]
  API_KEY      []             # optional; required if HOST is not loopback
  CTX          [131072]      # full context for one slot
  BATCH        [4096]
  UBATCH       [2048]        # amortize expert uploads across prompt tokens
  KV_K, KV_V   [q8_0]        # q4_0 halves the KV cache (requires -fa on)
  NGL         [99]          # layers offloaded to GPU
  N_CPU_MOE    [27]          # first N layers' experts on CPU; 30 with GPU vision
  MTP          [1]           # 0 disables the model's two-token draft path
  MOE_CACHE_MIB [256]        # 0 disables GPU expert cache
  LOAD_MODE    [mmap]
  LAZY_MODE    [on]          # auto for non-mmap loading modes
  THREADS      [6]           # physical cores on Ryzen 5 5600
  THREADS_BATCH []          # unset: same as THREADS
  TEMP        [1.0]
  TOP_P       [0.95]
  TOP_K       [20]
  MIN_P       [0]
  DEVICE      [ROCm0]       # HIP; also tested Vulkan0 without expert cache
  MMPROJ      [1]           # 0 = text only
  MMPROJ_GPU  [0]           # 1 = faster image processing, fewer GPU experts
  CACHE_REUSE [0]           # KV shifting; unsupported with vision
EOF
}
USAGE_FN=usage
common_parse_args "$@"

LLAMA_BIN="${LLAMA_BIN:-$HOME/llama.cpp/build/bin/llama-server}"
MODEL_DIR="${MODEL_DIR:-$HOME/models/Qwen4-35B-A3B-UD-Q4_K_XL}"
MODEL_FILE="$MODEL_DIR/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf"
MMPROJ_FILE="$MODEL_DIR/mmproj-Qwen4-35B-A3B-BF16.gguf"

HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8081}"
API_KEY="${API_KEY:-}"
CTX="${CTX:-131072}"
BATCH="${BATCH:-4096}"
UBATCH="${UBATCH:-2048}"
KV_K="${KV_K:-q8_0}"
KV_V="${KV_V:-q8_0}"
NGL="${NGL:-99}"
MTP="${MTP:-1}"
MOE_CACHE_MIB="${MOE_CACHE_MIB:-256}"
MMPROJ="${MMPROJ:-1}"
MMPROJ_GPU="${MMPROJ_GPU:-0}"
if [[ "$MMPROJ" == 1 && "$MMPROJ_GPU" == 1 ]]; then
    N_CPU_MOE="${N_CPU_MOE:-30}"
else
    N_CPU_MOE="${N_CPU_MOE:-27}"
fi
CACHE_REUSE="${CACHE_REUSE:-0}"
LOAD_MODE="${LOAD_MODE:-mmap}"
if [[ "$LOAD_MODE" == mmap ]]; then
    LAZY_MODE="${LAZY_MODE:-on}"
else
    LAZY_MODE="${LAZY_MODE:-auto}"
fi
THREADS="${THREADS:-6}"
THREADS_BATCH="${THREADS_BATCH:-$THREADS}"
TEMP="${TEMP:-1.0}"
TOP_P="${TOP_P:-0.95}"
TOP_K="${TOP_K:-20}"
MIN_P="${MIN_P:-0}"
DEVICE="${DEVICE:-ROCm0}"

# Validate before starting anything.
require_executable "$LLAMA_BIN"
require_file "$MODEL_FILE"
if [[ "$MMPROJ" == "1" ]]; then
    require_file "$MMPROJ_FILE"
fi
require_nonempty HOST "$HOST"
require_port PORT "$PORT"
require_positive_int CTX "$CTX"
require_positive_int BATCH "$BATCH"
require_positive_int UBATCH "$UBATCH"
require_positive_int NGL "$NGL"
require_positive_int N_CPU_MOE "$N_CPU_MOE"
require_choice MMPROJ "$MMPROJ" 0 1
require_choice MMPROJ_GPU "$MMPROJ_GPU" 0 1
require_choice MTP "$MTP" 0 1
# 0 is allowed here (it disables the feature).
[[ "$CACHE_REUSE" =~ ^[0-9]+$ ]] || die "CACHE_REUSE must be a non-negative integer, got: '$CACHE_REUSE'"
[[ "$MOE_CACHE_MIB" =~ ^[0-9]+$ ]] || die "MOE_CACHE_MIB must be a non-negative integer, got: '$MOE_CACHE_MIB'"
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
    --cache-reuse "$CACHE_REUSE"
    --moe-cache-mib "$MOE_CACHE_MIB"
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
if (( 10#$MOE_CACHE_MIB > 0 )); then
    ARGS+=(--moe-cache-cpu-share 1)
fi
# The GGUF includes its own MTP head. Limit draft scratch space at 128K.
if [[ "$MTP" == 1 ]]; then
    ARGS+=(--spec-type draft-mtp --spec-draft-n-ubatch 256 --spec-draft-n-max 2)
fi
if [[ "$MMPROJ" == 1 ]]; then
    ARGS+=(--mmproj "$MMPROJ_FILE")
    [[ "$MMPROJ_GPU" == 0 ]] && ARGS+=(--no-mmproj-offload)
fi
[[ -n "$THREADS" ]] && ARGS+=(-t "$THREADS")
[[ -n "$THREADS_BATCH" ]] && ARGS+=(-tb "$THREADS_BATCH")
[[ -n "$API_KEY" ]] && ARGS+=(--api-key "$API_KEY")

print_config LLAMA_BIN "$LLAMA_BIN"
print_config MODEL "$MODEL_FILE"
if [[ "$MMPROJ" == "1" ]]; then
    print_config MMPROJ "$MMPROJ_FILE"
    print_config MMPROJ_GPU "$MMPROJ_GPU"
else
    print_config MMPROJ "disabled"
fi
print_config DEVICE "$DEVICE"
print_config MTP "$MTP"
print_config CACHE_REUSE "$CACHE_REUSE"
print_config MOE_CACHE_MIB "$MOE_CACHE_MIB"
print_config N_CPU_MOE "$N_CPU_MOE"
print_config HOST "$HOST"
print_config PORT "$PORT"
print_config CTX "$CTX"
finish_dry_run "$LLAMA_BIN" "${ARGS[@]}"

exec "$LLAMA_BIN" "${ARGS[@]}"
