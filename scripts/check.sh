#!/usr/bin/env bash
# Format, compile, lint and analyze the shipped sources. Run it before pushing.
# Needs Rokit (https://github.com/rojo-rbx/rokit) and curl.
set -euo pipefail

cd "$(dirname "$0")/.."
export PATH="$HOME/.rokit/bin:$PATH"
SOURCES=(source.lua boost.lua prompt.lua)

rokit install --no-trust-check

echo "== format"
stylua --check "${SOURCES[@]}"

# Before lint and analyze because it is the one check that catches a file nobody can
# run. The others all passed on the 201-local source.lua that failed to compile on
# stricter executors and returned nil from loadstring.
echo "== compile"
lune run compile-check.luau

echo "== lint"
selene generate-roblox-std
selene "${SOURCES[@]}"

echo "== analyze"
curl -fsSL -o globalTypes.d.luau https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau

# game:HttpGet is an executor extension to DataModel and isn't in Roblox's published
# API dump, so the analyzer flags every call site. Those lines are filtered out; any
# other diagnostic fails the check.
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
status=0
luau-lsp analyze --definitions=globalTypes.d.luau --no-strict-dm-types "${SOURCES[@]}" >"$log" 2>&1 || status=$?
cat "$log"

# 1 means it reported diagnostics; anything higher means it did not run
if [ "$status" -gt 1 ]; then
    echo "check: luau-lsp failed to run (exit $status)" >&2
    exit 1
fi
if grep -vE "^\[(INFO|WARN)\]|Key 'HttpGet' not found in external type 'DataModel'" "$log" |
    grep -qE "TypeError|SyntaxError|StrictModeError"; then
    echo "check: luau-lsp reported diagnostics beyond the known HttpGet exception" >&2
    exit 1
fi

echo "All checks passed (HttpGet analyzer exceptions only)."
