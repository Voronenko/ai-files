#!/usr/bin/env bash
# Test suite for `bin/hostsupdater` (hosts file IP -> hostname alias manager).
# CLI contract per test.txt ("hostalias 1.0.0" spec): list/add/remove + help,
# command aliases, global options before or after the command, --dry-run,
# --force, -c HOSTALIAS tagging, timestamped backups, HOSTALIAS_FILE /
# HOSTALIAS_BACKUP_DIR env.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HS="$REPO_ROOT/bin/hostsupdater"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-hostsupdater-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT
F="$BASE/hosts"
BK="$BASE/backups"
export HOSTALIAS_BACKUP_DIR="$BK"

init_hosts() {
    printf '127.0.0.1\tlocalhost\n' > "$F"
    printf '::1\tlocalhost ip6-localhost ip6-loopback\n' >> "$F"
    printf '10.0.0.5\talpha.test beta.test\t# managed by test\n' >> "$F"
    printf '0:0:0:0:0:0:0:2\tv6.test\n' >> "$F"
}

run() { # run <file> <args...> — captures OUT/RC
    local file="$1"; shift
    OUT=$("$HS" --file "$file" "$@" </dev/null 2>&1); RC=$?
}
runraw() { OUT=$("$HS" "$@" </dev/null 2>&1); RC=$?; }
has()   { grep -q "$1" "$F"; }
lacks() { ! grep -q "$1" "$F"; }
nbk()   { ls -1 "$BK" 2>/dev/null | wc -l; }

echo "=== H1: no args prints full help, exit 0 ==="
runraw
[ "$RC" -eq 0 ] && ok "h1 exit 0" || bad "h1 exit 0 (got $RC)"
for s in USAGE COMMANDS "GLOBAL OPTIONS" ENVIRONMENT "HOW IT WRITES" EXAMPLES "EXIT CODES"; do
    echo "$OUT" | grep -q "$s" && ok "h1 section $s" || bad "h1 section $s"
done
for c in list add remove help; do
    echo "$OUT" | grep -qw "$c" && ok "h1 command $c documented" || bad "h1 command $c documented"
done
if echo "$OUT" | grep -q "remove-all"; then bad "h1 remove-all gone"; else ok "h1 remove-all gone"; fi

echo "=== H2: --help, help command and -V ==="
runraw --help
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "EXIT CODES" \
    && ok "h2 --help exit 0, full text" || bad "h2 --help (rc=$RC)"
runraw help
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "GLOBAL OPTIONS" \
    && ok "h2 help command exit 0" || bad "h2 help command (rc=$RC)"
runraw -V
[ "$RC" -eq 0 ] && echo "$OUT" | grep -qx "hostsupdater 1.0.0" \
    && ok "h2 -V version" || bad "h2 -V (rc=$RC out=$OUT)"

echo "=== H3: usage errors exit 2 ==="
runraw frobnicate
[ "$RC" -eq 2 ] && ok "h3 unknown command" || bad "h3 unknown command (got $RC)"
init_hosts
run "$F" list 10.0.0.5
[ "$RC" -eq 2 ] && ok "h3 'list <ip>' gone (spec-literal)" || bad "h3 list <ip> (got $RC)"
run "$F" remove-all 10.0.0.5
[ "$RC" -eq 2 ] && ok "h3 'remove-all' gone (spec-literal)" || bad "h3 remove-all (got $RC)"
run "$F" add not-an-ip x.test
[ "$RC" -eq 2 ] && ok "h3 invalid ip exit 2" || bad "h3 invalid ip (got $RC)"
run "$F" add 10.0.0.9 "bad name"
[ "$RC" -eq 2 ] && ok "h3 invalid name exit 2" || bad "h3 invalid name (got $RC)"
run "$F" remove 10.0.0
[ "$RC" -eq 2 ] && ok "h3 ip-like name rejected exit 2" || bad "h3 ip-like (got $RC)"

echo "=== H4: list shows entries as line-no/ip/names/comment ==="
init_hosts
run "$F" list
[ "$RC" -eq 0 ] && ok "h4 exit 0" || bad "h4 exit 0 (got $RC)"
E=$(printf '3\t10.0.0.5\talpha.test beta.test\t# managed by test')
echo "$OUT" | grep -qx "$E" && ok "h4 entry row with trailing comment" || bad "h4 entry row (got: $OUT)"
E=$(printf '4\t::2\tv6.test')
echo "$OUT" | grep -qx "$E" && ok "h4 ipv6 canonicalized" || bad "h4 ipv6 row (got: $OUT)"

