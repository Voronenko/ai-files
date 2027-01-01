#!/usr/bin/env bash
# Test suite for `ai-files mcp list` output formatting.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-mcp-list-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

R="$BASE/repo"; rm -rf "$R"; mkdir -p "$R"
git -C "$R" init -q --template= 2>/dev/null
mkdir "$R/.ai-files"

# Register all built-in servers
(cd "$R" && PATH="$REPO_ROOT/bin:$PATH" ai-files mcp add repo-memory -y >/dev/null 2>&1)
(cd "$R" && PATH="$REPO_ROOT/bin:$PATH" ai-files mcp add ssh-manager -y >/dev/null 2>&1)
(cd "$R" && PATH="$REPO_ROOT/bin:$PATH" ai-files mcp add codegraph -y >/dev/null 2>&1)
(cd "$R" && PATH="$REPO_ROOT/bin:$PATH" ai-files mcp add graphify -y >/dev/null 2>&1)

OUT="$(cd "$R" && PATH="$REPO_ROOT/bin:$PATH" ai-files mcp list 2>&1)"

# Header present
grep -q "LOAD" <<< "$OUT" && ok "mls1 list shows LOAD column" || bad "mls1 missing LOAD column"

# codegraph is always-loaded -> (A)
grep -E "codegraph.*\(A\)" <<< "$OUT" >/dev/null && ok "mls2 codegraph marked (A)" || bad "mls2 codegraph not (A): $OUT"

# others optional -> ( )
for s in graphify repo-memory ssh-manager; do
    grep -E "$s.*\( \)" <<< "$OUT" >/dev/null && ok "mls3 $s marked ( )" || bad "mls3 $s not ( ): $OUT"
done

# ticks present
grep -q "✓" <<< "$OUT" && ok "mls4 ticks present" || bad "mls4 no ticks"

echo
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]] || exit 1