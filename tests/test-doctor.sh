#!/usr/bin/env bash
# Test suite for ai-files-doctor: drift detection (misplaced .ai-files-shared,
# dead config paths, split sessions), --fix absorb/promote, legit layouts clean.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCTOR="${DOCTOR:-$REPO_ROOT/bin/ai-files-doctor}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

command -v jq >/dev/null 2>&1 || { echo "jq required"; exit 1; }
command -v git >/dev/null 2>&1 || { echo "git required"; exit 1; }

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-doctor-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

mk_db() { # mk_db <path> <rows> [prefix] — minimal repo-memory schema with <rows> memories
python3 - "$1" "$2" "${3:-hash}" <<'PY'
import sqlite3, sys
db, n, pre = sys.argv[1], int(sys.argv[2]), sys.argv[3]
con = sqlite3.connect(db)
con.execute("CREATE TABLE memories (id INTEGER PRIMARY KEY, content_hash TEXT, content TEXT, tags TEXT, metadata TEXT, created_at REAL, updated_at REAL, created_at_iso TEXT, updated_at_iso TEXT)")
for i in range(n):
    con.execute("INSERT INTO memories (content_hash, content, tags, metadata, created_at, updated_at, created_at_iso, updated_at_iso) VALUES (?,?,?,?,?,?,?,?)",
                (f"{pre}{i}", f"memory {pre}{i}", "test", "{}", 1.0+i, 1.0+i, "2026-01-01T00:00:00", "2026-01-01T00:00:00"))
con.commit(); con.close()
PY
}

mk_configs() { # mk_configs <repo-dir> <db-rel-path> — mirrors real-world shapes,
    # incl. the stale mcp.servers duplicate sometimes left inside opencode.json
    local d="$1" p="$2"
    cat > "$d/.mcp.json" <<EOF
{"mcpServers":{"repo-memory":{"type":"stdio","command":"memory","args":["server"],"env":{"MCP_MEMORY_SQLITE_PATH":"$p","MCP_MEMORY_STORAGE_BACKEND":"sqlite_vec"}}}}
EOF
    cat > "$d/opencode.json" <<EOF
{"mcp":{"repo-memory":{"type":"local","command":["memory","server"],"enabled":true,"environment":{"MCP_MEMORY_SQLITE_PATH":"$p"}},"servers":{"repo-memory":{"type":"stdio","command":"memory","args":["server"],"environment":{"MCP_MEMORY_SQLITE_PATH":"$p"}}}}}
EOF
    cat > "$d/zcode.json" <<EOF
{"mcp":{"servers":{"repo-memory":{"type":"stdio","command":"memory","args":["server"],"environment":{"MCP_MEMORY_SQLITE_PATH":"$p"}}}}}
EOF
}

mk_repo() { # mk_repo <dir> — git repo with bare .ai-files
    mkdir -p "$1/.ai-files"
    git -C "$1" init -q --template= 2>/dev/null
    git -C "$1" config user.email t@t; git -C "$1" config user.name t
}

########## T1-T3: drift fixture (mirrors the real ansible case) ##########
R="$BASE/repo"; mk_repo "$R"
mk_configs "$R" "../.ai-files-shared/memory.db"
mkdir -p "$BASE/.ai-files-shared"                    # empty parent-level orphan
mkdir -p "$R/.ai-files-shared/sessions"              # misplaced shared INSIDE repo
mk_db "$R/.ai-files-shared/memory.db" 2
echo "s1" > "$R/.ai-files-shared/sessions/2026-12-29-one.md"
echo "s2" > "$R/.ai-files-shared/sessions/2026-12-30-two.md"
echo "cur" > "$R/.ai-files-shared/sessions/.current-session"