echo "=== H5: list hides comments/blanks unless -a ==="
printf '# top comment\n\n127.0.0.1\tlocalhost\n10.0.0.5\talpha.test\t# VAGRANT: 9182\n' > "$F"
run "$F" list
if echo "$OUT" | grep -q "top comment"; then bad "h5 comment hidden"; else ok "h5 comment hidden"; fi
E=$(printf '3\t127.0.0.1\tlocalhost')
echo "$OUT" | grep -qx "$E" && ok "h5 physical line numbers kept" || bad "h5 numbering (got: $OUT)"
run "$F" list -a
E=$(printf '1\t# top comment')
echo "$OUT" | grep -qx "$E" && ok "h5 -a shows comment lines" || bad "h5 -a comment (got: $OUT)"
E=$(printf '2\t')
echo "$OUT" | grep -qx "$E" && ok "h5 -a shows blank lines" || bad "h5 -a blank (got: $OUT)"
E=$(printf '4\t10.0.0.5\talpha.test\t# VAGRANT: 9182')
echo "$OUT" | grep -qx "$E" && ok "h5 -a shows VAGRANT comment" || bad "h5 -a vagrant (got: $OUT)"

echo "=== H6: add new ip appends and creates a backup of the original ==="
init_hosts
cp "$F" "$F.orig"
run "$F" add 10.0.0.9 new.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*new.test" \
    && ok "h6 appended new entry" || bad "h6 appended (rc=$RC)"
B=$(find "$BK" -type f 2>/dev/null | head -1)
[ -n "$B" ] && cmp -s "$B" "$F.orig" \
    && ok "h6 backup holds the original" || bad "h6 backup ($B)"

echo "=== H7: add merges onto existing line, comment preserved ==="
init_hosts
run "$F" add 10.0.0.5 gamma.test
[ "$RC" -eq 0 ] && has "alpha.test" && has "gamma.test" && has "# managed by test" \
    && ok "h7 names kept + comment preserved" || bad "h7 extend (rc=$RC)"

echo "=== H8: multi-name add, partial merge ==="
init_hosts
run "$F" add 10.0.0.9 a.test b.test
[ "$RC" -eq 0 ] && has "$(printf '10.0.0.9\ta.test b.test')" \
    && ok "h8 both names on new line" || bad "h8 multi-add (rc=$RC)"
run "$F" add 10.0.0.9 a.test c.test
[ "$RC" -eq 0 ] && has "$(printf '10.0.0.9\ta.test b.test c.test')" \
    && ok "h8 missing name merged, present skipped" || bad "h8 merge (rc=$RC)"

echo "=== H9: re-add is a no-op, file and backups untouched ==="
init_hosts
cp "$F" "$F.before"
N=$(nbk)
run "$F" add 10.0.0.5 alpha.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" && [ "$(nbk)" -eq "$N" ] \
    && ok "h9 idempotent, no write, no backup" || bad "h9 idempotent (rc=$RC)"

echo "=== H10: remove one name keeps rest + comment ==="
init_hosts
run "$F" remove 10.0.0.5 alpha.test
[ "$RC" -eq 0 ] && lacks "alpha.test" && has "beta.test" && has "# managed by test" \
    && ok "h10 targeted removal" || bad "h10 remove one (rc=$RC)"

echo "=== H11: removing the last name drops the line ==="
init_hosts
run "$F" remove 10.0.0.5 alpha.test
run "$F" remove 10.0.0.5 beta.test
[ "$RC" -eq 0 ] && lacks "10.0.0.5" \
    && ok "h11 line dropped" || bad "h11 drop line (rc=$RC)"

echo "=== H12: removing an absent name is a no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" remove 10.0.0.5 absent.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h12 idempotent, file untouched" || bad "h12 idempotent (rc=$RC)"

echo "=== H13: 'localhost' is protected without --force ==="
init_hosts
run "$F" remove 127.0.0.1 localhost
[ "$RC" -eq 1 ] && has "127.0.0.1.*localhost" \
    && ok "h13 refused, line intact" || bad "h13 guard (rc=$RC)"
