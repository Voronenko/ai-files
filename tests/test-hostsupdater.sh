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

echo "=== hos1: no args prints full help, exit 0 ==="
runraw
[ "$RC" -eq 0 ] && ok "hos1 exit 0" || bad "hos1 exit 0 (got $RC)"
for s in USAGE COMMANDS "GLOBAL OPTIONS" ENVIRONMENT "HOW IT WRITES" EXAMPLES "EXIT CODES"; do
    echo "$OUT" | grep -q "$s" && ok "hos1 section $s" || bad "hos1 section $s"
done
for c in list add remove help; do
    echo "$OUT" | grep -qw "$c" && ok "hos1 command $c documented" || bad "hos1 command $c documented"
done
if echo "$OUT" | grep -q "remove-all"; then bad "hos1 remove-all gone"; else ok "hos1 remove-all gone"; fi

echo "=== hos2: --help, help command and -V ==="
runraw --help
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "EXIT CODES" \
    && ok "hos2 --help exit 0, full text" || bad "hos2 --help (rc=$RC)"
runraw help
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "GLOBAL OPTIONS" \
    && ok "hos2 help command exit 0" || bad "hos2 help command (rc=$RC)"
runraw -V
[ "$RC" -eq 0 ] && echo "$OUT" | grep -qx "hostsupdater 1.0.0" \
    && ok "hos2 -V version" || bad "hos2 -V (rc=$RC out=$OUT)"

echo "=== hos3: usage errors exit 2 ==="
runraw frobnicate
[ "$RC" -eq 2 ] && ok "hos3 unknown command" || bad "hos3 unknown command (got $RC)"
init_hosts
run "$F" list 10.0.0.5
[ "$RC" -eq 2 ] && ok "hos3 'list <ip>' gone (spec-literal)" || bad "hos3 list <ip> (got $RC)"
run "$F" remove-all 10.0.0.5
[ "$RC" -eq 2 ] && ok "hos3 'remove-all' gone (spec-literal)" || bad "hos3 remove-all (got $RC)"
run "$F" add not-an-ip x.test
[ "$RC" -eq 2 ] && ok "hos3 invalid ip exit 2" || bad "hos3 invalid ip (got $RC)"
run "$F" add 10.0.0.9 "bad name"
[ "$RC" -eq 2 ] && ok "hos3 invalid name exit 2" || bad "hos3 invalid name (got $RC)"
run "$F" remove 10.0.0
[ "$RC" -eq 2 ] && ok "hos3 ip-like name rejected exit 2" || bad "hos3 ip-like (got $RC)"

echo "=== hos4: list shows entries as line-no/ip/names/comment ==="
init_hosts
run "$F" list
[ "$RC" -eq 0 ] && ok "hos4 exit 0" || bad "hos4 exit 0 (got $RC)"
E=$(printf '3\t10.0.0.5\talpha.test beta.test\t# managed by test')
echo "$OUT" | grep -qx "$E" && ok "hos4 entry row with trailing comment" || bad "hos4 entry row (got: $OUT)"
E=$(printf '4\t::2\tv6.test')
echo "$OUT" | grep -qx "$E" && ok "hos4 ipv6 canonicalized" || bad "hos4 ipv6 row (got: $OUT)"

echo "=== hos5: list hides comments/blanks unless -a ==="
printf '# top comment\n\n127.0.0.1\tlocalhost\n10.0.0.5\talpha.test\t# VAGRANT: 9182\n' > "$F"
run "$F" list
if echo "$OUT" | grep -q "top comment"; then bad "hos5 comment hidden"; else ok "hos5 comment hidden"; fi
E=$(printf '3\t127.0.0.1\tlocalhost')
echo "$OUT" | grep -qx "$E" && ok "hos5 physical line numbers kept" || bad "hos5 numbering (got: $OUT)"
run "$F" list -a
E=$(printf '1\t# top comment')
echo "$OUT" | grep -qx "$E" && ok "hos5 -a shows comment lines" || bad "hos5 -a comment (got: $OUT)"
E=$(printf '2\t')
echo "$OUT" | grep -qx "$E" && ok "hos5 -a shows blank lines" || bad "hos5 -a blank (got: $OUT)"
E=$(printf '4\t10.0.0.5\talpha.test\t# VAGRANT: 9182')
echo "$OUT" | grep -qx "$E" && ok "hos5 -a shows VAGRANT comment" || bad "hos5 -a vagrant (got: $OUT)"

