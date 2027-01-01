#!/usr/bin/env bash
# Test suite for the OMO (oh-my-opencode-slim) dist pipeline:
# `make prepare-dist` must exclude the machine-global warehouse
# (config/opencode/oh-my-opencode/) and overlay only its project/ subtree;
# `make create-symlinks` must stay free of self-referential links in
# dist/.ai-files/dotopencode (regression: ln -fr followed an existing
# entry symlink and wrote a self-link INSIDE dotopencode).
#
# Runs the real make targets against the live dist/ (gitignored, idempotent).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT" || exit 1

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

command -v make >/dev/null 2>&1 || { echo "ERROR: missing make" >&2; exit 2; }

# Skip when the repo has no OMO warehouse (e.g. stripped CI checkout of old tag)
if [ ! -f "config/opencode/oh-my-opencode/oh-my-opencode-slim.jsonc" ]; then
    echo "SKIP: no OMO warehouse in config/opencode/ (nothing to test)"
    exit 0
fi

OUT=$(make prepare-dist 2>&1) || { echo "FAIL: make prepare-dist rc!=0"; echo "$OUT" | tail -5; exit 1; }

expect "omo1 prepare-dist overlays project/ into dotopencode" \
    test -f "dist/.ai-files/dotopencode/oh-my-opencode-slim/orchestrator_append.md"
expect "omo1 overlay content is the delegation-only prompt" \
    grep -q "Delegation Only" "dist/.ai-files/dotopencode/oh-my-opencode-slim/orchestrator_append.md"
expect "omo1 machine-global warehouse excluded from dist" \
    test ! -e "dist/.ai-files/dotopencode/oh-my-opencode"
expect "omo1 warehouse jsonc not copied into dotopencode" \
    test ! -e "dist/.ai-files/dotopencode/oh-my-opencode-slim.jsonc"
expect "omo1 warehouse prompt overrides not copied into dotopencode" \
    test ! -e "dist/.ai-files/dotopencode/code-reviewer.md"

OUT=$(make create-symlinks 2>&1) && OUT=$(make create-symlinks 2>&1) \
    || { echo "FAIL: make create-symlinks rc!=0"; echo "$OUT" | tail -5; exit 1; }

expect "omo2 create-symlinks idempotent, entry linked into dist/.opencode" \
    test -L "dist/.opencode/oh-my-opencode-slim" && test -f "dist/.opencode/oh-my-opencode-slim/orchestrator_append.md"
expect "omo2 no self-referential links inside dotopencode (regression)" \
    bash -c "! find dist/.ai-files/dotopencode -type l ! -path '*/skills/*' -exec readlink {} \; 2>/dev/null | grep -qE '^\.{0,1}$'"
expect "omo2 no dangling symlinks under dotopencode" \
    bash -c "! find dist/.ai-files/dotopencode -xtype l ! -path '*/skills/*' | grep -q ."
expect "omo2 prompt dir in dist resolves" \
    grep -q "Delegation Only" "dist/.opencode/oh-my-opencode-slim/orchestrator_append.md"

echo "----"
echo "Passed: $PASS  Failed: $FAIL"
[ "$FAIL" -eq 0 ]
