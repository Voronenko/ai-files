#!/usr/bin/env bash
# Test suite for ai-files-session-merge.
set -uo pipefail

TOOL="${TOOL:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/ai-files-session-merge}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-session-merge-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

M="$BASE/master"; I="$BASE/import"
mkdir -p "$M/sessions" "$I/sessions"

# ssm1: missing files are copied
echo "a" > "$I/sessions/a.md"
echo "b" > "$I/sessions/b.md"
echo "cur" > "$I/sessions/.current-session"
OUT="$("$TOOL" "$M" "$I")"
[[ -f "$M/sessions/a.md" && -f "$M/sessions/b.md" ]] && ok "ssm1 missing files copied" || bad "ssm1 missing files copied"
[[ -f "$M/sessions/.current-session" ]] && ok "ssm1 .current-session copied (dotfile)" || bad "ssm1 .current-session copied"
grep -q "Copied 3 file(s)" <<<"$OUT" && ok "ssm1 count reported" || bad "ssm1 count: $OUT"

# ssm2: name clash, import newer -> import wins
echo "old" > "$M/sessions/a.md"
touch -d "2026-01-01" "$M/sessions/a.md"
touch -d "2026-06-01" "$I/sessions/a.md"
"$TOOL" "$M" "$I" >/dev/null
[[ "$(cat "$M/sessions/a.md")" == "a" ]] && ok "ssm2 newer import wins clash" || bad "ssm2 newer import wins clash"

# ssm3: name clash, master newer -> kept
# Pin the import into the fixed past rather than dating master into the
# future: future dates expire (2027-01-01 is today) and break the suite
# for good. "now" > 2026-06-01 holds forever, matching ssm2's style.
echo "master-new" > "$M/sessions/b.md"
touch -d "2026-06-01" "$I/sessions/b.md"
OUT="$("$TOOL" "$M" "$I")"
[[ "$(cat "$M/sessions/b.md")" == "master-new" ]] && ok "ssm3 newer master kept" || bad "ssm3 newer master kept"
grep -q "kept 3" <<<"$OUT" && ok "ssm3 kept count reported" || bad "ssm3 kept count: $OUT"

# ssm4: dry-run changes nothing
rm -f "$M/sessions/c.md"
echo "c" > "$I/sessions/c.md"
OUT="$("$TOOL" "$M" "$I" --dry-run)"
[[ ! -f "$M/sessions/c.md" ]] && ok "ssm4 dry-run copies nothing" || bad "ssm4 dry-run copies nothing"
grep -q "would copy: c.md" <<<"$OUT" && ok "ssm4 dry-run lists action" || bad "ssm4 dry-run lists action: $OUT"

# ssm5: import side without sessions dir -> graceful no-op
I2="$BASE/import2"; mkdir -p "$I2"
OUT="$("$TOOL" "$M" "$I2")"; RC=$?
[[ $RC -eq 0 ]] && ok "ssm5 no import sessions dir exits 0" || bad "ssm5 no import sessions dir exits 0 ($RC)"
grep -q "nothing to merge" <<<"$OUT" && ok "ssm5 says nothing to merge" || bad "ssm5 says nothing to merge: $OUT"

# ssm6: master without sessions dir -> created
M2="$BASE/master2"; mkdir -p "$M2"
"$TOOL" "$M2" "$I" >/dev/null
[[ -f "$M2/sessions/a.md" ]] && ok "ssm6 master sessions dir created" || bad "ssm6 master sessions dir created"

# ssm7: master sessions symlink -> refused
M3="$BASE/master3"; mkdir -p "$M3/.ai-files-shared/sessions" "$M3/.ai-files"
ln -s ../.ai-files-shared/sessions "$M3/.ai-files/sessions"
OUT="$("$TOOL" "$M3/.ai-files" "$I" 2>&1)"; RC=$?
[[ $RC -ne 0 ]] && ok "ssm7 symlink master refused" || bad "ssm7 symlink master refused"
grep -q "refusing" <<<"$OUT" && ok "ssm7 refusal message" || bad "ssm7 refusal message: $OUT"

echo
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]] || exit 1