echo "=== hos6: add new ip appends and creates a backup of the original ==="
init_hosts
cp "$F" "$F.orig"
run "$F" add 10.0.0.9 new.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*new.test" \
    && ok "hos6 appended new entry" || bad "hos6 appended (rc=$RC)"
B=$(find "$BK" -type f 2>/dev/null | head -1)
[ -n "$B" ] && cmp -s "$B" "$F.orig" \
    && ok "hos6 backup holds the original" || bad "hos6 backup ($B)"

echo "=== hos7: add merges onto existing line, comment preserved ==="
init_hosts
run "$F" add 10.0.0.5 gamma.test
[ "$RC" -eq 0 ] && has "alpha.test" && has "gamma.test" && has "# managed by test" \
    && ok "hos7 names kept + comment preserved" || bad "hos7 extend (rc=$RC)"

echo "=== hos8: multi-name add, partial merge ==="
init_hosts
run "$F" add 10.0.0.9 a.test b.test
[ "$RC" -eq 0 ] && has "$(printf '10.0.0.9\ta.test b.test')" \
    && ok "hos8 both names on new line" || bad "hos8 multi-add (rc=$RC)"
run "$F" add 10.0.0.9 a.test c.test
[ "$RC" -eq 0 ] && has "$(printf '10.0.0.9\ta.test b.test c.test')" \
    && ok "hos8 missing name merged, present skipped" || bad "hos8 merge (rc=$RC)"

echo "=== hos9: re-add is a no-op, file and backups untouched ==="
init_hosts
cp "$F" "$F.before"
N=$(nbk)
run "$F" add 10.0.0.5 alpha.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" && [ "$(nbk)" -eq "$N" ] \
    && ok "hos9 idempotent, no write, no backup" || bad "hos9 idempotent (rc=$RC)"

echo "=== hos10: remove one name keeps rest + comment ==="
init_hosts
run "$F" remove 10.0.0.5 alpha.test
[ "$RC" -eq 0 ] && lacks "alpha.test" && has "beta.test" && has "# managed by test" \
    && ok "hos10 targeted removal" || bad "hos10 remove one (rc=$RC)"

echo "=== hos11: removing the last name drops the line ==="
init_hosts
run "$F" remove 10.0.0.5 alpha.test
run "$F" remove 10.0.0.5 beta.test
[ "$RC" -eq 0 ] && lacks "10.0.0.5" \
    && ok "hos11 line dropped" || bad "hos11 drop line (rc=$RC)"

echo "=== hos12: removing an absent name is a no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" remove 10.0.0.5 absent.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "hos12 idempotent, file untouched" || bad "hos12 idempotent (rc=$RC)"

echo "=== hos13: 'localhost' is protected without --force ==="
init_hosts
run "$F" remove 127.0.0.1 localhost
[ "$RC" -eq 1 ] && has "127.0.0.1.*localhost" \
    && ok "hos13 refused, line intact" || bad "hos13 guard (rc=$RC)"
run "$F" remove 127.0.0.1 localhost --force
[ "$RC" -eq 0 ] && lacks "127.0.0.1" \
    && ok "hos13 --force removes it" || bad "hos13 force (rc=$RC)"

echo "=== hos14: protected IPs 127.0.0.1, 127.0.1.1, ::1 ==="
init_hosts
printf '127.0.1.1\tmyhost.local\n' >> "$F"
run "$F" remove 127.0.1.1
[ "$RC" -eq 1 ] && has "127.0.1.1" \
    && ok "hos14 127.0.1.1 entry refused" || bad "hos14 127.0.1.1 (rc=$RC)"
