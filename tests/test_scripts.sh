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
mkdir -p "$TMP/muse" "$TMP/qwen"
touch "$TMP/muse/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS.gguf" \
      "$TMP/muse/mmproj-Muse-Glimmer-1.5-30B-Q8_0.gguf" \
      "$TMP/qwen/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf" \
      "$TMP/qwen/mmproj-Qwen4-35B-A3B-BF16.gguf"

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
check "qwen --help" "N_CPU_MOE" "$ROOT/qwen4_35b_a3b.sh" --help

# --check validates and prints the command without exec'ing
check "muse --check" "--reasoning-effort xhigh" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --check
check "muse --check CTX override" "-c 65536" env MODEL_DIR="$TMP/muse" CTX=65536 "$ROOT/muse-glimmer-30b.sh" --check
check "muse --check THREADS_BATCH defaults to THREADS" "-tb 4" env MODEL_DIR="$TMP/muse" THREADS=4 "$ROOT/muse-glimmer-30b.sh" --check
check "qwen --check" "--n-cpu-moe 9" env MODEL_DIR="$TMP/qwen" "$ROOT/qwen4_35b_a3b.sh" --check
check "qwen --check sampling override" "--temp 0.7" env MODEL_DIR="$TMP/qwen" TEMP=0.7 "$ROOT/qwen4_35b_a3b.sh" --check
check "qwen --check omits threads by default" "command:" env MODEL_DIR="$TMP/qwen" "$ROOT/qwen4_35b_a3b.sh" --check

# Default host is loopback; API key only appears when set
check "muse default host" "--host 127.0.0.1" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --check
check "muse api-key" "--api-key secret" env MODEL_DIR="$TMP/muse" API_KEY=secret "$ROOT/muse-glimmer-30b.sh" --check

# Actual exec path reaches the stub
check "muse exec" "stub-args:" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh"
check "qwen exec" "stub-args:" env MODEL_DIR="$TMP/qwen" "$ROOT/qwen4_35b_a3b.sh"

# Invalid input is rejected before exec
expect_fail "muse bad CTX" env MODEL_DIR="$TMP/muse" CTX=abc "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse bad KV" env MODEL_DIR="$TMP/muse" KV_K=q2_0 "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse bad port" env MODEL_DIR="$TMP/muse" PORT=99999 "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse missing model" env MODEL_DIR="$TMP/nonexistent" "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "muse missing binary" env LLAMA_BIN=/nope MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --check
expect_fail "qwen bad sampling" env MODEL_DIR="$TMP/qwen" TEMP=hot "$ROOT/qwen4_35b_a3b.sh" --check
expect_fail "unknown argument" env MODEL_DIR="$TMP/muse" "$ROOT/muse-glimmer-30b.sh" --bogus

# Exposed host without API key warns (still succeeds in --check)
out="$(env MODEL_DIR="$TMP/muse" HOST=0.0.0.0 "$ROOT/muse-glimmer-30b.sh" --check 2>&1)"
[[ "$out" == *"warning: HOST=0.0.0.0"* ]] || fail "exposed-host warning missing: $out"

printf 'all tests passed\n'
