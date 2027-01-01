#!/usr/bin/env bash
# Tests for the launch scripts using a stub llama-server (no GPU/model needed).
# Run: ./tests/test_scripts.sh
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Stub binary: records argv, exits 0.
cat > "$TMP/llama-server" <<'EOF'
#!/usr/bin/env bash
printf 'stub-args: %s\n' "$*"
EOF
chmod +x "$TMP/llama-server"

# Fake model files (existence only matters).
mkdir -p "$TMP/muse" "$TMP/qwen4"
touch "$TMP/muse/Muse-Glimmer-1.5-30B-Ora-3.1bpw.gguf" \
      "$TMP/muse/mmproj-Muse-Glimmer-1.5-30B-Q8_0.gguf" \
      "$TMP/qwen4/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" \
      "$TMP/qwen4/mmproj-Qwen4-35B-A3B-BF16.gguf"

export LLAMA_BIN="$TMP/llama-server"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
check() { # check DESCRIPTION EXPECTED_SUBSTRING COMMAND...
    local desc="$1" needle="$2"; shift 2
    local out rc=0
    out="$("$@" 2>&1)" || rc=$?
    (( rc == 0 )) || fail "$desc: exit $rc, output: $out"
    [[ "$out" == *"$needle"* ]] || fail "$desc: missing '$needle' in: $out"
}
expect_fail() { # expect_fail DESCRIPTION COMMAND...
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then fail "$desc: unexpectedly succeeded"; fi
}

# --help works and mentions overrides
check "muse --help" "CTX" "$ROOT/muse-glimmer-30b.sh" --help
check "qwen4_k_xl --help" "N_CPU_MOE" "$ROOT/qwen4_35b_a3b_q4_k_xl.sh" --help

# --check validates and prints the command without exec'ing
check "muse --check" "--reasoning-effort xhigh" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --check
check "muse --check CTX override" "-c 65536" env MODEL_DIR="$TMP/muse" CTX=65536 "$ROOT/muse-glimmer-30b.sh" --check
check "muse --check THREADS_BATCH defaults to THREADS" "-tb 4" env MODEL_DIR="$TMP/muse" THREADS=4 "$ROOT/muse-glimmer-30b.sh" --check
check "qwen4_k_xl --check" "Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" env MODEL_DIR="$TMP/qwen4" "$ROOT/qwen4_35b_a3b_q4_k_xl.sh" --check
check "qwen4_k_xl --check sampling override" "--temp 0.7" env MODEL_DIR="$TMP/qwen4" TEMP=0.7 "$ROOT/qwen4_35b_a3b_q4_k_xl.sh" --check
qwen=(env MODEL_DIR="$TMP/qwen4")
launcher="$ROOT/qwen4_35b_a3b_q4_k_xl.sh"
check "qwen4 128K batch settings" "-c 131072 -b 4096 -ub 2048" "${qwen[@]}" "$launcher"
check "qwen4 expert placement" "--n-cpu-moe 27" "${qwen[@]}" "$launcher"
check "qwen4 CPU vision" "--no-mmproj-offload" "${qwen[@]}" "$launcher"
out="$("${qwen[@]}" MMPROJ_GPU=1 "$launcher" 2>&1)"
[[ "$out" == *"--n-cpu-moe 30 "* && "$out" == *"--mmproj "* && "$out" != *"--no-mmproj-offload"* ]] || fail "qwen4 GPU vision placement"
check "qwen4 explicit placement wins" "--n-cpu-moe 31" "${qwen[@]}" MMPROJ_GPU=1 N_CPU_MOE=31 "$launcher"
out="$("${qwen[@]}" MMPROJ=0 MMPROJ_GPU=1 "$launcher" 2>&1)"
[[ "$out" == *"--n-cpu-moe 27 "* && "$out" != *"--mmproj "* && "$out" != *"--no-mmproj-offload"* ]] || fail "qwen4 text only"
expect_fail "qwen4 invalid projector placement" "${qwen[@]}" MMPROJ_GPU=2 "$launcher"
check "qwen4_k_xl exec" "stub-args:" env MODEL_DIR="$TMP/qwen4" "$ROOT/qwen4_35b_a3b_q4_k_xl.sh"
expect_fail "qwen4_k_xl missing model" env MODEL_DIR="$TMP/nonexistent" "$ROOT/qwen4_35b_a3b_q4_k_xl.sh" --check
expect_fail "qwen4_k_xl bad sampling" env MODEL_DIR="$TMP/qwen4" TEMP=hot "$ROOT/qwen4_35b_a3b_q4_k_xl.sh" --check

# Default host is loopback; API key only appears when set
check "muse default host" "--host 127.0.0.1" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --check
check "muse api-key" "--api-key secret" env MODEL_DIR="$TMP/muse" API_KEY=secret "$ROOT/muse-glimmer-30b.sh" --check

# Actual exec path reaches the stub
check "muse exec" "stub-args:" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh"

# Invalid input is rejected before exec
expect_fail "muse bad CTX" env MODEL_DIR="$TMP/muse" CTX=abc "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse bad KV" env MODEL_DIR="$TMP/muse" KV_K=q2_0 "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse bad port" env MODEL_DIR="$TMP/muse" PORT=99999 "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse missing model" env MODEL_DIR="$TMP/nonexistent" "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse missing binary" env LLAMA_BIN=/nope MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "unknown argument" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --bogus

# Exposed host without API key warns (still succeeds in --check)
out="$(env MODEL_DIR="$TMP/muse" HOST=0.0.0.0 "$ROOT/muse-glimmer-30b.sh" --check 2>&1)"
[[ "$out" == *"warning: HOST=0.0.0.0"* ]] || fail "exposed-host warning missing: $out"

printf 'all tests passed\n'
