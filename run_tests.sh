#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
if [[ -d /c/iverilog/bin ]]; then
    export PATH="/c/iverilog/bin:$PATH"
fi
for tool in iverilog vvp timeout; do
    if ! command -v "$tool" >/dev/null; then
        printf 'Required tool not found: %s\n' "$tool" >&2
        exit 1
    fi
done

build_dir=$(mktemp -d)
cleanup() {
    rm -f -- "$build_dir"/*.vvp "$build_dir"/*.log
    rmdir -- "$build_dir"
}
trap cleanup EXIT
sources=(phase1/src/*.v)
passed=0

for bench in phase1/tb/*.v; do
    name=$(basename -- "$bench" .v)
    top=$(sed -nE 's/^[[:space:]]*module[[:space:]]+([a-zA-Z_][a-zA-Z_0-9]*).*/\1/p' "$bench")
    if [[ -z "$top" ]]; then
        printf 'Could not find a testbench module in %s\n' "$bench" >&2
        exit 1
    fi

    iverilog -g2012 -s "$top" -o "$build_dir/$name.vvp" "$bench" "${sources[@]}"
    if ! (cd -- "$build_dir" && timeout 1800 vvp -n "$name.vvp" >"$name.log" 2>&1) ||
       ! grep -Eq 'ALL .*TESTS PASSED|ALL TESTS PASSED|0 ERRORS' "$build_dir/$name.log" ||
       grep -Eiq 'FAILED|FATAL|\[ERROR\]|\[ASSERT\]|\[FAIL\]|^ERROR|Watchdog|TIMEOUT' "$build_dir/$name.log"; then
        printf 'FAIL %s\n' "$name" >&2
        cat "$build_dir/$name.log" >&2
        exit 1
    fi

    printf 'PASS %s\n' "$name"
    passed=$((passed + 1))
done

printf '%d Phase 1 testbenches passed.\n' "$passed"