echo "=== T1: doctor reports drift anomalies ==="
OUT="$(bash "$DOCTOR" "$R" 2>&1)"; RC=$?
[[ $RC -eq 1 ]] && ok "T1 exit 1 on drift" || bad "T1 exit 1 on drift (got $RC)"
grep -q "ANOMALY: .ai-files has no memory.db" <<<"$OUT" && ok "T1 flags missing .ai-files db" || bad "T1 missing-db: $OUT"
grep -q "misplaced INSIDE the repo root" <<<"$OUT" && ok "T1 flags misplaced shared dir" || bad "T1 misplaced: $OUT"
grep -q "MISSING db" <<<"$OUT" && ok "T1 flags dead config path" || bad "T1 dead path: $OUT"
grep -q "empty orphan at $BASE/.ai-files-shared" <<<"$OUT" && ok "T1 flags parent orphan" || bad "T1 orphan: $OUT"
grep -q "Recommended fix: absorb" <<<"$OUT" && ok "T1 recommends absorb (parent orphan)" || bad "T1 recommend: $OUT"

echo "=== T2: doctor --dry-run changes nothing ==="
OUT="$(bash "$DOCTOR" "$R" --dry-run 2>&1)"
grep -q "would: merge sessions" <<<"$OUT" && ok "T2 dry-run lists steps" || bad "T2 dry-run: $OUT"
[[ -f "$R/.ai-files-shared/memory.db" ]] && ok "T2 dry-run kept db" || bad "T2 dry-run kept db"
[[ ! -f "$R/.ai-files/memory.db" ]] && ok "T2 dry-run created no db" || bad "T2 dry-run created no db"

echo "=== T3: doctor --fix -y absorbs and repoints ==="
OUT="$(bash "$DOCTOR" "$R" --fix -y 2>&1)"; RC=$?
[[ -f "$R/.ai-files/memory.db" ]] && ok "T3 master db seeded" || bad "T3 master db seeded"
N=$(python3 -c "import sqlite3;print(sqlite3.connect('$R/.ai-files/memory.db').execute('SELECT COUNT(*) FROM memories').fetchone()[0])" 2>/dev/null || echo err)
[[ "$N" == "2" ]] && ok "T3 all 2 memories present" || bad "T3 memory count: $N"
[[ -f "$R/.ai-files/sessions/2026-12-29-one.md" && -f "$R/.ai-files/sessions/.current-session" ]] \
    && ok "T3 sessions merged into .ai-files" || bad "T3 sessions merged"
grep -q '\.ai-files/memory\.db' "$R/.mcp.json" && ok "T3 .mcp.json repointed" || bad "T3 .mcp.json: $(cat "$R/.mcp.json")"
grep -q '\.ai-files/memory\.db' "$R/zcode.json" && ok "T3 zcode.json repointed" || bad "T3 zcode.json repointed"
! grep -rq 'ai-files-shared/memory' "$R/.mcp.json" "$R/opencode.json" "$R/zcode.json" \
    && ok "T3 no stale db path left in configs (sweep)" || bad "T3 sweep left a dead path"
ls -d "$R/.ai-files-shared.bak."* >/dev/null 2>&1 && ok "T3 misplaced dir archived" || bad "T3 archived"
[[ ! -e "$R/.ai-files-shared" ]] && ok "T3 misplaced dir gone" || bad "T3 misplaced dir gone"
[[ ! -e "$BASE/.ai-files-shared" ]] && ok "T3 parent orphan removed" || bad "T3 parent orphan removed"
PIN="$(git -C "$R" config --local --get aifiles.memory-db-path 2>/dev/null)"
[[ "$PIN" == "$R/.ai-files/memory.db" ]] && ok "T3 aifiles.memory-db-path pinned" || bad "T3 pin: $PIN"

echo "=== T4: doctor clean after fix ==="
OUT="$(bash "$DOCTOR" "$R" 2>&1)"; RC=$?
[[ $RC -eq 0 ]] && ok "T4 exit 0 after fix" || bad "T4 exit 0 after fix (got $RC): $OUT"
grep -q "no structural anomalies" <<<"$OUT" && ok "T4 clean report" || bad "T4 clean: $OUT"

