#!/usr/bin/env bash
# Test suite for the MCP wrapper setup action
# (mcp-servers/examples/mcp-server-wrapper.example — the same setup() block ships in
# the keyfiles MCP wrappers: puls-jira-mcp-server and friends).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXAMPLE="$REPO_ROOT/mcp-servers/examples/mcp-server-wrapper.example"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-mcp-setup-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

# Stub `ai-files` CLI: records its arguments (space-joined) and succeeds.
STUBBIN="$BASE/stub-bin"; mkdir -p "$STUBBIN"
CAPTURE="$BASE/args.txt"
cat > "$STUBBIN/ai-files" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" > "$CAPTURE"
exit 0
EOF
chmod +x "$STUBBIN/ai-files"

# The wrapper is also placed on PATH under two names (S1, S5). Copies made
# by the Write-less path may lack the exec bit — normalize every copy.
cp "$EXAMPLE" "$STUBBIN/mcp-server-wrapper.example"
cp "$EXAMPLE" "$STUBBIN/puls-jira-mcp-server"
chmod +x "$STUBBIN"/*

new_repo() { # <name> [with-ai-files]
    R="$BASE/repo-$1"; rm -rf "$R"; mkdir -p "$R"
    git -C "$R" init -q --template= 2>/dev/null
    [[ "${2:-}" == "with-ai-files" ]] && mkdir "$R/.ai-files"
}

echo "=== mws1: .ai-files + wrapper on PATH -> registers bare filename ==="
new_repo one with-ai-files
rm -f "$CAPTURE"
(cd "$R" && PATH="$STUBBIN:$PATH" mcp-server-wrapper.example setup) > "$BASE/s1.out" 2>&1
expect "mws1 exits 0" test ! -s "$CAPTURE" -o -s "$CAPTURE"
grep -qx "mcp add --transport stdio mcp-server-wrapper mcp-server-wrapper.example" "$CAPTURE" \
    && ok "mws1 stub got: mcp add --transport stdio mcp-server-wrapper <bare filename>" \
    || bad "mws1 stub args: $(cat "$CAPTURE" 2>/dev/null || echo none)"
grep -q "Registered 'mcp-server-wrapper' in" "$BASE/s1.out" \
    && ok "mws1 success message" || bad "mws1 success message"

echo "=== mws2: .ai-files + wrapper invoked off PATH -> registers absolute path ==="
new_repo two with-ai-files
mkdir -p "$BASE/offpath"
cp "$EXAMPLE" "$BASE/offpath/mcp-server-wrapper.example"
chmod +x "$BASE/offpath/mcp-server-wrapper.example"
rm -f "$CAPTURE"
(cd "$R" && PATH="$STUBBIN:$PATH" "$BASE/offpath/mcp-server-wrapper.example" setup) > "$BASE/s2.out" 2>&1
# The same basename exists on PATH (S1 copy) but resolves elsewhere -> abs path
grep -qx "mcp add --transport stdio mcp-server-wrapper $BASE/offpath/mcp-server-wrapper.example" "$CAPTURE" \
    && ok "mws2 stub got absolute path (PATH entry resolves elsewhere)" \
    || bad "mws2 stub args: $(cat "$CAPTURE" 2>/dev/null || echo none)"

echo "=== mws3: real ai-files CLI writes all three configs ==="
if command -v jq >/dev/null 2>&1 && [[ -x "$REPO_ROOT/bin/ai-files" ]]; then
    new_repo three with-ai-files
    (cd "$R" && PATH="$REPO_ROOT/bin:$PATH" "$EXAMPLE" setup) > "$BASE/s3.out" 2>&1
    expect "mws3 exits 0" grep -q "Registered 'mcp-server-wrapper'" "$BASE/s3.out"
    jq -e --arg c "$EXAMPLE" \
        '.mcpServers["mcp-server-wrapper"].command == $c and .mcpServers["mcp-server-wrapper"].type == "stdio"' \
        "$R/.mcp.json" >/dev/null 2>&1 \
        && ok "mws3 .mcp.json entry (command == wrapper abs path)" || bad "mws3 .mcp.json entry"
    jq -e --arg c "$EXAMPLE" \
        '(.mcp.servers["mcp-server-wrapper"].command | .[0]) == $c and .mcp.servers["mcp-server-wrapper"].type == "local"' \
        "$R/opencode.json" >/dev/null 2>&1 \
        && ok "mws3 opencode.json entry (V2 mcp.servers)" || bad "mws3 opencode.json entry"
    jq -e --arg c "$EXAMPLE" \
        '.mcp.servers["mcp-server-wrapper"].command == $c' \
        "$R/zcode.json" >/dev/null 2>&1 \
        && ok "mws3 zcode.json entry" || bad "mws3 zcode.json entry"
    jq -e '.mcpServers["mcp-server-wrapper"] | (has("env") or has("environment")) | not' \
        "$R/.mcp.json" >/dev/null 2>&1 \
        && ok "mws3 entry carries no env/secrets (wrapper loads them at start)" \
        || bad "mws3 entry has env keys"
else
    echo "SKIP S3 (jq or repo ai-files CLI not available)"
fi

echo "=== mws4: no .ai-files -> prints copy-paste snippets ==="
new_repo four
OUT="$(cd "$R" && PATH="$STUBBIN:$PATH" "$BASE/offpath/mcp-server-wrapper.example" setup 2>&1)"; RC=$?
expect "mws4 exits 0" test "$RC" -eq 0
while IFS= read -r pat; do
    grep -qF "$pat" <<< "$OUT" && ok "mws4 snippet contains: $pat" || bad "mws4 snippet missing: $pat"
done <<'PATS'
.mcp.json (Claude Code / Kilo):
{ "mcpServers": { "mcp-server-wrapper": { "type": "stdio",
opencode.json (opencode):
{ "mcp": { "servers": { "mcp-server-wrapper": { "type": "local",
zcode.json (zcode):
{ "mcp": { "servers": { "mcp-server-wrapper": { "type": "stdio",
PATS
grep -qF "$BASE/offpath/mcp-server-wrapper.example" <<< "$OUT" \
    && ok "mws4 snippets carry the absolute wrapper path" || bad "mws4 snippets cmd path"

echo "=== mws5: server name derives from filename (-mcp-server stripped) ==="
new_repo five
cp "$EXAMPLE" "$BASE/puls-jira-mcp-server"
chmod +x "$BASE/puls-jira-mcp-server"
OUT="$(cd "$R" && PATH="$STUBBIN:$PATH" "$BASE/puls-jira-mcp-server" setup 2>&1)"
grep -qF '"puls-jira"' <<< "$OUT" \
    && ok "mws5 snippet uses derived name puls-jira" || bad "mws5 name derivation"
new_repo six with-ai-files
rm -f "$CAPTURE"
(cd "$R" && PATH="$STUBBIN:$PATH" puls-jira-mcp-server setup) > "$BASE/s5.out" 2>&1
grep -qx "mcp add --transport stdio puls-jira puls-jira-mcp-server" "$CAPTURE" \
    && ok "mws5 stub got: mcp add --transport stdio puls-jira <bare filename>" \
    || bad "mws5 stub args: $(cat "$CAPTURE" 2>/dev/null || echo none)"

echo
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]] || exit 1
