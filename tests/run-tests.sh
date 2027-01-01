#!/usr/bin/env bash
# Validation matrix for the new ai-files-mcp / ai-files-setup behavior.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MCP="$REPO_ROOT/bin/ai-files-mcp"
SETUP="$REPO_ROOT/bin/ai-files-setup"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

# expect "<desc>" <command args...>  — command must exit 0
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}
# expect_fail "<desc>" <command args...>
expect_fail() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then bad "$desc"; else ok "$desc"; fi
}
jqc() { jq -e "$2" "$1" >/dev/null 2>&1; }   # helper: file query

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-mcp-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

fresh() { # fresh <dir>
    rm -rf "${BASE:?}/$1"
    mkdir -p "$BASE/$1"
    git -C "$BASE/$1" init -q
}

echo "=== mcp1: fresh repo, built-in add writes all three configs ==="
T=$BASE/t1; fresh t1
(cd "$T" && "$MCP" add repo-memory -y) >/dev/null 2>&1
# Sentinels: jq-1.6 exits 0 on EMPTY input even with -e, so a truncated config
# would make every content check vacuously green. Parse-check first.
expect "mcp1 .mcp.json is valid JSON"     bash -c "jq -e . '$T/.mcp.json'      >/dev/null 2>&1"
expect "mcp1 opencode.json is valid JSON" bash -c "jq -e . '$T/opencode.json'  >/dev/null 2>&1"
expect "mcp1 zcode.json is valid JSON"    bash -c "jq -e . '$T/zcode.json'     >/dev/null 2>&1"
expect "mcp1 .mcp.json created"            test -f "$T/.mcp.json"
expect "mcp1 opencode.json created"        test -f "$T/opencode.json"
expect "mcp1 zcode.json created"           test -f "$T/zcode.json"
expect "mcp1 primary shape (type/command/env)" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].type == \"stdio\" and .mcpServers[\"repo-memory\"].command == \"memory\" and (.mcpServers[\"repo-memory\"].args|join(\" \")) == \"server\"' '$T/.mcp.json'"
expect "mcp1 sqlite default path in primary" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].env.MCP_MEMORY_SQLITE_PATH == \".ai-files/memory.db\"' '$T/.mcp.json'"
expect "mcp1 opencode V2 converted (mcp.servers + local + command array + environment)" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].type == \"local\" and ((.mcp.servers[\"repo-memory\"].command)|join(\" \")) == \"memory server\" and .mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_STORAGE_BACKEND == \"sqlite_vec\"' '$T/opencode.json'"
expect "mcp1 opencode V2 no enabled field" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"] | has(\"enabled\") | not' '$T/opencode.json'"
expect "mcp1 opencode V2 protocol legacy for repo-memory" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].protocol == \"legacy\"' '$T/opencode.json'"
expect "mcp1 opencode V2 codemode omitted (default true)" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"] | has(\"codemode\") | not' '$T/opencode.json'"
expect "mcp1 zcode converted (stdio + command scalar + environment)" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].type == \"stdio\" and .mcp.servers[\"repo-memory\"].command == \"memory\" and (.mcp.servers[\"repo-memory\"].args|join(\" \")) == \"server\" and .mcp.servers[\"repo-memory\"].environment.PYTHONUNBUFFERED == \"1\"' '$T/zcode.json'"
expect "mcp1 autoApprove present in primary" \
    bash -c "jq -e '(.mcpServers[\"repo-memory\"].autoApprove | length) > 20' '$T/.mcp.json'"
expect "mcp1 autoApprove absent in opencode" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"] | has(\"autoApprove\") | not' '$T/opencode.json'"
expect "mcp1 autoApprove absent in zcode" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"] | has(\"autoApprove\") | not' '$T/zcode.json'"

echo "=== mcp2: add-json + remove apply to all three files ==="
(cd "$T" && "$MCP" add-json sentry '{"transport":"http","url":"https://mcp.sentry.dev/mcp"}') >/dev/null 2>&1
expect "mcp2 sentry in primary"   bash -c "jq -e '.mcpServers.sentry.url == \"https://mcp.sentry.dev/mcp\"' '$T/.mcp.json'"
expect "mcp2 sentry in opencode (passthrough, V2 spot)" bash -c "jq -e '.mcp.servers.sentry.type == \"http\"' '$T/opencode.json'"
expect "mcp2 sentry in zcode (passthrough)"    bash -c "jq -e '.mcp.servers.sentry.url == \"https://mcp.sentry.dev/mcp\"' '$T/zcode.json'"
(cd "$T" && "$MCP" remove sentry -y) >/dev/null 2>&1
expect "mcp2 sentry removed from primary"   bash -c "jq -e '.mcpServers.sentry == null' '$T/.mcp.json'"
expect "mcp2 sentry removed from opencode"  bash -c "jq -e '.mcp.servers.sentry == null' '$T/opencode.json'"
expect "mcp2 sentry removed from zcode"     bash -c "jq -e '.mcp.servers.sentry == null' '$T/zcode.json'"
expect "mcp2 repo-memory still present everywhere" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"] != null' '$T/.mcp.json' && jq -e '.mcp.servers[\"repo-memory\"] != null' '$T/opencode.json' && jq -e '.mcp.servers[\"repo-memory\"] != null' '$T/zcode.json'"

echo "=== mcp3: drift detection via list + repair via sync ==="
jq 'del(.mcp.servers["repo-memory"])' "$T/zcode.json" > "$BASE/z.tmp" && mv "$BASE/z.tmp" "$T/zcode.json"
LIST_OUT=$(cd "$T" && "$MCP" list)
export LIST_OUT
expect "mcp3 list marks repo-memory absent (-) in zcode column" \
    bash -c "printf '%s\n' \"\$LIST_OUT\" | awk '\$1==\"repo-memory\"{exit !(\$4==\"-\")}'"
(cd "$T" && "$MCP" sync -y) >/dev/null 2>&1
expect "mcp3 sync restores zcode entry" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].command == \"memory\"' '$T/zcode.json'"
LIST_OUT=$(cd "$T" && "$MCP" list)
export LIST_OUT
expect "mcp3 list now fully in sync for repo-memory" \
    bash -c "printf '%s\n' \"\$LIST_OUT\" | awk '\$1==\"repo-memory\"{exit !(\$4==\"\xe2\x9c\x93\")}'"

