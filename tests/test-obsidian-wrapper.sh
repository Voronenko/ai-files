#!/usr/bin/env bash
# Suite for the bin/wrappers/obsidian wrapper: noise filtering, exit-code
# passthrough, stderr filtering, AppImage fallback resolution.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WRAP="$REPO_ROOT/bin/wrappers/obsidian"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

# expect "<desc>" <command args...>  — command must exit 0
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-obsidian-wrapper-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

# Fake backend emitting the exact Obsidian 1.15.1 update noise + real payload.
cat > "$BASE/fake_obs" <<'EOF'
#!/usr/bin/env bash
echo "GPU Acceleration disabled. "
echo "2026-12-08 15:02:30 Loaded updated app /home/u/.config/obsidian/obsidian-1.15.1.asar "
echo "Ignored: Error: ENOENT: no such file or directory, open '/x.json' "
echo "2026-12-08 15:02:30 Checking for update using Github "
echo "2026-12-08 15:02:31 Success. "
echo "2026-12-08 15:02:31 Latest version is 1.15.1 "
echo "2026-12-08 15:02:31 App is up to date."
if [ -n "${FAKE_STDERR_NOISE:-}" ]; then
    echo "2026-12-08 15:02:31 Success." >&2
    echo "real-app-error: something broke" >&2
fi
cat
EOF
chmod +x "$BASE/fake_obs"

echo "=== obw1: stdout noise filtered, real TSV passes ==="
W1=$(OBSIDIAN_BIN="$BASE/fake_obs" "$WRAP" vaults verbose <<'EOF'
squads	/home/u/vaults/squads
PL	/home/u/vaults/PL
EOF
)
if [ "$(printf '%s\n' "$W1" | wc -l)" -eq 2 ] \
   && printf '%s\n' "$W1" | grep -q "^squads	/home/u/vaults/squads$" \
   && ! printf '%s\n' "$W1" | grep -q "GPU\|Success\|up to date\|Ignored"; then
    ok "obw1 stdout noise filtered, TSV intact"
else
    bad "obw1 stdout noise filtered, TSV intact (got: $W1)"
fi

echo "=== obw2: JSON payload still valid after filtering ==="
W2=$(OBSIDIAN_BIN="$BASE/fake_obs" "$WRAP" backlinks format=json <<'EOF'
[{"note": "Kubernetes", "backlinks": 3}]
EOF
)
if printf '%s\n' "$W2" | jq -e '.[0].note == "Kubernetes"' >/dev/null 2>&1; then
    ok "obw2 JSON parses after noise removal"
else
    bad "obw2 JSON parses after noise removal"
fi

echo "=== obw3: app exit code passes through pipefail ==="
cat > "$BASE/fake_fail" <<'EOF'
#!/usr/bin/env bash
echo "GPU Acceleration disabled."
exit 3
EOF
chmod +x "$BASE/fake_fail"
OBSIDIAN_BIN="$BASE/fake_fail" "$WRAP" x >/dev/null 2>&1
W3_RC=$?
if [ "$W3_RC" -eq 3 ]; then
    ok "obw3 exit code 3 preserved"
else
    bad "obw3 exit code 3 preserved (got rc=$W3_RC)"
fi

echo "=== obw4: stderr noise filtered, genuine stderr kept ==="
OBSIDIAN_BIN="$BASE/fake_obs" FAKE_STDERR_NOISE=1 "$WRAP" x </dev/null >/dev/null 2>"$BASE/w4.err"
if ! grep -q "Success" "$BASE/w4.err" && grep -q "real-app-error: something broke" "$BASE/w4.err"; then
    ok "obw4 stderr noise dropped, real error kept"
else
    bad "obw4 stderr noise dropped, real error kept (got: $(cat "$BASE/w4.err"))"
fi

echo "=== obw5: AppImage fallback — highest version wins ==="
# Only meaningful where /usr/bin/obsidian is absent (resolution prefers it).
# On CI this path always runs; locally it self-skips.
if [ -x /usr/bin/obsidian ]; then
    echo "SKIP obw5 (skipped: /usr/bin/obsidian present; covered on CI)"
    SKIP5=1
else
    FH="$BASE/fakehome"; mkdir -p "$FH/Applications" "$FH/bin"
    for v in 1.0.0 1.15.1 9.9.9-arm64; do
        printf '#!/bin/sh\necho "PICKED-%s"\n' "$v" > "$FH/Applications/Obsidian-$v.AppImage"
        chmod +x "$FH/Applications/Obsidian-$v.AppImage"
    done
    W5=$(HOME="$FH" bash "$WRAP" x </dev/null)
    if [ "$W5" = "PICKED-1.15.1" ]; then
        ok "obw5 newest non-arm64 AppImage picked"
    else
        bad "obw5 newest non-arm64 AppImage picked (got: $W5)"
    fi
    SKIP5=0
fi

echo "=== obw6: resolution failure exits non-zero with stderr message ==="
# AppImage fallback with empty HOME: neither /usr/bin (CI) nor AppImages exist.
if [ ! -x /usr/bin/obsidian ]; then
    OBSIDIAN_BIN="" HOME="$BASE/emptyhome" bash "$WRAP" x >"$BASE/w6.out" 2>"$BASE/w6.err"
    W6_RC=$?
    if [ "$W6_RC" -ne 0 ] && grep -q "no Obsidian CLI found" "$BASE/w6.err" && [ ! -s "$BASE/w6.out" ]; then
        ok "obw6 no-backend error on stderr, rc non-zero"
    else
        bad "obw6 no-backend error on stderr, rc non-zero (rc=$W6_RC)"
    fi
else
    echo "SKIP obw6 (skipped: /usr/bin/obsidian present; covered on CI)"
fi

echo ""
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
