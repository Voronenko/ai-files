#!/usr/bin/env bash
# Test suite for `bin/hostsupdater` (hosts file fqdn alias manager).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HS="$REPO_ROOT/bin/hostsupdater"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-hostsupdater-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT
F="$BASE/hosts"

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

echo "=== H1: no args prints full help, exit 2 ==="
runraw
[ "$RC" -eq 2 ] && ok "h1 exit 2" || bad "h1 exit 2 (got $RC)"
echo "$OUT" | grep -qi "usage" && ok "h1 usage shown" || bad "h1 usage shown"
for c in list add remove remove-all; do
    echo "$OUT" | grep -qw "$c" && ok "h1 subcommand $c documented" || bad "h1 subcommand $c documented"
done

echo "=== H2: --help exits 0 ==="
runraw --help
[ "$RC" -eq 0 ] && ok "h2 exit 0" || bad "h2 exit 0 (got $RC)"
echo "$OUT" | grep -q "examples:" && ok "h2 examples shown" || bad "h2 examples shown"

echo "=== H3: unknown subcommand exits 2 ==="
runraw frobnicate
[ "$RC" -eq 2 ] && ok "h3 exit 2" || bad "h3 exit 2 (got $RC)"

echo "=== H4: list finds aliases ==="
init_hosts
run "$F" list 10.0.0.5
[ "$RC" -eq 0 ] && ok "h4 exit 0" || bad "h4 exit 0 (got $RC)"
echo "$OUT" | grep -qx "alpha.test" && echo "$OUT" | grep -qx "beta.test" \
    && ok "h4 both aliases, one per line" || bad "h4 both aliases (got: $OUT)"

echo "=== H5: list misses exit 1 ==="
run "$F" list 10.9.9.9
[ "$RC" -eq 1 ] && ok "h5 exit 1" || bad "h5 exit 1 (got $RC)"

echo "=== H6: list matches expanded ipv6 form ==="
run "$F" list ::2
[ "$RC" -eq 0 ] && echo "$OUT" | grep -qx "v6.test" \
    && ok "h6 ::2 finds 0:0:0:0:0:0:0:2 entry" || bad "h6 ::2 lookup (got rc=$RC out=$OUT)"

echo "=== H7: add creates new ip line ==="
init_hosts
run "$F" add 10.0.0.9 new.test
[ "$RC" -eq 0 ] && has "10.0.0.9.*new.test" \
    && ok "h7 appended new entry" || bad "h7 appended (rc=$RC)"

echo "=== H8: add extends existing line, keeps comment ==="
init_hosts
run "$F" add 10.0.0.5 gamma.test
[ "$RC" -eq 0 ] && has "alpha.test" && has "gamma.test" && has "# managed by test" \
    && ok "h8 names kept + comment preserved" || bad "h8 extend (rc=$RC)"

echo "=== H9: re-add is byte-identical no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" add 10.0.0.5 alpha.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h9 idempotent, file untouched" || bad "h9 idempotent (rc=$RC)"

echo "=== H10: invalid ip / fqdn are usage errors ==="
run "$F" add not-an-ip x.test
[ "$RC" -eq 2 ] && ok "h10 invalid ip exit 2" || bad "h10 invalid ip (got $RC)"
run "$F" add 10.0.0.9 "bad name"
[ "$RC" -eq 2 ] && ok "h10 invalid fqdn exit 2" || bad "h10 invalid fqdn (got $RC)"

echo "=== H11: remove one keeps rest + comment ==="
init_hosts
run "$F" remove 10.0.0.5 alpha.test
[ "$RC" -eq 0 ] && lacks "alpha.test" && has "beta.test" && has "# managed by test" \
    && ok "h11 targeted removal" || bad "h11 remove one (rc=$RC)"

echo "=== H12: removing last alias drops the line ==="
init_hosts
run "$F" remove 10.0.0.5 alpha.test
run "$F" remove 10.0.0.5 beta.test
[ "$RC" -eq 0 ] && lacks "10.0.0.5" \
    && ok "h12 line dropped" || bad "h12 drop line (rc=$RC)"

echo "=== H13: removing absent alias is a no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" remove 10.0.0.5 absent.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h13 idempotent, file untouched" || bad "h13 idempotent (rc=$RC)"

echo "=== H14: removing localhost is refused ==="
init_hosts
run "$F" remove 127.0.0.1 localhost
[ "$RC" -eq 1 ] && has "127.0.0.1.*localhost" \
    && ok "h14 refused, line intact" || bad "h14 localhost guard (rc=$RC)"

echo "=== H15: remove-all on 127.0.0.1 is refused ==="
run "$F" remove-all 127.0.0.1
[ "$RC" -eq 1 ] && has "127.0.0.1" \
    && ok "h15 refused, line intact" || bad "h15 loopback guard (rc=$RC)"

echo "=== H16: remove-all drops all matching lines, keeps others ==="
init_hosts
printf '10.0.0.7\tx.test\n10.0.0.7\ty.test\t# dup\n' >> "$F"
run "$F" remove-all 10.0.0.7
[ "$RC" -eq 0 ] && lacks "10.0.0.7" && has "10.0.0.5" && has "v6.test" \
    && ok "h16 all dup lines gone, others intact" || bad "h16 remove-all (rc=$RC)"

echo "=== H17: remove-all on absent ip is a no-op ==="
init_hosts
cp "$F" "$F.before"
run "$F" remove-all 10.9.9.9
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h17 idempotent, file untouched" || bad "h17 idempotent (rc=$RC)"

echo "=== H18: fqdn case-insensitive, stored lowercase ==="
init_hosts
run "$F" add 10.0.0.9 MyHost.TEST
[ "$RC" -eq 0 ] && has "myhost.test" \
    && ok "h18 stored lowercase" || bad "h18 lowercase (rc=$RC)"
cp "$F" "$F.before"
run "$F" add 10.0.0.9 MYHOST.test
[ "$RC" -eq 0 ] && cmp -s "$F" "$F.before" \
    && ok "h18 re-add other case is no-op" || bad "h18 case no-op (rc=$RC)"

echo "=== H19: unwritable --file path exits 1 without sudo attempt ==="
if [ "$(id -u)" -eq 0 ]; then
    echo "SKIP: h19 (running as root, chmod-based unwritable file not possible)"
else
    printf '1.2.3.4\tro.test\n' > "$BASE/ro"
    chmod 444 "$BASE/ro"
    run "$BASE/ro" add 1.2.3.4 other.test
    [ "$RC" -eq 1 ] && echo "$OUT" | grep -qi "permission" \
        && ok "h19 clean permission error" || bad "h19 permission error (rc=$RC out=$OUT)"
    [ -e "$BASE/ro" ] && ! grep -q "other.test" "$BASE/ro" \
        && ok "h19 file content untouched" || bad "h19 file untouched"
fi

echo
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