echo "=== mcp4: secondary-only servers reported, untouched by sync ==="
jq '.mcp += {"servers":{"extra-z":{"type":"stdio","command":"foo","args":[],"enabled":true}}}' "$T/zcode.json" > "$BASE/z.tmp" && mv "$BASE/z.tmp" "$T/zcode.json"
SYNC_OUT=$(cd "$T" && "$MCP" sync -y)
export SYNC_OUT
expect "mcp4 sync reports extra-z but keeps it" \
    bash -c "printf '%s\n' \"\$SYNC_OUT\" | grep -q 'extra-z' && jq -e '.mcp.servers[\"extra-z\"].command == \"foo\"' '$T/zcode.json'"
(cd "$T" && "$MCP" remove extra-z -y) >/dev/null 2>&1

echo "=== mcp5: sibling keys preserved in pre-populated opencode.json ==="
cat > "$T/opencode.json" <<'JSON'
{
  "$schema": "https://opencode.ai/config.json",
  "permission": { "bash": { "git status": "allow" } },
  "lsp": true,
  "mcp": {}
}
JSON
(cd "$T" && "$MCP" add ssh-manager -y) >/dev/null 2>&1
expect "mcp5 permission preserved"  bash -c "jq -e '.permission.bash[\"git status\"] == \"allow\"' '$T/opencode.json'"
expect "mcp5 lsp preserved"         bash -c "jq -e '.lsp == true' '$T/opencode.json'"
expect "mcp5 ssh-manager added to all three" \
    bash -c "jq -e '.mcpServers[\"ssh-manager\"].command == \"mcp-ssh-manager\"' '$T/.mcp.json' && jq -e '.mcp.servers[\"ssh-manager\"].type == \"local\"' '$T/opencode.json' && jq -e '.mcp.servers[\"ssh-manager\"].command == \"mcp-ssh-manager\"' '$T/zcode.json'"

echo "=== mcp6: non-nested shared-memory is a no-op ==="
(cd "$T" && "$MCP" shared-memory) >/dev/null 2>&1
expect "mcp6 non-nested exits 0" test $? -eq 0
(cd "$T" && "$MCP" shared-memory --check) >/dev/null 2>&1
expect "mcp6 --check exits 1 when not nested" test $? -eq 1

echo "=== mcp7: nested checkout registers directly on shared DB ==="
NEST=$BASE/premapp-backend/premapp-backend
mkdir -p "$NEST"
git -C "$NEST" init -q
(cd "$NEST" && "$MCP" add repo-memory -y) >/dev/null 2>&1
expect "mcp7 shared dir created under parent" test -d "$BASE/premapp-backend/.ai-files-shared"
expect "mcp7 primary uses shared path" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].env.MCP_MEMORY_SQLITE_PATH == \"../.ai-files-shared/memory.db\"' '$NEST/.mcp.json'"
expect "mcp7 opencode uses shared path" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_SQLITE_PATH == \"../.ai-files-shared/memory.db\"' '$NEST/opencode.json'"

echo "=== mcp8: migration rewrites legacy default paths + copies db (<repo>/<clone> via remote) ==="
T8=$BASE/premapp-backend/mig-repo
mkdir -p "$T8"
git -C "$T8" init -q
git -C "$T8" remote add origin https://example.com/org/premapp-backend.git
mkdir -p "$T8/.ai-files"
printf 'x' > "$T8/.ai-files/memory.db"
cat > "$T8/.mcp.json" <<'JSON'
{ "mcpServers": { "repo-memory": { "type": "stdio", "command": "memory", "args": ["server"],
  "env": { "MCP_MEMORY_SQLITE_PATH": ".ai-files/memory.db", "MCP_MEMORY_STORAGE_BACKEND": "sqlite_vec" } } } }
JSON
cat > "$T8/opencode.json" <<'JSON'
{ "mcp": { "servers": { "repo-memory": { "type": "local", "command": ["memory","server"],
  "environment": { "MCP_MEMORY_SQLITE_PATH": ".ai-files/memory.db" } } } } }
JSON
# custom path must be left alone:
cat > "$T8/zcode.json" <<'JSON'
{ "mcp": { "servers": { "repo-memory": { "type": "stdio", "command": "memory", "args": ["server"], "enabled": true,
  "environment": { "MCP_MEMORY_SQLITE_PATH": "custom/memory.db" } } } } }
JSON
(cd "$T8" && "$MCP" shared-memory -y) >/dev/null 2>&1
# With sqlite3 available the migration snapshots through sqlite (garbage
# fixture becomes a valid empty db); raw-copy only happens without sqlite3.
if command -v sqlite3 >/dev/null 2>&1; then
    expect "mcp8 shared db is a valid sqlite snapshot" \
        bash -c "sqlite3 '$BASE/premapp-backend/.ai-files-shared/memory.db' 'SELECT 1;' >/dev/null 2>&1"
else
    expect "mcp8 db copied into shared folder (raw fallback)" \
        cmp -s "$T8/.ai-files/memory.db" "$BASE/premapp-backend/.ai-files-shared/memory.db"
fi
expect "mcp8 primary rewritten" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].env.MCP_MEMORY_SQLITE_PATH == \"../.ai-files-shared/memory.db\"' '$T8/.mcp.json'"
expect "mcp8 opencode rewritten" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_SQLITE_PATH == \"../.ai-files-shared/memory.db\"' '$T8/opencode.json'"
expect "mcp8 custom zcode path untouched" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_SQLITE_PATH == \"custom/memory.db\"' '$T8/zcode.json'"

echo "=== mcp8b: mismatched remote name is NOT a nested checkout ==="
T8B=$BASE/unrelated-app/any-clone
mkdir -p "$T8B"
git -C "$T8B" init -q
git -C "$T8B" remote add origin https://example.com/org/other-app.git
(cd "$T8B" && "$MCP" shared-memory) >/dev/null 2>&1
expect "mcp8b mismatched remote: no-op exit 0" test $? -eq 0
(cd "$T8B" && "$MCP" shared-memory --check) >/dev/null 2>&1
expect "mcp8b --check exits 1 when remote differs from parent dir" test $? -eq 1

echo "=== mcp9: unknown bare name rejected with hint ==="
OUT=$(cd "$T" && "$MCP" add nope 2>&1)
expect "mcp9 unknown name fails" bash -c "cd '$T' && '$MCP' add nope >/dev/null 2>&1; test \$? -ne 0"
echo "$OUT" | grep -q "Known servers registrable by name" || bad "mcp9 error message mentions known names"

