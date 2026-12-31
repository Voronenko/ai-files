#!/usr/bin/env bash
set -euo pipefail

TOOL="${TOOL:-/home/slavko/ai-files/bin/ai-files-memory-merge}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

MASTER="$TMP/master"
IMPORT="$TMP/import"
mkdir -p "$MASTER/sessions" "$IMPORT/sessions"

# base master from project .ai-files
cp -a /home/slavko/ai-files/.ai-files/* "$MASTER/" 2>/dev/null || true
# import from a copy with one extra memory added via sqlite
cp -a /home/slavko/ai-files/.ai-files/* "$IMPORT/" 2>/dev/null || true

# add a distinct memory to import db
python3 - "$IMPORT/memory.db" <<'PY'
import sqlite3, sys, time
db=sys.argv[1]
con=sqlite3.connect(db)
con.execute("""INSERT INTO memories (content_hash,content,tags,memory_type,metadata,created_at,updated_at,created_at_iso,updated_at_iso)
VALUES ('testhash123','merged test memory','test','note','{}',?,?,?,?)""",
 (time.time(),time.time(), '2026-01-01T00:00:00','2026-01-01T00:00:00'))
con.commit(); con.close()
PY

# add session files
echo "master session" > "$MASTER/sessions/master-only.md"
echo "import session" > "$IMPORT/sessions/import-only.md"
echo "shared" > "$MASTER/sessions/shared.md"
echo "shared newer" > "$IMPORT/sessions/shared.md"

before=$(MCP_MEMORY_SQLITE_PATH="$MASTER/memory.db" MCP_MEMORY_STORAGE_BACKEND=sqlite_vec memory status | grep -o 'Memories: [0-9]*' | grep -o '[0-9]*')
echo "before=$before"

"$TOOL" "$MASTER" "$IMPORT"

after=$(MCP_MEMORY_SQLITE_PATH="$MASTER/memory.db" MCP_MEMORY_STORAGE_BACKEND=sqlite_vec memory status | grep -o 'Memories: [0-9]*' | grep -o '[0-9]*')
echo "after=$after"

test "$after" -gt "$before" || { echo "DB merge count did not increase"; exit 1; }
test -f "$MASTER/sessions/import-only.md" || { echo "import session missing"; exit 1; }
test "$(cat "$MASTER/sessions/shared.md")" = "shared newer" || { echo "session overwrite failed"; exit 1; }
test -f "$MASTER/sessions/master-only.md" || { echo "master session missing"; exit 1; }

echo "PASS: db + sessions merged (verified by memory CLI)"

# Scenario 2: master WITHOUT memory.db -> seeded from import snapshot (hermetic)
M2="$TMP/master-nodb"; I2="$TMP/import-db"
mkdir -p "$M2/sessions" "$I2/sessions"
python3 - "$I2/memory.db" <<'PY'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.execute("CREATE TABLE memories (id INTEGER PRIMARY KEY, content_hash TEXT, content TEXT, tags TEXT, metadata TEXT, created_at REAL, updated_at REAL, created_at_iso TEXT, updated_at_iso TEXT)")
for i in range(2):
    con.execute("INSERT INTO memories (content_hash, content, tags, metadata, created_at, updated_at, created_at_iso, updated_at_iso) VALUES (?,?,?,?,?,?,?,?)",
                (f"h{i}", f"m{i}", "t", "{}", 1.0+i, 1.0+i, "2026-01-01T00:00:00", "2026-01-01T00:00:00"))
con.commit(); con.close()
PY
echo "seed session" > "$I2/sessions/seeded.md"

# dry-run first: must not create the master db
"$TOOL" "$M2" "$I2" --dry-run >/dev/null
test ! -f "$M2/memory.db" || { echo "FAIL: dry-run created master db"; exit 1; }

"$TOOL" "$M2" "$I2" >/dev/null
test -f "$M2/memory.db" || { echo "FAIL: master db not seeded"; exit 1; }
N=$(python3 -c "import sqlite3;print(sqlite3.connect('$M2/memory.db').execute('SELECT COUNT(*) FROM memories').fetchone()[0])")
test "$N" = "2" || { echo "FAIL: seeded db has $N rows, want 2"; exit 1; }
test -f "$M2/sessions/seeded.md" || { echo "FAIL: seeded sessions missing"; exit 1; }

# Scenario 3: import side WITHOUT db -> sessions-only merge, master db untouched
BARE="$TMP/bare"; mkdir -p "$BARE/sessions"
echo "bare session" > "$BARE/sessions/bare.md"
N_BEFORE=$(python3 -c "import sqlite3;print(sqlite3.connect('$M2/memory.db').execute('SELECT COUNT(*) FROM memories').fetchone()[0])")
"$TOOL" "$M2" "$BARE" >/dev/null
N_AFTER=$(python3 -c "import sqlite3;print(sqlite3.connect('$M2/memory.db').execute('SELECT COUNT(*) FROM memories').fetchone()[0])")
test "$N_BEFORE" = "$N_AFTER" || { echo "FAIL: sessions-only merge touched the db"; exit 1; }
test -f "$M2/sessions/bare.md" || { echo "FAIL: bare session not merged"; exit 1; }

echo "PASS: db-less master seeded (snapshot) + sessions-only merge"
