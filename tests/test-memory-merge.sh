#!/usr/bin/env bash
# Test suite for ai-files-memory-merge (hermetic: synthetic sqlite fixtures, no
# memory CLI — runs anywhere, incl. CI).
set -euo pipefail

TOOL="${TOOL:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/ai-files-memory-merge}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mk_db() { # mk_db <path> <prefix> <rows>
python3 - "$1" "$2" "$3" <<'PY'
import sqlite3, sys
db, pre, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
con = sqlite3.connect(db)
con.execute("CREATE TABLE memories (id INTEGER PRIMARY KEY, content_hash TEXT, content TEXT, tags TEXT, metadata TEXT, created_at REAL, updated_at REAL, created_at_iso TEXT, updated_at_iso TEXT)")
for i in range(n):
    con.execute("INSERT INTO memories (content_hash, content, tags, metadata, created_at, updated_at, created_at_iso, updated_at_iso) VALUES (?,?,?,?,?,?,?,?)",
                (f"{pre}{i}", f"memory {pre}{i}", "test", "{}", 1.0+i, 1.0+i, "2026-01-01T00:00:00", "2026-01-01T00:00:00"))
con.commit(); con.close()
PY
}
add_row() { # add_row <path> <hash-prefix> — insert one row into an EXISTING db
python3 - "$1" "$2" <<'PY'
import sqlite3, sys
db, pre = sys.argv[1], sys.argv[2]
con = sqlite3.connect(db)
con.execute("INSERT INTO memories (content_hash, content, tags, metadata, created_at, updated_at, created_at_iso, updated_at_iso) VALUES (?,?,?,?,?,?,?,?)",
            (f"{pre}_extra", f"memory {pre} extra", "test", "{}", 9.0, 9.0, "2026-02-02T00:00:00", "2026-02-02T00:00:00"))
con.commit(); con.close()
PY
}
count() { python3 -c "import sqlite3;print(sqlite3.connect('file:$1?mode=ro',uri=True).execute('SELECT COUNT(*) FROM memories').fetchone()[0])"; }

# Scenario 1 (mem1): both dbs exist -> hash-dedup merge + session copy/overwrite
MASTER="$TMP/master"; IMPORT="$TMP/import"
mkdir -p "$MASTER/sessions" "$IMPORT/sessions"
mk_db "$MASTER/memory.db" m 2
echo "master session" > "$MASTER/sessions/master-only.md"
echo "shared" > "$MASTER/sessions/shared.md"
touch -d "2026-01-01" "$MASTER/sessions/shared.md"
# import = master + one extra memory + newer shared session + its own session
cp "$MASTER/memory.db" "$IMPORT/memory.db"
add_row "$IMPORT/memory.db" i
echo "shared newer" > "$IMPORT/sessions/shared.md"
touch -d "2027-01-01" "$IMPORT/sessions/shared.md"
echo "import session" > "$IMPORT/sessions/import-only.md"

# --keep-roles: the import db is newer by mtime; the scripted destination is explicit
"$TOOL" "$MASTER" "$IMPORT" --keep-roles >/dev/null
N=$(count "$MASTER/memory.db")
test "$N" = "3" || { echo "FAIL: merged count $N, want 3 (2 master + 1 import-only)"; exit 1; }
test -f "$MASTER/sessions/import-only.md" || { echo "FAIL: import session missing"; exit 1; }
test "$(cat "$MASTER/sessions/shared.md")" = "shared newer" || { echo "FAIL: newer session did not win"; exit 1; }
test -f "$MASTER/sessions/master-only.md" || { echo "FAIL: master session missing"; exit 1; }
echo "PASS: mem1 hash-dedup merge + sessions (newer mtime wins)"

# Scenario 2 (mem2): master WITHOUT memory.db -> seeded from import snapshot; dry-run no-op
M2="$TMP/master-nodb"; I2="$TMP/import-db"
mkdir -p "$M2/sessions" "$I2/sessions"
mk_db "$I2/memory.db" s 2
echo "seed session" > "$I2/sessions/seeded.md"

"$TOOL" "$M2" "$I2" --dry-run >/dev/null
test ! -f "$M2/memory.db" || { echo "FAIL: dry-run created master db"; exit 1; }

"$TOOL" "$M2" "$I2" >/dev/null
test -f "$M2/memory.db" || { echo "FAIL: master db not seeded"; exit 1; }
test "$(count "$M2/memory.db")" = "2" || { echo "FAIL: seeded db wrong row count"; exit 1; }
test -f "$M2/sessions/seeded.md" || { echo "FAIL: seeded sessions missing"; exit 1; }
echo "PASS: mem2 db-less master seeded (snapshot) + dry-run no-op"

# Scenario 3 (mem3): import side WITHOUT db -> sessions-only merge, master db untouched
BARE="$TMP/bare"; mkdir -p "$BARE/sessions"
echo "bare session" > "$BARE/sessions/bare.md"
N_BEFORE=$(count "$M2/memory.db")
"$TOOL" "$M2" "$BARE" >/dev/null
N_AFTER=$(count "$M2/memory.db")
test "$N_BEFORE" = "$N_AFTER" || { echo "FAIL: sessions-only merge touched the db"; exit 1; }
test -f "$M2/sessions/bare.md" || { echo "FAIL: bare session not merged"; exit 1; }
echo "PASS: mem3 sessions-only merge leaves db untouched"

echo "================================"
echo "PASS=3 FAIL=0"