echo "=== mcp11: custom servers via full 'add --transport' CLI (parser regression) ==="
T11=$BASE/t11; fresh t11
timeout 10 bash -c "cd '$T11' && '$MCP' add --transport http sentry https://mcp.sentry.dev/mcp -y" >/dev/null 2>&1
RC=$?
expect "mcp11 http add terminates (no parser infinite loop) and exits 0" test $RC -eq 0
expect "mcp11 http entry in all three configs" \
    bash -c "jq -e '.mcpServers.sentry.type == \"http\"' '$T11/.mcp.json' && jq -e '.mcp.servers.sentry.url == \"https://mcp.sentry.dev/mcp\"' '$T11/opencode.json' && jq -e '.mcp.servers.sentry.url == \"https://mcp.sentry.dev/mcp\"' '$T11/zcode.json'"
(cd "$T11" && "$MCP" add --transport stdio git --env TOKEN=AA -- npx -y git-mcp-server) >/dev/null 2>&1
expect "mcp11 stdio entry with env + args in primary" \
    bash -c "jq -e '.mcpServers.git.command == \"npx\" and (.mcpServers.git.args|join(\" \")) == \"-y git-mcp-server\" and .mcpServers.git.env.TOKEN == \"AA\"' '$T11/.mcp.json'"
expect "mcp11 stdio entry converted in zcode (env -> environment)" \
    bash -c "jq -e '.mcp.servers.git.command == \"npx\" and (.mcp.servers.git.args|length) == 2 and .mcp.servers.git.environment.TOKEN == \"AA\"' '$T11/zcode.json'"
LIST_OUT=$(cd "$T11" && "$MCP" list)
export LIST_OUT
expect "mcp11 list shows both servers fully in sync" \
    bash -c "printf '%s\n' \"\$LIST_OUT\" | awk '\$1==\"git\"{exit !(\$2==\"\xe2\x9c\x93\" && \$3==\"\xe2\x9c\x93\" && \$4==\"\xe2\x9c\x93\")}' && printf '%s\n' \"\$LIST_OUT\" | awk '\$1==\"sentry\"{exit !(\$4==\"\xe2\x9c\x93\")}'"

echo "=== mcp10: ai-files-setup smoke run ([6/7] step present, completes cleanly) ==="
# Shim `ai-files` onto PATH pointing at the WORKTREE dispatcher, so setup's
# run_ai_files probes (mcp known/has/list) exercise these scripts, not an
# older installed copy.
SHIM=$BASE/shim; mkdir -p "$SHIM"
ln -sf "$REPO_ROOT/bin/ai-files" "$SHIM/ai-files"
TS=$BASE/setup-repo; fresh setup-repo
mkdir -p "$TS/.ai-files"   # skip heavy bootstrap step
SETUP_OUT=$(cd "$TS" && PATH="$SHIM:$PATH" "$SETUP" </dev/null 2>&1)
RC=$?
export SETUP_OUT
expect "mcp10 setup exits 0" test $RC -eq 0
if printf '%s' "$SETUP_OUT" | grep -q '\[6/7\]'; then ok "mcp10 [6/7] label printed"; else bad "mcp10 [6/7] label printed"; fi
# read -p prompts are suppressed without a tty, so assert on step6's analysis output:
if printf '%s' "$SETUP_OUT" | grep -q 'bootstraps the MCP config files'; then ok "mcp10 step6 analysis shown (.mcp.json absent)"; else bad "mcp10 step6 analysis shown (.mcp.json absent)"; fi
expect "mcp10 catalog probe via mcp known succeeded" bash -c "! printf '%s' \"\$SETUP_OUT\" | grep -q 'Cannot query known MCP servers'"
if printf '%s' "$SETUP_OUT" | grep -q '\[7/7\]'; then ok "mcp10 [7/7] label printed"; else bad "mcp10 [7/7] label printed"; fi
expect "mcp10 declining everything left configs untracked-safe" test ! -f "$TS/.mcp.json"

echo "=== mcp12: re-sync preserves secondary disabled flag (V2) ==="
T12=$BASE/t12; fresh t12
(cd "$T12" && "$MCP" add repo-memory -y) >/dev/null 2>&1
jq '.mcp.servers["repo-memory"].disabled = true | .mcp.servers["repo-memory"].command = ["stale-cmd"]' \
    "$T12/opencode.json" > "$BASE/o.tmp" && mv "$BASE/o.tmp" "$T12/opencode.json"
(cd "$T12" && "$MCP" sync -y) >/dev/null 2>&1
expect "mcp12 disabled:true preserved after drift repair" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].disabled == true' '$T12/opencode.json'"
expect "mcp12 stale command regenerated" \
    bash -c "jq -e '(.mcp.servers[\"repo-memory\"].command)|join(\" \") == \"memory server\"' '$T12/opencode.json'"
SYNC12=$(cd "$T12" && "$MCP" sync -y)
export SYNC12
expect "mcp12 no churn: second sync reports in-sync despite disabled diff" \
    bash -c "printf '%s' \"\$SYNC12\" | grep -q 'already in sync'"

echo "=== mcp12b: legacy flat enabled:false migrates to V2 disabled:true ==="
T12B=$BASE/t12b; fresh t12b
(cd "$T12B" && "$MCP" add repo-memory -y) >/dev/null 2>&1
# downgrade opencode.json to the legacy flat V1 shape with enabled:false
jq '{schema: .["$schema"], mcp: {("repo-memory"): (.mcp.servers["repo-memory"] + {enabled: false} | del(.protocol))}} | {("$schema"): .schema, mcp: .mcp}' \
    "$T12B/opencode.json" > "$BASE/o.tmp" && mv "$BASE/o.tmp" "$T12B/opencode.json"
expect "mcp12b fixture is legacy flat" \
    bash -c "jq -e '.mcp[\"repo-memory\"].enabled == false and .mcp.servers == null' '$T12B/opencode.json'"
(cd "$T12B" && "$MCP" sync -y) >/dev/null 2>&1
expect "mcp12b legacy enabled:false translated to V2 disabled:true" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].disabled == true' '$T12B/opencode.json'"
expect "mcp12b flat entry deleted (migration)" \
    bash -c "jq -e '.mcp[\"repo-memory\"] == null and .mcp.servers[\"repo-memory\"] != null' '$T12B/opencode.json'"