run "$F" remove ::1
[ "$RC" -eq 1 ] && has "::1" \
    && ok "hos14 ::1 entry refused" || bad "hos14 ::1 (rc=$RC)"
run "$F" remove 127.0.1.1 --force
[ "$RC" -eq 0 ] && lacks "127.0.1.1" \
    && ok "hos14 --force removes protected entry" || bad "hos14 force (rc=$RC)"
run "$F" remove ::1 ip6-localhost
[ "$RC" -eq 0 ] && has "::1.*localhost" \
    && ok "hos14 alias removal from protected ip allowed" || bad "hos14 alias (rc=$RC)"

echo "=== hos15: remove <ip> drops all its lines, keeps others ==="
init_hosts
printf '10.0.0.7\tx.test\n10.0.0.7\ty.test\t# dup\n' >> "$F"
run "$F" remove 10.0.0.7
[ "$RC" -eq 0 ] && lacks "10.0.0.7" && has "10.0.0.5" && has "v6.test" \
    && ok "hos15 all dup lines gone, others intact" || bad "hos15 remove <ip> (rc=$RC)"

echo "=== hos16: remove <ip> on absent ip is a no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" remove 10.9.9.9
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "hos16 idempotent, file untouched" || bad "hos16 idempotent (rc=$RC)"

echo "=== hos17: remove <name> strips from every line ==="
init_hosts
printf '10.0.0.6\tshared.test\n10.0.0.8\tshared.test keep.test\n' >> "$F"
run "$F" remove shared.test
[ "$RC" -eq 0 ] && lacks "shared.test" && has "keep.test" && has "10.0.0.5" \
    && ok "hos17 name removed from all lines, emptied line deleted" || bad "hos17 name-form (rc=$RC)"

echo "=== hos18: command aliases ==="
init_hosts
run "$F" update 10.0.0.9 up.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*up.test" \
    && ok "hos18 add alias 'update'" || bad "hos18 update (rc=$RC)"
run "$F" rm 10.0.0.9 up.test
[ "$RC" -eq 0 ] && lacks "up.test" \
    && ok "hos18 remove alias 'rm'" || bad "hos18 rm (rc=$RC)"
run "$F" delete 10.0.0.9
[ "$RC" -eq 0 ] && lacks "10.0.0.9" \
    && ok "hos18 remove alias 'delete' (no-op)" || bad "hos18 delete (rc=$RC)"

echo "=== hos19: -c tags and updates the HOSTALIAS marker ==="
init_hosts
run "$F" add 10.0.0.9 t.test -c "molecule: default / web-1"
[ "$RC" -eq 0 ] && has "HOSTALIAS: molecule: default / web-1" \
    && ok "hos19 tag set on new line" || bad "hos19 tag set (rc=$RC)"
run "$F" add 10.0.0.9 t.test -c "molecule: other"
[ "$RC" -eq 0 ] && has "HOSTALIAS: molecule: other" && lacks "molecule: default" \
    && ok "hos19 tag updated, no duplicate name" || bad "hos19 tag update (rc=$RC)"

echo "=== hos20: -c is never forced onto foreign comments ==="
printf '10.0.0.7\tf.test\t# VAGRANT: 9182\n' > "$F"
cp "$F" "$F.before"
run "$F" add 10.0.0.7 f.test -c "molecule"
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "hos20 foreign comment left untouched, no-op" || bad "hos20 no-op (rc=$RC)"
run "$F" add 10.0.0.7 g.test -c "molecule"
[ "$RC" -eq 0 ] && has "f.test" && has "g.test" && has "# VAGRANT: 9182" \
    && ok "hos20 merge keeps foreign comment, tag not forced" || bad "hos20 merge (rc=$RC)"
if grep -q "HOSTALIAS" "$F"; then bad "hos20 no HOSTALIAS on foreign line"; else ok "hos20 no HOSTALIAS on foreign line"; fi