run "$F" remove 127.0.0.1 localhost --force
[ "$RC" -eq 0 ] && lacks "127.0.0.1" \
    && ok "h13 --force removes it" || bad "h13 force (rc=$RC)"

echo "=== H14: protected IPs 127.0.0.1, 127.0.1.1, ::1 ==="
init_hosts
printf '127.0.1.1\tmyhost.local\n' >> "$F"
run "$F" remove 127.0.1.1
[ "$RC" -eq 1 ] && has "127.0.1.1" \
    && ok "h14 127.0.1.1 entry refused" || bad "h14 127.0.1.1 (rc=$RC)"
run "$F" remove ::1
[ "$RC" -eq 1 ] && has "::1" \
    && ok "h14 ::1 entry refused" || bad "h14 ::1 (rc=$RC)"
run "$F" remove 127.0.1.1 --force
[ "$RC" -eq 0 ] && lacks "127.0.1.1" \
    && ok "h14 --force removes protected entry" || bad "h14 force (rc=$RC)"
run "$F" remove ::1 ip6-localhost
[ "$RC" -eq 0 ] && has "::1.*localhost" \
    && ok "h14 alias removal from protected ip allowed" || bad "h14 alias (rc=$RC)"

echo "=== H15: remove <ip> drops all its lines, keeps others ==="
init_hosts
printf '10.0.0.7\tx.test\n10.0.0.7\ty.test\t# dup\n' >> "$F"
run "$F" remove 10.0.0.7
[ "$RC" -eq 0 ] && lacks "10.0.0.7" && has "10.0.0.5" && has "v6.test" \
    && ok "h15 all dup lines gone, others intact" || bad "h15 remove <ip> (rc=$RC)"

echo "=== H16: remove <ip> on absent ip is a no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" remove 10.9.9.9
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h16 idempotent, file untouched" || bad "h16 idempotent (rc=$RC)"

echo "=== H17: remove <name> strips from every line ==="
init_hosts
printf '10.0.0.6\tshared.test\n10.0.0.8\tshared.test keep.test\n' >> "$F"
run "$F" remove shared.test
[ "$RC" -eq 0 ] && lacks "shared.test" && has "keep.test" && has "10.0.0.5" \
    && ok "h17 name removed from all lines, emptied line deleted" || bad "h17 name-form (rc=$RC)"

echo "=== H18: command aliases ==="
init_hosts
run "$F" update 10.0.0.9 up.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*up.test" \
    && ok "h18 add alias 'update'" || bad "h18 update (rc=$RC)"
run "$F" rm 10.0.0.9 up.test
[ "$RC" -eq 0 ] && lacks "up.test" \
    && ok "h18 remove alias 'rm'" || bad "h18 rm (rc=$RC)"
run "$F" delete 10.0.0.9
[ "$RC" -eq 0 ] && lacks "10.0.0.9" \
    && ok "h18 remove alias 'delete' (no-op)" || bad "h18 delete (rc=$RC)"

echo "=== H19: -c tags and updates the HOSTALIAS marker ==="
init_hosts
run "$F" add 10.0.0.9 t.test -c "molecule: default / web-1"
[ "$RC" -eq 0 ] && has "HOSTALIAS: molecule: default / web-1" \
    && ok "h19 tag set on new line" || bad "h19 tag set (rc=$RC)"
run "$F" add 10.0.0.9 t.test -c "molecule: other"
[ "$RC" -eq 0 ] && has "HOSTALIAS: molecule: other" && lacks "molecule: default" \
    && ok "h19 tag updated, no duplicate name" || bad "h19 tag update (rc=$RC)"

echo "=== H20: -c is never forced onto foreign comments ==="
printf '10.0.0.7\tf.test\t# VAGRANT: 9182\n' > "$F"
cp "$F" "$F.before"
run "$F" add 10.0.0.7 f.test -c "molecule"
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h20 foreign comment left untouched, no-op" || bad "h20 no-op (rc=$RC)"
run "$F" add 10.0.0.7 g.test -c "molecule"
[ "$RC" -eq 0 ] && has "f.test" && has "g.test" && has "# VAGRANT: 9182" \
    && ok "h20 merge keeps foreign comment, tag not forced" || bad "h20 merge (rc=$RC)"