echo "=== mcp13: remove asks for confirmation (-y bypasses) ==="
T13=$BASE/t13; fresh t13
(cd "$T13" && "$MCP" add ssh-manager -y) >/dev/null 2>&1
printf 'n\n' | (cd "$T13" && "$MCP" remove ssh-manager) >/dev/null 2>&1
expect "mcp13 answering no aborts removal everywhere" \
    bash -c "jq -e '.mcpServers[\"ssh-manager\"] != null' '$T13/.mcp.json' && jq -e '.mcp.servers[\"ssh-manager\"] != null' '$T13/opencode.json'"
(cd "$T13" && "$MCP" remove ssh-manager --dry-run) >/dev/null 2>&1
expect "mcp13 dry-run removal touches nothing" \
    bash -c "jq -e '.mcpServers[\"ssh-manager\"] != null' '$T13/.mcp.json'"
(cd "$T13" && "$MCP" remove ssh-manager -y) >/dev/null 2>&1
expect "mcp13 -y removes from all three" \
    bash -c "jq -e '.mcpServers[\"ssh-manager\"] == null' '$T13/.mcp.json' && jq -e '.mcp.servers[\"ssh-manager\"] == null' '$T13/opencode.json' && jq -e '.mcp.servers[\"ssh-manager\"] == null' '$T13/zcode.json'"

echo "=== mcp14: pre-flight validation blocks partial multi-file updates ==="
T14=$BASE/t14; fresh t14
printf '{ this is not json' > "$T14/opencode.json"
(cd "$T14" && "$MCP" add ssh-manager -y) >/dev/null 2>&1
expect "mcp14 invalid secondary fails the whole add" test $? -ne 0
expect "mcp14 primary untouched by failed add" test ! -f "$T14/.mcp.json"
printf '{ "$schema": "https://opencode.ai/config.json", "mcp": {} }\n' > "$T14/opencode.json"
(cd "$T14" && "$MCP" add ssh-manager -y) >/dev/null 2>&1
expect "mcp14 succeeds once secondary is valid" \
    bash -c "jq -e '.mcpServers[\"ssh-manager\"] != null' '$T14/.mcp.json' && jq -e '.mcp.servers[\"ssh-manager\"] != null' '$T14/opencode.json'"

echo "=== mcp15: db migration snapshot opens as valid sqlite with data ==="
# Isolated <repo>/<clone> pair (parent named after the repo per the detection
# rule) so this fixture owns its own .ai-files-shared.
TSQL=$BASE/otherapp/clone-one
mkdir -p "$TSQL/.ai-files"
git -C "$TSQL" init -q
git -C "$TSQL" remote add origin https://example.com/org/otherapp.git
if command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 "$TSQL/.ai-files/memory.db" "CREATE TABLE memories (id INTEGER PRIMARY KEY, content TEXT); INSERT INTO memories (content) VALUES ('migration-marker');"
    (cd "$TSQL" && "$MCP" shared-memory -y) >/dev/null 2>&1
    SHARED_DB="$BASE/otherapp/.ai-files-shared/memory.db"
    ROW=$(sqlite3 "$SHARED_DB" "SELECT content FROM memories WHERE content='migration-marker';" 2>/dev/null)
    expect "mcp15 migrated db is consistent sqlite containing data" test "$ROW" = "migration-marker"
    expect "mcp15 no -shm/-wal copied alongside snapshot" bash -c "test ! -f '$SHARED_DB-shm' && test ! -f '$SHARED_DB-wal'"
else
    echo "SKIP mcp15 (sqlite3 unavailable)"
fi

echo "=== mcp16: memory-path env-driven rewrite + git-config pin ==="
T16=$BASE/t16; fresh t16
(cd "$T16" && "$MCP" add repo-memory -y) >/dev/null 2>&1
expect "mcp16 first check in sync (primary adopted as canonical)" \
    bash -c "cd '$T16' && '$MCP' memory-path --check"
# --check never writes; a plain run seeds aifiles.memory-db-path silently
(cd "$T16" && "$MCP" memory-path -y) >/dev/null 2>&1
expect "mcp16 git config seeded to absolute default path" \
    test "$(git -C "$T16" config --local aifiles.memory-db-path)" = "$T16/.ai-files/memory.db"
NEW16="$T16/shared/memory2.db"
expect "mcp16 check exits 1 when env var points elsewhere" \
    bash -c "cd '$T16' && MCP_MEMORY_SQLITE_PATH='$NEW16' '$MCP' memory-path --check >/dev/null 2>&1; test \$? -eq 1"
mkdir -p "$T16/shared"
(cd "$T16" && MCP_MEMORY_SQLITE_PATH="$NEW16" "$MCP" memory-path -y) >/dev/null 2>&1
expect "mcp16 all three configs rewritten to env path" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].env.MCP_MEMORY_SQLITE_PATH == \"$NEW16\"' '$T16/.mcp.json' && jq -e '.mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_SQLITE_PATH == \"$NEW16\"' '$T16/opencode.json' && jq -e '.mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_SQLITE_PATH == \"$NEW16\"' '$T16/zcode.json'"
expect "mcp16 git config pinned to new absolute path" \
    test "$(git -C "$T16" config --local aifiles.memory-db-path)" = "$NEW16"
expect "mcp16 check in sync again with env set" \
    bash -c "cd '$T16' && MCP_MEMORY_SQLITE_PATH='$NEW16' '$MCP' memory-path --check"
expect "mcp16 relative env value compares equivalent (no spurious drift)" \
    bash -c "cd '$T16' && MCP_MEMORY_SQLITE_PATH='shared/memory2.db' '$MCP' memory-path --check"

echo "=== mcp17: memory-path repairs drift from stored value (no env) ==="
T17=$BASE/t17; fresh t17
(cd "$T17" && "$MCP" add repo-memory -y) >/dev/null 2>&1
NEW17="$T17/shared/new.db"
(cd "$T17" && MCP_MEMORY_SQLITE_PATH="$NEW17" "$MCP" memory-path -y) >/dev/null 2>&1
jq '.mcp.servers["repo-memory"].environment.MCP_MEMORY_SQLITE_PATH = ".ai-files/memory.db"' \
    "$T17/zcode.json" > "$BASE/z17.tmp" && mv "$BASE/z17.tmp" "$T17/zcode.json"