echo "=== hos21: --dry-run writes and backs up nothing ==="
init_hosts
cp "$F" "$F.before"
N=$(nbk)
run "$F" -n add 10.0.0.9 dry.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" && [ "$(nbk)" -eq "$N" ] \
    && echo "$OUT" | grep -q "10.0.0.9.*dry.test" && echo "$OUT" | grep -q "would apply via" \
    && ok "hos21 dry-run before command" || bad "hos21 dry-run (rc=$RC out=$OUT)"
if echo "$OUT" | grep -q "✅"; then bad "hos21 dry-run claims success"; else ok "hos21 dry-run claims no success"; fi
run "$F" add 10.0.0.9 dry.test --dry-run
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" && [ "$(nbk)" -eq "$N" ] \
    && ok "hos21 dry-run after command" || bad "hos21 dry-run after (rc=$RC)"
if [ "$(id -u)" -ne 0 ]; then
    printf '1.2.3.4\tro.test\n' > "$BASE/ro"
    chmod 444 "$BASE/ro"
    run "$BASE/ro" --dry-run add 5.6.7.8 dry.test
    [ "$RC" -eq 0 ] && echo "$OUT" | grep -q "sudo -n /usr/bin/tee -a" \
        && ok "hos21 unwritable target shows sudo tee -a" || bad "hos21 sudo cmd (rc=$RC out=$OUT)"
    echo "$OUT" | grep -q "5.6.7.8.*dry.test" \
        && ok "hos21 dry-run shows resulting file" || bad "hos21 resulting (out=$OUT)"
fi

echo "=== hos22: global options both positions, env default, equals form ==="
init_hosts
run "$F" -a list
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "127.0.0.1" \
    && ok "hos22 -a before command" || bad "hos22 -a before (rc=$RC)"
OUT=$(HOSTALIAS_FILE="$F" "$HS" list); RC=$?
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "10.0.0.5" \
    && ok "hos22 HOSTALIAS_FILE default" || bad "hos22 env (rc=$RC)"
OUT=$("$HS" --file="$F" list); RC=$?
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q "10.0.0.5" \
    && ok "hos22 --file=<path> equals form" || bad "hos22 equals (rc=$RC)"
run "$F" add -y 10.0.0.9 y.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*y.test" \
    && ok "hos22 -y accepted" || bad "hos22 -y (rc=$RC)"

echo "=== hos23: names are case-insensitive, stored lowercase ==="
init_hosts
run "$F" add 10.0.0.9 MyHost.TEST
[ "$RC" -eq 0 ] && has "myhost.test" \
    && ok "hos23 stored lowercase" || bad "hos23 lowercase (rc=$RC)"
cp "$F" "$F.before"
run "$F" add 10.0.0.9 MYHOST.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "hos23 re-add other case is no-op" || bad "hos23 case no-op (rc=$RC)"

echo "=== hos24: append fixes a missing trailing newline ==="
printf '1.2.3.4\ta.test' > "$F"
run "$F" add 5.6.7.8 b.test
[ "$RC" -eq 0 ] && [ "$(cat "$F")" = "$(printf '1.2.3.4\ta.test\n5.6.7.8\tb.test')" ] \
    && ok "hos24 newline fixed, line appended" || bad "hos24 append (rc=$RC)"

echo "=== hos25: unwritable file without passwordless sudo exits 1 ==="
if [ "$(id -u)" -eq 0 ]; then
    echo "SKIP: hos25 (running as root, chmod-based unwritable file not possible)"
elif sudo -n true 2>/dev/null; then
    echo "SKIP: hos25 (passwordless sudo available — write succeeds by design)"
else
    rm -f "$BASE/ro"   # left read-only by hos21
    printf '1.2.3.4\tro.test\n' > "$BASE/ro"
    chmod 444 "$BASE/ro"
    cp "$BASE/ro" "$BASE/ro.before"
    run "$BASE/ro" add 1.2.3.4 other.test
    [ "$RC" -eq 1 ] && echo "$OUT" | grep -qi "permission" \
        && ok "hos25 permission error exit 1" || bad "hos25 permission (rc=$RC out=$OUT)"
    cmp -s "$BASE/ro" "$BASE/ro.before" \
        && ok "hos25 file content untouched" || bad "hos25 untouched"
fi

echo
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