if grep -q "HOSTALIAS" "$F"; then bad "h20 no HOSTALIAS on foreign line"; else ok "h20 no HOSTALIAS on foreign line"; fi

echo "=== H21: --dry-run writes and backs up nothing ==="
init_hosts
cp "$F" "$F.before"
N=$(nbk)
run "$F" -n add 10.0.0.9 dry.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" && [ "$(nbk)" -eq "$N" ] \
    && echo "$OUT" | grep -q "10.0.0.9.*dry.test" && echo "$OUT" | grep -q "would apply via" \
    && ok "h21 dry-run before command" || bad "h21 dry-run (rc=$RC out=$OUT)"
if echo "$OUT" | grep -q "✅"; then bad "h21 dry-run claims success"; else ok "h21 dry-run claims no success"; fi
run "$F" add 10.0.0.9 dry.test --dry-run
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" && [ "$(nbk)" -eq "$N" ] \
    && ok "h21 dry-run after command" || bad "h21 dry-run after (rc=$RC)"
if [ "$(id -u)" -ne 0 ]; then
    printf '1.2.3.4\tro.test\n' > "$BASE/ro"
    chmod 444 "$BASE/ro"
    run "$BASE/ro" --dry-run add 5.6.7.8 dry.test
    [ "$RC" -eq 0 ] && echo "$OUT" | grep -q "sudo -n /usr/bin/tee -a" \
        && ok "h21 unwritable target shows sudo tee -a" || bad "h21 sudo cmd (rc=$RC out=$OUT)"
    echo "$OUT" | grep -q "5.6.7.8.*dry.test" \
        && ok "h21 dry-run shows resulting file" || bad "h21 resulting (out=$OUT)"
fi

echo "=== H22: global options both positions, env default, equals form ==="
init_hosts
run "$F" -a list
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "127.0.0.1" \
    && ok "h22 -a before command" || bad "h22 -a before (rc=$RC)"
OUT=$(HOSTALIAS_FILE="$F" "$HS" list); RC=$?
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "10.0.0.5" \
    && ok "h22 HOSTALIAS_FILE default" || bad "h22 env (rc=$RC)"
OUT=$("$HS" --file="$F" list); RC=$?
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "10.0.0.5" \
    && ok "h22 --file=<path> equals form" || bad "h22 equals (rc=$RC)"
run "$F" add -y 10.0.0.9 y.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*y.test" \
    && ok "h22 -y accepted" || bad "h22 -y (rc=$RC)"

echo "=== H23: names are case-insensitive, stored lowercase ==="
init_hosts
run "$F" add 10.0.0.9 MyHost.TEST
[ "$RC" -eq 0 ] && has "myhost.test" \
    && ok "h23 stored lowercase" || bad "h23 lowercase (rc=$RC)"
cp "$F" "$F.before"
run "$F" add 10.0.0.9 MYHOST.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h23 re-add other case is no-op" || bad "h23 case no-op (rc=$RC)"

echo "=== H24: append fixes a missing trailing newline ==="
printf '1.2.3.4\ta.test' > "$F"
run "$F" add 5.6.7.8 b.test
[ "$RC" -eq 0 ] && [ "$(cat "$F")" = "$(printf '1.2.3.4\ta.test\n5.6.7.8\tb.test')" ] \
    && ok "h24 newline fixed, line appended" || bad "h24 append (rc=$RC)"

echo "=== H25: unwritable file without passwordless sudo exits 1 ==="
if [ "$(id -u)" -eq 0 ]; then
    echo "SKIP: h25 (running as root, chmod-based unwritable file not possible)"
elif sudo -n true 2>/dev/null; then
    echo "SKIP: h25 (passwordless sudo available — write succeeds by design)"
else
    rm -f "$BASE/ro"   # left read-only by h21
    printf '1.2.3.4\tro.test\n' > "$BASE/ro"
    chmod 444 "$BASE/ro"
    cp "$BASE/ro" "$BASE/ro.before"
    run "$BASE/ro" add 1.2.3.4 other.test
    [ "$RC" -eq 1 ] && echo "$OUT" | grep -qi "permission" \
        && ok "h25 permission error exit 1" || bad "h25 permission (rc=$RC out=$OUT)"
    cmp -s "$BASE/ro" "$BASE/ro.before" \
        && ok "h25 file content untouched" || bad "h25 untouched"
fi

echo
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