(cd "$T17" && "$MCP" memory-path --check) >/dev/null 2>&1
expect "mcp17 --check detects drift without env var" test $? -eq 1
(cd "$T17" && "$MCP" memory-path -y) >/dev/null 2>&1
expect "mcp17 drifted zcode restored to stored path" \
    bash -c "jq -e '.mcp.servers[\"repo-memory\"].environment.MCP_MEMORY_SQLITE_PATH == \"$NEW17\"' '$T17/zcode.json'"
expect "mcp17 back in sync" bash -c "cd '$T17' && '$MCP' memory-path --check"

# --- shared fixtures for memory-import tests ---------------------------------
# MEMFIX builds minimal mcp-memory-service-shaped DBs (memories + graph +
# beliefs + FTS5, no vec0 table — the documented raw-mode degraded path, so
# no sqlite3 CLI / service install is needed). AIFILES_MEMIMPORT_REEXEC=1 in
# the invocations below pins the helper to that raw mode for determinism on
# hosts that DO have the mcp-memory-service pipx env.
MEMFIX="$BASE/memfix.py"
cat > "$MEMFIX" <<'MEMFIX_EOF'
import sqlite3, hashlib, json, sys

def chash(s):
    return hashlib.sha256(s.strip().lower().encode()).hexdigest()

def mkdb(path, mems, edges, beliefs):
    c = sqlite3.connect(path)
    c.executescript("""
    CREATE TABLE memories (id INTEGER PRIMARY KEY AUTOINCREMENT,
        content_hash TEXT UNIQUE NOT NULL, content TEXT NOT NULL, tags TEXT,
        memory_type TEXT, metadata TEXT, created_at REAL, updated_at REAL,
        created_at_iso TEXT, updated_at_iso TEXT, deleted_at REAL, store TEXT,
        parent_id TEXT, version INTEGER DEFAULT 1, confidence REAL DEFAULT 1.0,
        last_accessed INTEGER, superseded_by TEXT);
    CREATE TABLE memory_graph (source_hash TEXT NOT NULL, target_hash TEXT NOT NULL,
        similarity REAL NOT NULL, connection_types TEXT NOT NULL, metadata TEXT,
        created_at REAL NOT NULL, relationship_type TEXT DEFAULT 'related',
        PRIMARY KEY (source_hash, target_hash));
    CREATE TABLE beliefs (id INTEGER PRIMARY KEY AUTOINCREMENT,
        belief_hash TEXT UNIQUE NOT NULL, content TEXT NOT NULL,
        confidence REAL NOT NULL DEFAULT 0.5, status TEXT NOT NULL DEFAULT 'candidate',
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        derived_from TEXT NOT NULL DEFAULT '[]', contradicted_by TEXT NOT NULL DEFAULT '[]',
        metadata TEXT DEFAULT '{}');
    CREATE VIRTUAL TABLE memory_content_fts USING fts5(content, content='memories',
        content_rowid='id');
    CREATE TRIGGER memories_fts_ai AFTER INSERT ON memories BEGIN
        INSERT INTO memory_content_fts(rowid, content) VALUES (new.id, new.content); END;
    """)
    for text, tags in mems:
        c.execute("INSERT INTO memories (content_hash, content, tags) VALUES (?,?,?)",
                  (chash(text), text, tags))
    for a, b in edges:
        c.execute("INSERT INTO memory_graph (source_hash, target_hash, similarity, "
                  "connection_types, created_at) VALUES (?,?,?,'[]',1.0)",
                  (chash(a), chash(b), 0.9))
    for b in beliefs:
        c.execute("INSERT INTO beliefs (belief_hash, content, created_at, updated_at) "
                  "VALUES (?,?,'x','x')", (chash(b), b))
    c.commit(); c.close()

mkdb(sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3]), json.loads(sys.argv[4]))
MEMFIX_EOF
qdb() { # qdb <db> <sql> -> first column of first row
    python3 -c 'import sqlite3,sys
print(sqlite3.connect(sys.argv[1]).execute(sys.argv[2]).fetchone()[0])' "$1" "$2" 2>/dev/null
}

echo "=== mcp18: import offered+run when path changes and both DBs exist ==="
T18=$BASE/t18; fresh t18
(cd "$T18" && "$MCP" add repo-memory -y) >/dev/null 2>&1
mkdir -p "$T18/.ai-files"
OLD18="$T18/.ai-files/memory.db"
NEW18="$T18/shared/memory2.db"; mkdir -p "$T18/shared"
python3 "$MEMFIX" "$OLD18" \
    '[["alpha memory one","t1"],["shared memory","t3"]]' \
    '[["alpha memory one","shared memory"],["alpha memory one","missing endpoint"]]' \
    '["belief one"]'
python3 "$MEMFIX" "$NEW18" \
    '[["shared memory","dest"],["gamma memory three","dest"]]' '[]' '[]'
(cd "$T18" && AIFILES_MEMIMPORT_REEXEC=1 MCP_MEMORY_SQLITE_PATH="$NEW18" "$MCP" memory-path -y) >/dev/null 2>&1
expect "mcp18 path change executed cleanly" test $? -eq 0
expect "mcp18 dedup held: 3 memories in target" \
    test "$(qdb "$NEW18" 'SELECT count(*) FROM memories')" = "3"
TAGS18=$(qdb "$NEW18" "SELECT tags FROM memories WHERE content='alpha memory one'")
if printf '%s' "$TAGS18" | grep -q 'imported:'; then ok "mcp18 provenance tag on imported row"; else bad "mcp18 provenance tag on imported row ($TAGS18)"; fi
META18=$(qdb "$NEW18" "SELECT metadata FROM memories WHERE content='alpha memory one'")
if printf '%s' "$META18" | grep -q 'merge_id'; then ok "mcp18 merge_id recorded in metadata"; else bad "mcp18 merge_id recorded in metadata ($META18)"; fi
expect "mcp18 complete edge merged, dangling skipped" \
    test "$(qdb "$NEW18" 'SELECT count(*) FROM memory_graph')" = "1"
expect "mcp18 belief merged" \
    test "$(qdb "$NEW18" 'SELECT count(*) FROM beliefs')" = "1"
