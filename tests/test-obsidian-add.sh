#!/usr/bin/env bash
# Suite for bin/ai-files-obsidian-add: canaries pin the Obsidian 1.15 CLI
# key=value contract (vault= as first parameter, exit-0-on-error), then
# exercise the script's usage/exit codes, vault/path/tag resolution,
# EXISTS-overwrite detection and directory batch adds against real vault PL.
# Local-only: needs the Obsidian app, the obsidian-add helper and vault PL,
# so the suite self-skips where they are absent (GitHub CI).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/bin/ai-files-obsidian-add"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

# expect "<desc>" <command args...>  — command must exit 0
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset AI_FILES_VAULT AI_FILES_VAULT_DEFAULT_PATH

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-obsidian-add-test.XXXXXX")"
OUT="$BASE/out"; ERR="$BASE/err"; RC=0
PL_ROOT=""
TAB=$'\t'

# Remove the mktemp dir plus ONLY the two approved scratch paths inside
# vault PL — nothing else there is ever touched by this suite.
cleanup() {
    rm -rf "${BASE:?}"
    case "${PL_ROOT:-}" in
        /*) rm -rf "${PL_ROOT:?}/aifiles-test" "${PL_ROOT:?}/pages/repo-aifiles-test-repo" ;;
    esac
}
trap cleanup EXIT

# ── Skip gate: suite is local-only (GitHub CI has no Obsidian app) ──
# Plain `obsidian vaults` lists bare names; the TSV name<TAB>path rows (and
# the ^PL<TAB> line required here) only appear with `vaults verbose`.
if ! command -v obsidian >/dev/null 2>&1 \
   || ! command -v obsidian-add >/dev/null 2>&1 \
   || ! timeout 20 obsidian vaults verbose >"$BASE/vaults.out" 2>/dev/null \
   || ! grep -q "^PL$TAB" "$BASE/vaults.out"; then
    echo "SKIP suite (obsidian CLI / obsidian-add / vault PL not available — needs local Obsidian app)"
    exit 0
fi

expect "oba0 suite target bin/ai-files-obsidian-add is executable" test -x "$SCRIPT"

# ── Canary block: Obsidian CLI contract (FAIL if the app/CLI changes) ──
if grep -q "^PL$TAB" "$BASE/vaults.out"; then
    ok "obac1 obsidian vaults lists vault PL row"
else
    bad "obac1 obsidian vaults lists vault PL row"
fi

PL_INFO="$(obsidian vault=PL vault info=path </dev/null 2>/dev/null || true)"
PL_ROOT="$(printf '%s\n' "$PL_INFO" | head -1 | tr -d '\r' | sed 's/[[:space:]]*$//')"
if [ -n "$PL_ROOT" ] && [ -d "$PL_ROOT" ] \
   && ! printf '%s\n' "$PL_INFO" | head -1 | grep -q '^Error:'; then
    ok "obac2 vault=PL vault info=path returns a usable vault directory"
else
    bad "obac2 vault=PL vault info=path returns a usable vault directory (got: $PL_INFO)"
fi
if [ ! -d "$PL_ROOT" ]; then
    echo "vault PL root unusable — aborting suite before touching the vault" >&2
    echo ""
    echo "PASS=$PASS FAIL=$FAIL"
    exit 1
fi

mkdir -p "$PL_ROOT/aifiles-test"
printf 'canary scratch note\n' > "$PL_ROOT/aifiles-test/canary.md"
C3="$(obsidian vault=PL file path="aifiles-test/canary.md" </dev/null 2>/dev/null || true)"
if [ "$(printf '%s\n' "$C3" | head -1 | tr -d '\r' | cut -f2)" = "aifiles-test/canary.md" ]; then
    ok "obac3 kv file path=<existing> returns TSV hit on line 1"
else
    bad "obac3 kv file path=<existing> returns TSV hit on line 1 (got: $(printf '%s\n' "$C3" | head -1 | tr '\n' ' '))"
fi

C4="$(obsidian vault=PL file path="aifiles-test/definitely-missing.md" </dev/null 2>/dev/null || true)"
if [ "$(printf '%s\n' "$C4" | head -1 | tr -d '\r' | cut -f2)" != "aifiles-test/definitely-missing.md" ]; then
    ok "obac4 kv file path=<missing> yields Error line, no false hit"
else
    bad "obac4 kv file path=<missing> yields Error line, no false hit"
fi

# ── Script behavior block: bin/ai-files-obsidian-add ──
# run_script <workdir> <args...>: stdin </dev/null forces the script's
# non-interactive auto-approve path deterministically.
run_script() {
    local wd="$1"; shift
    (cd "$wd" && "$SCRIPT" "$@" </dev/null) >"$OUT" 2>"$ERR"
    RC=$?
}

# new_repo <name> [remote-url]: fresh git repo under BASE, optional fake remote
new_repo() {
    REPO="$BASE/$1"
    git init -q "$REPO"
    if [ $# -ge 2 ]; then git -C "$REPO" remote add origin "$2"; fi
}

# tags_have <note> <tag>...: frontmatter "tags: [...]" line contains each tag
tags_have() {
    local note="$1" tag line
    shift
    line="$(sed -n 's/^tags: \[\(.*\)\]/\1/p' "$note" 2>/dev/null | head -1)"
    [ -n "$line" ] || return 1
    for tag in "$@"; do
        case "$line" in *"$tag"*) ;; *) return 1 ;; esac
    done
    return 0
}

echo "=== Usage and exit codes ==="
run_script "$BASE" --help
if [ "$RC" -eq 0 ] && grep -q "usage:" "$OUT"; then
    ok "oba1 --help exits 0 and prints usage"
else
    bad "oba1 --help exits 0 and prints usage (rc=$RC)"
fi

run_script "$BASE"
if [ "$RC" -eq 64 ]; then
    ok "oba2 no arguments exits 64 (EX_USAGE)"
else
    bad "oba2 no arguments exits 64 (EX_USAGE) (rc=$RC)"
fi

run_script "$BASE" "$BASE/definitely-absent.md"
if [ "$RC" -eq 66 ]; then
    ok "oba3 nonexistent input file exits 66 (EX_NOINPUT)"
else
    bad "oba3 nonexistent input file exits 66 (EX_NOINPUT) (rc=$RC)"
fi

run_script "$BASE" --bogus
if [ "$RC" -eq 64 ]; then
    ok "oba4 unknown option exits 64 (EX_USAGE)"
else
    bad "oba4 unknown option exits 64 (EX_USAGE) (rc=$RC)"
fi

mkdir -p "$BASE/emptydir"
run_script "$BASE" -v PL emptydir
if [ "$RC" -eq 66 ]; then
    ok "oba5 directory with zero .md files exits 66 (EX_NOINPUT)"
else
    bad "oba5 directory with zero .md files exits 66 (EX_NOINPUT) (rc=$RC)"
fi

echo "=== Single-file add (explicit vault and path) ==="
new_repo repo1 https://example.com/org/aifiles-test-repo.git
printf 'note body original\n' > "$REPO/note.md"
run_script "$REPO" -v PL -p aifiles-test/direct -t "work,ideas" note.md
N="$PL_ROOT/aifiles-test/direct/note.md"
if [ "$RC" -eq 0 ] && grep -q "Added:" "$OUT" && [ -f "$N" ]; then
    ok "oba6 single-file add: rc 0, Added:, note created"
else
    bad "oba6 single-file add: rc 0, Added:, note created (rc=$RC, out=$(head -c 300 "$OUT" | tr '\n' ' '))"
fi
if grep -q "note body original" "$N" 2>/dev/null; then
    ok "oba7 note content preserved"
else
    bad "oba7 note content preserved"
fi
if tags_have "$N" session repo-aifiles-test-repo work ideas && grep -q "^Tags: " "$N"; then
    ok "oba8 frontmatter tags: session + repo- + user tags, with Tags: line"
else
    bad "oba8 frontmatter tags: session + repo- + user tags, with Tags: line"
fi

echo "=== Memory-file tag variant ==="
mkdir -p "$REPO/.ai-files/memory"
printf 'memory body one\n' > "$REPO/.ai-files/memory/mem-note.md"
run_script "$REPO" -v PL -p aifiles-test/direct .ai-files/memory/mem-note.md
M="$PL_ROOT/aifiles-test/direct/mem-note.md"
if [ "$RC" -eq 0 ] && [ -f "$M" ] && grep -q "memory body one" "$M"; then
    ok "oba9 memory-file add: rc 0, note created with content"
else
    bad "oba9 memory-file add: rc 0, note created with content (rc=$RC)"
fi
if tags_have "$M" memory repo-aifiles-test-repo && ! tags_have "$M" session; then
    ok "oba10 memory file tagged memory (not session) plus repo tag"
else
    bad "oba10 memory file tagged memory (not session) plus repo tag"
fi

echo "=== EXISTS / overwrite detection (regression: kv CLI syntax) ==="
printf 'body changed two\n' > "$REPO/note.md"
run_script "$REPO" -v PL -p aifiles-test/direct note.md
if [ "$RC" -eq 0 ] && grep -q "EXISTS:" "$OUT" && grep -q "Auto-approving overwrite" "$OUT"; then
    ok "oba11 re-add detects EXISTS and auto-approves (non-interactive)"
else
    bad "oba11 re-add detects EXISTS and auto-approves (non-interactive) (rc=$RC, out=$(head -c 300 "$OUT" | tr '\n' ' '))"
fi
if grep -q "body changed two" "$N" 2>/dev/null && ! grep -q "note body original" "$N" 2>/dev/null; then
    ok "oba12 existing note overwritten with modified source content"
else
    bad "oba12 existing note overwritten with modified source content"
fi

printf 'body changed three\n' > "$REPO/note.md"
run_script "$REPO" -v PL -p aifiles-test/direct -y note.md
if [ "$RC" -eq 0 ] && grep -q "EXISTS:" "$OUT" && grep -q "Auto-approving overwrite" "$OUT" \
   && grep -q "body changed three" "$N" 2>/dev/null; then
    ok "oba13 -y re-add: same auto-approve outcome, note updated"
else
    bad "oba13 -y re-add: same auto-approve outcome, note updated (rc=$RC, out=$(head -c 300 "$OUT" | tr '\n' ' '))"
fi

echo "=== Custom note name ==="
printf 'custom body\n' > "$REPO/custom.md"
run_script "$REPO" -v PL -p aifiles-test/direct -n custom-name custom.md
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/direct/custom-name.md" ]; then
    ok "oba14 -n custom-name creates custom-name.md"
else
    bad "oba14 -n custom-name creates custom-name.md (rc=$RC)"
fi

echo "=== Vault resolution ==="
new_repo repo-env
printf 'env vault body\n' > "$REPO/env-note.md"
(cd "$REPO" && AI_FILES_VAULT=PL "$SCRIPT" -p aifiles-test/from-env env-note.md </dev/null) >"$OUT" 2>"$ERR"
RC=$?
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-env/env-note.md" ]; then
    ok "oba15 fresh repo: AI_FILES_VAULT=PL env resolves vault"
else
    bad "oba15 fresh repo: AI_FILES_VAULT=PL env resolves vault (rc=$RC)"
fi

new_repo repo-gitcfg
printf 'gitcfg vault body\n' > "$REPO/gc-note.md"
git -C "$REPO" config aifiles.vault PL
run_script "$REPO" -p aifiles-test/from-gitcfg gc-note.md
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-gitcfg/gc-note.md" ]; then
    ok "oba16 fresh repo: git config aifiles.vault resolves vault"
else
    bad "oba16 fresh repo: git config aifiles.vault resolves vault (rc=$RC)"
fi

new_repo repo-novault
printf 'novault body\n' > "$REPO/nv-note.md"
run_script "$REPO" nv-note.md
if [ "$RC" -eq 64 ] && grep -q "vault is required" "$ERR"; then
    ok "oba17 no vault anywhere: exit 64 with vault-required error on stderr"
else
    bad "oba17 no vault anywhere: exit 64 with vault-required error on stderr (rc=$RC)"
fi

echo "=== Path resolution ==="
new_repo repo-pathenv
printf 'pathenv body\n' > "$REPO/pe-note.md"
(cd "$REPO" && AI_FILES_VAULT=PL AI_FILES_VAULT_DEFAULT_PATH=aifiles-test/from-envpath "$SCRIPT" pe-note.md </dev/null) >"$OUT" 2>"$ERR"
RC=$?
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-envpath/pe-note.md" ]; then
    ok "oba18 AI_FILES_VAULT_DEFAULT_PATH env sets default path"
else
    bad "oba18 AI_FILES_VAULT_DEFAULT_PATH env sets default path (rc=$RC)"
fi

new_repo repo-pathcfg
printf 'pathcfg body\n' > "$REPO/pc-note.md"
git -C "$REPO" config aifiles.vault PL
git -C "$REPO" config aifiles.vault-default-path aifiles-test/from-default
run_script "$REPO" pc-note.md
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-default/pc-note.md" ]; then
    ok "oba19 aifiles.vault-default-path sets default path"
else
    bad "oba19 aifiles.vault-default-path sets default path (rc=$RC)"
fi

new_repo repo-session
mkdir -p "$REPO/.ai-files/sessions"
printf 'session body\n' > "$REPO/.ai-files/sessions/s-note.md"
git -C "$REPO" config aifiles.vault PL
git -C "$REPO" config aifiles.vault-session-default-path aifiles-test/from-session
run_script "$REPO" .ai-files/sessions/s-note.md
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-session/s-note.md" ]; then
    ok "oba20 session file uses aifiles.vault-session-default-path"
else
    bad "oba20 session file uses aifiles.vault-session-default-path (rc=$RC)"
fi

new_repo repo-memory
mkdir -p "$REPO/.ai-files/memory"
printf 'memory path body\n' > "$REPO/.ai-files/memory/m-note.md"
git -C "$REPO" config aifiles.vault PL
git -C "$REPO" config aifiles.vault-memory-default-path aifiles-test/from-memory
run_script "$REPO" .ai-files/memory/m-note.md
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-memory/m-note.md" ]; then
    ok "oba21 memory file uses aifiles.vault-memory-default-path"
else
    bad "oba21 memory file uses aifiles.vault-memory-default-path (rc=$RC)"
fi

new_repo repo-memfallback
mkdir -p "$REPO/.ai-files/memory"
printf 'memfallback body\n' > "$REPO/.ai-files/memory/mf-note.md"
git -C "$REPO" config aifiles.vault PL
git -C "$REPO" config aifiles.vault-default-path aifiles-test/from-memfallback
run_script "$REPO" .ai-files/memory/mf-note.md
if [ "$RC" -eq 0 ] && [ -f "$PL_ROOT/aifiles-test/from-memfallback/memory/mf-note.md" ]; then
    ok "oba22 memory file falls back to vault-default-path + /memory"
else
    bad "oba22 memory file falls back to vault-default-path + /memory (rc=$RC)"
fi

new_repo repo-auto https://example.com/org/aifiles-test-repo.git
printf 'auto body\n' > "$REPO/auto-note.md"
run_script "$REPO" -v PL auto-note.md
if [ "$RC" -eq 0 ] && grep -q "Added:.*pages/repo-aifiles-test-repo/" "$OUT" \
   && [ -f "$PL_ROOT/pages/repo-aifiles-test-repo/auto-note.md" ]; then
    ok "oba23 no path config: auto-discovers pages/repo-aifiles-test-repo"
else
    bad "oba23 no path config: auto-discovers pages/repo-aifiles-test-repo (rc=$RC, out=$(head -c 300 "$OUT" | tr '\n' ' '))"
fi

echo "=== Directory batch add ==="
new_repo repo-batch
mkdir -p "$REPO/notes"
printf 'batch body one\n' > "$REPO/notes/one.md"
printf 'batch body two\n' > "$REPO/notes/two.md"
run_script "$REPO" -v PL -p aifiles-test/batch -y notes
if [ "$RC" -eq 0 ] && grep -qF "Found 2 markdown file(s)" "$OUT" && grep -q "Adding all files" "$OUT"; then
    ok "oba24 directory add with -y: Found 2 markdown file(s), Adding all files"
else
    bad "oba24 directory add with -y: Found 2 markdown file(s), Adding all files (rc=$RC, out=$(head -c 300 "$OUT" | tr '\n' ' '))"
fi
if [ -f "$PL_ROOT/aifiles-test/batch/one.md" ] && [ -f "$PL_ROOT/aifiles-test/batch/two.md" ]; then
    ok "oba25 both batch notes exist under resolved path"
else
    bad "oba25 both batch notes exist under resolved path"
fi

echo ""
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
