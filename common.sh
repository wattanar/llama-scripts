#!/usr/bin/env bash
# Shared helpers for llama-server launch scripts. Sourced, not executed.
# Keep this file next to the launch scripts; the scripts resolve it via
# their own directory so they work from any cwd.

set -euo pipefail

# --- error handling -----------------------------------------------------------
die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

# --- validation --------------------------------------------------------------
# require_positive_int NAME VALUE
require_positive_int() {
    local name="$1" value="$2"
    [[ "$value" =~ ^[0-9]+$ ]] || die "$name must be a positive integer, got: '$value'"
    (( 10#$value > 0 )) || die "$name must be > 0, got: '$value'"
}

# require_port NAME VALUE
require_port() {
    require_positive_int "$1" "$2"
    (( 10#$2 <= 65535 )) || die "$1 must be <= 65535, got: '$2'"
}

# require_choice NAME VALUE ALLOWED...  (values are exact matches)
require_choice() {
    local name="$1" value="$2"; shift 2
    local allowed
    for allowed in "$@"; do
        [[ "$value" == "$allowed" ]] && return 0
    done
    die "$name must be one of: $* (got: '$value')"
}

require_nonempty() {
    [[ -n "${2:-}" ]] || die "$1 must not be empty"
}

require_executable() {
    [[ -x "$1" ]] || die "executable not found or not executable: $1"
}

require_file() {
    [[ -f "$1" ]] || die "file not found: $1"
}

# --- config / dry-run --------------------------------------------------------
# Print one config line; used before exec so a bad override fails loudly
# instead of silently starting a misconfigured server.
print_config() {
    printf '%s=%s\n' "$1" "$2" >&2
}

# Print the full command as one shell-quoted line (for --check / --dry-run).
print_command() {
    printf 'command:' >&2
    printf ' %q' "$@" >&2
    printf '\n' >&2
}

# warn_if_exposed HOST API_KEY: binding beyond loopback without an API key
# exposes an unauthenticated LLM endpoint to the whole network.
warn_if_exposed() {
    case "$1" in
        127.0.0.1|localhost|::1) return 0 ;;
        *)
            [[ -n "${2:-}" ]] || printf 'warning: HOST=%s with no API_KEY exposes an unauthenticated server. Set API_KEY=... to protect it.\n' "$1" >&2
            ;;
    esac
}

# Parse common flags. Sets DRY_RUN=1 for --check / --dry-run and exits
# for --help (the caller supplies its own usage function via USAGE_FN).
common_parse_args() {
    DRY_RUN=0
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help)
                "${USAGE_FN:?USAGE_FN must be set before common_parse_args}" >&2
                exit 0
                ;;
            --check|--dry-run)
                DRY_RUN=1
                ;;
            *)
                die "unknown argument: $arg (try --help)"
                ;;
        esac
    done
}

# After validation, print config + command and exit if in dry-run mode.
finish_dry_run() {
    if (( DRY_RUN )); then
        print_command "$@"
        exit 0
    fi
}