########## T5: legit shared mode is NOT an anomaly ##########
RS="$BASE/shared-repo"; mk_repo "$RS"
mkdir -p "$BASE/.ai-files-shared/sessions"
mk_db "$BASE/.ai-files-shared/memory.db" 1
echo "x" > "$BASE/.ai-files-shared/sessions/x.md"
mkdir -p "$RS/.ai-files"
ln -s "../../.ai-files-shared/sessions" "$RS/.ai-files/sessions"
mk_configs "$RS" "../.ai-files-shared/memory.db"
OUT="$(bash "$DOCTOR" "$RS" 2>&1)"; RC=$?
[[ $RC -eq 0 ]] && ok "T5 shared mode exits 0" || bad "T5 shared mode exits 0 (got $RC): $OUT"
grep -q "shared memory mode active" <<<"$OUT" && ok "T5 recognizes shared mode" || bad "T5 shared mode: $OUT"
grep -q "ANOMALY" <<<"$OUT" && bad "T5 no anomalies in shared mode" || ok "T5 no anomalies in shared mode"

########## T6: clean per-repo layout ##########
RP="$BASE/perrepo"; mk_repo "$RP"
mkdir -p "$RP/.ai-files/sessions"
mk_db "$RP/.ai-files/memory.db" 1
echo "x" > "$RP/.ai-files/sessions/x.md"
mk_configs "$RP" ".ai-files/memory.db"
OUT="$(bash "$DOCTOR" "$RP" 2>&1)"; RC=$?
[[ $RC -eq 0 ]] && ok "T6 per-repo exits 0" || bad "T6 per-repo exits 0 (got $RC): $OUT"

########## T7: promote recommended + applied when parent shared in use ##########
NP="$BASE/nest-parent"; RN="$NP/nested"; mk_repo "$RN"
mkdir -p "$NP/.ai-files-shared/sessions"     # parent shared HAS data -> siblings
mk_db "$NP/.ai-files-shared/memory.db" 1 p1
mkdir -p "$RN/.ai-files-shared/sessions"     # misplaced local shared
mk_db "$RN/.ai-files-shared/memory.db" 3 n1
echo "n" > "$RN/.ai-files-shared/sessions/nested.md"
mk_configs "$RN" "../.ai-files-shared/memory.db"
OUT="$(bash "$DOCTOR" "$RN" 2>&1)"
grep -q "Recommended fix: promote" <<<"$OUT" && ok "T7 recommends promote (parent in use)" || bad "T7 recommend: $OUT"
OUT="$(bash "$DOCTOR" "$RN" --fix -y --promote 2>&1)"
N=$(python3 -c "import sqlite3;print(sqlite3.connect('$NP/.ai-files-shared/memory.db').execute('SELECT COUNT(*) FROM memories').fetchone()[0])" 2>/dev/null || echo err)
[[ "$N" == "4" ]] && ok "T7 dbs merged into parent (1+3=4)" || bad "T7 parent count: $N"
[[ -f "$NP/.ai-files-shared/sessions/nested.md" ]] && ok "T7 sessions promoted" || bad "T7 sessions promoted"
[[ "$(readlink "$RN/.ai-files/sessions")" == "../../.ai-files-shared/sessions" ]] \
    && ok "T7 sessions symlinked" || bad "T7 symlink: $(readlink "$RN/.ai-files/sessions" 2>/dev/null)"
[[ ! -e "$RN/.ai-files-shared" ]] && ok "T7 misplaced dir gone" || bad "T7 misplaced dir gone"
OUT="$(bash "$DOCTOR" "$RN" 2>&1)"; RC=$?
[[ $RC -eq 0 ]] && ok "T7 clean after promote" || bad "T7 clean after promote (got $RC): $OUT"

echo
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]] || exit 1