FTS18=$(qdb "$NEW18" "SELECT count(*) FROM memory_content_fts WHERE memory_content_fts MATCH 'alpha'")
expect "mcp18 FTS index covers imported content" test "$FTS18" -ge 1
expect "mcp18 configs now use the new path" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].env.MCP_MEMORY_SQLITE_PATH == \"$NEW18\"' '$T18/.mcp.json'"

echo "=== mcp19: standalone memory-import (dry-run default, --execute, errors) ==="
T19=$BASE/t19; fresh t19
(cd "$T19" && "$MCP" add repo-memory -y) >/dev/null 2>&1
mkdir -p "$T19/.ai-files"
S19=$BASE/src19.db; D19=$BASE/dst19.db
python3 "$MEMFIX" "$S19" '[["one","a"],["two","a"]]' '[["one","two"]]' '[]'
python3 "$MEMFIX" "$D19" '[["two","b"],["three","b"]]' '[]' '[]'
python3 "$MEMFIX" "$T19/.ai-files/memory.db" '[["nine","n"]]' '[]' '[]'
OUT19=$( (cd "$T19" && AIFILES_MEMIMPORT_REEXEC=1 "$MCP" memory-import "$S19" "$D19") 2>&1)
if printf '%s' "$OUT19" | grep -q 'DRY-RUN'; then ok "mcp19 default run is a dry-run"; else bad "mcp19 default run is a dry-run"; fi
expect "mcp19 dry-run left target unchanged" \
    test "$(qdb "$D19" 'SELECT count(*) FROM memories')" = "2"
(cd "$T19" && AIFILES_MEMIMPORT_REEXEC=1 "$MCP" memory-import "$S19" "$D19" --execute) >/dev/null 2>&1
expect "mcp19 execute merged with dedup" \
    test "$(qdb "$D19" 'SELECT count(*) FROM memories')" = "3"
(cd "$T19" && AIFILES_MEMIMPORT_REEXEC=1 "$MCP" memory-import "$S19" --execute) >/dev/null 2>&1
expect "mcp19 omitted target defaults to configured DB path" \
    test "$(qdb "$T19/.ai-files/memory.db" 'SELECT count(*) FROM memories')" = "3"
expect_fail "mcp19 missing source fails" \
    bash -c "cd '$T19' && AIFILES_MEMIMPORT_REEXEC=1 '$MCP' memory-import '$BASE/no-such.db' '$D19'"
expect_fail "mcp19 missing target fails" \
    bash -c "cd '$T19' && AIFILES_MEMIMPORT_REEXEC=1 '$MCP' memory-import '$S19' '$BASE/no-target.db'"

echo "=== mcp20: aifiles.memory-db-path managed via ai-files-config ==="
T20=$BASE/t20; fresh t20
CFG="$REPO_ROOT/bin/ai-files-config"
(cd "$T20" && "$CFG" set memory-db-path /tmp/x.db) >/dev/null 2>&1
expect "mcp20 set memory-db-path" \
    test "$(git -C "$T20" config --local aifiles.memory-db-path)" = "/tmp/x.db"
expect "mcp20 get memory-db-path" \
    bash -c "cd '$T20' && '$CFG' get memory-db-path | grep -q '/tmp/x.db'"
(cd "$T20" && "$CFG" unset memory-db-path) >/dev/null 2>&1
expect "mcp20 unset clears key" \
    test -z "$(git -C "$T20" config --local aifiles.memory-db-path 2>/dev/null || true)"
expect_fail "mcp20 unknown key still rejected" \
    bash -c "cd '$T20' && '$CFG' set bogus-key v"

echo "=== mcp21: ai-files-setup realigns via memory-path (drift prompt, decline-safe) ==="
T21=$BASE/t21; fresh t21
mkdir -p "$T21/.ai-files"
(cd "$T21" && PATH="$SHIM:$PATH" "$MCP" add repo-memory -y) >/dev/null 2>&1
OLD21="$T21/.ai-files/memory.db"; NEW21="$T21/shared/memory2.db"
mkdir -p "$T21/shared"
python3 "$MEMFIX" "$OLD21" '[["one","a"]]' '[]' '[]'
python3 "$MEMFIX" "$NEW21" '[["two","b"]]' '[]' '[]'
SETUP_OUT21=$( (cd "$T21" && PATH="$SHIM:$PATH" AIFILES_MEMIMPORT_REEXEC=1 \
    MCP_MEMORY_SQLITE_PATH="$NEW21" "$SETUP") </dev/null 2>&1)
RC=$?
export SETUP_OUT21
expect "mcp21 setup exits 0 with env var set" test $RC -eq 0
# read -p prompts are suppressed without a tty, so the drift branch is proven
# by its decline message + the ABSENCE of the in-sync message the --check-ok
# path would print.
if printf '%s' "$SETUP_OUT21" | grep -q 'Keeping current memory DB paths'; then ok "mcp21 drift branch reached and declined (EOF default-no)"; else bad "mcp21 drift branch reached and declined"; fi
if printf '%s' "$SETUP_OUT21" | grep -q 'Memory DB path already in sync'; then bad "mcp21 drift was NOT detected (in-sync message present)"; else ok "mcp21 drift detected (no in-sync message)"; fi
expect "mcp21 configs NOT rewritten after decline" \
    bash -c "jq -e '.mcpServers[\"repo-memory\"].env.MCP_MEMORY_SQLITE_PATH == \".ai-files/memory.db\"' '$T21/.mcp.json'"

echo "=== mcp22: memory-import SERVICE mode via pipx env (embedding copy) ==="
# Real service-mode coverage: no AIFILES_MEMIMPORT_REEXEC guard here, so the
# helper auto-detects the pipx venv, re-execs into it, and copies embeddings
# through the sqlite-vec extension. CI installs the package via pipx
# (.github/workflows/tests.yml); hosts without it SKIP (mcp15 sqlite3 pattern).
PIPX_PY="$HOME/.local/pipx/venvs/mcp-memory-service/bin/python"
# When pipx's home is relocated, fall back to the `memory` CLI's interpreter
# (pipx entry scripts carry the venv python in their shebang).
if [[ ! -x "$PIPX_PY" ]] && command -v memory >/dev/null 2>&1; then
    CAND22=$(head -1 "$(command -v memory)" | sed 's/^#!//' | cut -d' ' -f1)
    [[ "$CAND22" == *python* && -x "$CAND22" ]] && PIPX_PY="$CAND22"
fi
if [[ -x "$PIPX_PY" ]]; then
    T22=$BASE/t22; fresh t22
    (cd "$T22" && "$MCP" add repo-memory -y) >/dev/null 2>&1
    S22=$BASE/src22.db; D22=$BASE/dst22.db
    "$PIPX_PY" - "$S22" "$D22" <<'PY22'
import sqlite3, sqlite_vec, hashlib, struct, sys

def chash(s):
    return hashlib.sha256(s.strip().lower().encode()).hexdigest()

def mkdb(path, contents):
    c = sqlite3.connect(path)
    c.enable_load_extension(True); sqlite_vec.load(c); c.enable_load_extension(False)
    c.executescript("""CREATE TABLE memories (id INTEGER PRIMARY KEY AUTOINCREMENT,
        content_hash TEXT UNIQUE NOT NULL, content TEXT NOT NULL, tags TEXT);
    CREATE VIRTUAL TABLE memory_embeddings USING vec0(
        content_embedding FLOAT[384] distance_metric=cosine, store TEXT partition key);""")
    for text in contents:
        cur = c.execute("INSERT INTO memories (content_hash, content) VALUES (?,?)",
                        (chash(text), text))
        seed = int(chash(text)[:8], 16)
        c.execute("INSERT INTO memory_embeddings (rowid, content_embedding, store) "
                  "VALUES (?,?, 'default')",
                  (cur.lastrowid, struct.pack("384f",
                      *[((seed >> (k % 32)) & 1) - 0.5 for k in range(384)])))
    c.commit(); c.close()

mkdb(sys.argv[1], ["t22 alpha", "t22 shared"])
mkdb(sys.argv[2], ["t22 shared", "t22 gamma"])
PY22
    expect "mcp22 helper env probe succeeds" "$REPO_ROOT/bin/ai-files-mcp-memory-import" --check-env
    OUT22=$( (cd "$T22" && "$MCP" memory-import "$S22" "$D22" --execute) 2>&1)
    export OUT22
    expect "mcp22 service mode selected (copy plan, not raw)" \
        bash -c "printf '%s' \"\$OUT22\" | grep -q 'copy (384-dim, service mode)'"
    qdb22() { "$PIPX_PY" -c 'import sqlite3, sqlite_vec, sys
c = sqlite3.connect(sys.argv[1])
c.enable_load_extension(True); sqlite_vec.load(c); c.enable_load_extension(False)
print(c.execute(sys.argv[2]).fetchone()[0])' "$1" "$2" 2>/dev/null; }
    expect "mcp22 dedup held in service mode" \
        test "$(qdb22 "$D22" 'SELECT count(*) FROM memories')" = "3"
    expect "mcp22 embeddings copied with rowid remap" \
        test "$(qdb22 "$D22" 'SELECT count(*) FROM memory_embeddings')" = "3"
else
    echo "SKIP mcp22 (mcp-memory-service pipx env not installed)"
fi

echo "=== mcp23: junit-report converter produces valid JUnit XML ==="
JUNIT="$REPO_ROOT/tests/junit-report.py"
L23="$BASE/fake-suite.log"; X23="$BASE/fake-junit.xml"; S23="$BASE/fake-summary.md"
cat > "$L23" <<'LOG23'
some setup noise
PASS: first check <with> "xml" & specials
FAIL: second check
SKIP tN (optional dependency missing)
PASS=1 FAIL=1
LOG23
python3 "$JUNIT" --out "$X23" --summary "$S23" "$L23" >/dev/null 2>&1
expect "mcp23 converter exits 0" test $? -eq 0
python3 - "$X23" "$S23" <<'PY23' >/dev/null 2>&1
import sys, xml.dom.minidom
doc = xml.dom.minidom.parse(sys.argv[1])
ts = doc.documentElement
assert ts.tagName == "testsuites" and ts.getAttribute("tests") == "3"
assert ts.getAttribute("failures") == "1" and ts.getAttribute("skipped") == "1"
suite, = doc.getElementsByTagName("testsuite")
cases = doc.getElementsByTagName("testcase")
assert len(cases) == 3
names = [c.getAttribute("name") for c in cases]
assert any("<with>" in n for n in names), names  # XML-escaped round-trip
assert len(doc.getElementsByTagName("failure")) == 1
assert len(doc.getElementsByTagName("skipped")) == 1
summary = open(sys.argv[2]).read()
assert "| fake-suite | 3 | 1 | 1 |" in summary and "**Total** | **3**" in summary
PY23
expect "mcp23 junit xml valid with correct counts + escaping" test $? -eq 0
expect_fail "mcp23 converter requires at least one log" python3 "$JUNIT" --out "$BASE/x.xml"

echo "=== mcp24: alwaysLoad propagates to secondaries + drift via list/sync/--check ==="
T24=$BASE/t24; fresh t24
(cd "$T24" && "$MCP" add codegraph -y) >/dev/null 2>&1
expect "mcp24 alwaysLoad in primary" \
    bash -c "jq -e '.mcpServers.codegraph.alwaysLoad == true' '$T24/.mcp.json'"
expect "mcp24 alwaysLoad converted into opencode + zcode" \
    bash -c "jq -e '.mcp.servers.codegraph.alwaysLoad == true' '$T24/opencode.json' && jq -e '.mcp.servers.codegraph.alwaysLoad == true' '$T24/zcode.json'"
expect "mcp24 autoApprove still absent in secondaries" \
    bash -c "jq -e '.mcp.servers.codegraph | has(\"autoApprove\") | not' '$T24/opencode.json' && jq -e '.mcp.servers.codegraph | has(\"autoApprove\") | not' '$T24/zcode.json'"
expect "mcp24 sync --check exit 0 when in sync" \
    bash -c "cd '$T24' && '$MCP' sync --check"
jq 'del(.mcp.servers.codegraph.alwaysLoad)' "$T24/zcode.json" > "$BASE/z24.tmp" && mv "$BASE/z24.tmp" "$T24/zcode.json"
expect_fail "mcp24 sync --check exit 1 on alwaysLoad drift" \
    bash -c "cd '$T24' && '$MCP' sync --check"
LIST_OUT=$(cd "$T24" && "$MCP" list)
export LIST_OUT
expect "mcp24 list marks codegraph diverged (~) in zcode column" \
    bash -c "printf '%s\n' \"\$LIST_OUT\" | awk '\$1==\"codegraph\"{exit !(\$4==\"~\")}'"
(cd "$T24" && "$MCP" sync -y) >/dev/null 2>&1
expect "mcp24 sync restores alwaysLoad in zcode" \
    bash -c "jq -e '.mcp.servers.codegraph.alwaysLoad == true' '$T24/zcode.json'"
expect "mcp24 back in sync" bash -c "cd '$T24' && '$MCP' sync --check"

echo "=== mcp25: sync --check is read-only (no creation, no writes) ==="
T25=$BASE/t25; fresh t25
printf '{"mcpServers":{"codegraph":{"type":"stdio","command":"codegraph","args":["serve","--mcp"],"alwaysLoad":true}}}\n' > "$T25/.mcp.json"
expect_fail "mcp25 absent secondaries count as drift (exit 1)" \
    bash -c "cd '$T25' && '$MCP' sync --check"
expect "mcp25 --check created no opencode.json" test ! -f "$T25/opencode.json"
expect "mcp25 --check created no zcode.json"    test ! -f "$T25/zcode.json"
BEFORE25="$(jq -Sc . "$T25/.mcp.json")"
(cd "$T25" && "$MCP" sync --check) >/dev/null 2>&1 || true
expect "mcp25 --check left .mcp.json unchanged" \
    test "$(jq -Sc . "$T25/.mcp.json")" = "$BEFORE25"

echo "=== mcp26: --force shares memory DB + session files at any path (merge, no override) ==="
T26=$BASE/t26; fresh t26
# Pre-existing shared state from OTHER clones: must never be overridden.
mkdir -p "$BASE/.ai-files-shared/sessions"
printf 'existing-shared-db' > "$BASE/.ai-files-shared/memory.db"
printf 'shared version' > "$BASE/.ai-files-shared/sessions/2026-01-01-0900-clash.md"
# This repo's local state: unique + clashing session files, default-path configs.
mkdir -p "$T26/.ai-files/sessions"
printf 'session body' > "$T26/.ai-files/sessions/2026-02-02-1000-test.md"
printf 'repo version' > "$T26/.ai-files/sessions/2026-01-01-0900-clash.md"
printf '2026-02-02-1000-test.md' > "$T26/.ai-files/sessions/.current-session"
printf 'x' > "$T26/.ai-files/memory.db"
cat > "$T26/.mcp.json" <<'JSON'
{ "mcpServers": { "repo-memory": { "type": "stdio", "command": "memory", "args": ["server"],
  "env": { "MCP_MEMORY_SQLITE_PATH": ".ai-files/memory.db", "MCP_MEMORY_STORAGE_BACKEND": "sqlite_vec" } } } }
JSON
cat > "$T26/opencode.json" <<'JSON'
{ "mcp": { "servers": { "repo-memory": { "type": "local", "command": ["memory","server"],
  "environment": { "MCP_MEMORY_SQLITE_PATH": ".ai-files/memory.db" } } } } }
JSON
# A previous setup run pins the then-current (repo-local) DB path:
git -C "$T26" config --local aifiles.memory-db-path "$T26/.ai-files/memory.db"
expect_fail "mcp26 --check still exits 1 when non-nested and not forced" \
    bash -c "cd '$T26' && '$MCP' shared-memory --check"
expect "mcp26 --check --force exits 0" \
    bash -c "cd '$T26' && '$MCP' shared-memory --check --force"
SM26=$(cd "$T26" && "$MCP" shared-memory -y --force 2>&1); RC=$?
export SM26
expect "mcp26 migration exits 0" test $RC -eq 0
expect "mcp26 forced label printed" \
    bash -c "printf '%s\n' \"\$SM26\" | grep -q 'Shared memory forced (--force)'"
expect "mcp26 shared dir created next to repo" test -d "$BASE/.ai-files-shared"
expect "mcp26 primary rewritten to shared path" \
    jqc "$T26/.mcp.json" '.mcpServers["repo-memory"].env.MCP_MEMORY_SQLITE_PATH == "../.ai-files-shared/memory.db"'
expect "mcp26 opencode rewritten to shared path" \
    jqc "$T26/opencode.json" '.mcp.servers["repo-memory"].environment.MCP_MEMORY_SQLITE_PATH == "../.ai-files-shared/memory.db"'
expect "mcp26 existing shared memory.db kept as is" \
    test "$(cat "$BASE/.ai-files-shared/memory.db")" = "existing-shared-db"
expect "mcp26 stale pin follows migration to shared path" \
    test "$(git -C "$T26" config --local aifiles.memory-db-path)" = "$BASE/.ai-files-shared/memory.db"
expect "mcp26 memory-path in sync after migration (no realign prompt later)" \
    bash -c "cd '$T26' && '$MCP' memory-path --check"
expect "mcp26 kept-as-is message printed" \
    bash -c "printf '%s\n' \"\$SM26\" | grep -q 'kept as is'"
expect "mcp26 unique session file merged into shared folder" \
    test -f "$BASE/.ai-files-shared/sessions/2026-02-02-1000-test.md"
expect "mcp26 .current-session merged into shared folder" \
    test -f "$BASE/.ai-files-shared/sessions/.current-session"
expect "mcp26 clashing shared session NOT overridden" \
    test "$(cat "$BASE/.ai-files-shared/sessions/2026-01-01-0900-clash.md")" = "shared version"
expect "mcp26 .ai-files/sessions is the expected relative symlink" \
    test "$(readlink "$T26/.ai-files/sessions")" = "../../.ai-files-shared/sessions"
expect "mcp26 session content readable through symlink" \
    test "$(cat "$T26/.ai-files/sessions/2026-02-02-1000-test.md")" = "session body"
expect "mcp26 .current-session readable through symlink" \
    test "$(cat "$T26/.ai-files/sessions/.current-session")" = "2026-02-02-1000-test.md"
SM26B=$(cd "$T26" && "$MCP" shared-memory -y --force 2>&1); RC=$?
export SM26B
expect "mcp26 idempotent second run exits 0" test $RC -eq 0
expect "mcp26 second run reports sessions already shared" \
    bash -c "printf '%s\n' \"\$SM26B\" | grep -q 'Session files already shared'"
expect "mcp26 second run keeps session files" \
    test -f "$BASE/.ai-files-shared/sessions/2026-02-02-1000-test.md"
rm -rf "$BASE/.ai-files-shared"

echo ""
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
