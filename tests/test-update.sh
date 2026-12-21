#!/usr/bin/env bash
# Test suite for `ai-files-update` (files / link-claude / link-kilo /
# link-opencode / link-agents / link-specify) — unattended flows via a fixture dist.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATE="$REPO_ROOT/bin/ai-files-update"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

for cmd in git rsync; do
    command -v "$cmd" >/dev/null 2>&1 || { echo "ERROR: missing $cmd" >&2; exit 2; }
done

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-update-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

# ---------------------------------------------------------------- dist fixture
DIST="$BASE/dist"
mkdir -p "$DIST/.ai-files/skills/alpha-skill" \
         "$DIST/.ai-files/skills/vendor/tool" \
         "$DIST/.ai-files/skills/other/tool" \
         "$DIST/.ai-files/agents" "$DIST/.ai-files/rules" "$DIST/.ai-files/commands" \
         "$DIST/.ai-files/dotclaude/commands" \
         "$DIST/.ai-files/dotkilo" "$DIST/.ai-files/dotopencode" \
         "$DIST/.ai-files/dotagents/agents" \
         "$DIST/.ai-files/dotspecify/templates" "$DIST/.ai-files/dotspecify/memory" \
         "$DIST/.opencode" "$DIST/.kilo"
printf 'VERSION=vtest\n'                     > "$DIST/.ai-files/VERSION"
printf -- '---\nname: alpha\ndescription: a\n---\nx\n' > "$DIST/.ai-files/skills/alpha-skill/SKILL.md"
printf -- '---\nname: tool\ndescription: t\n---\nx\n'  > "$DIST/.ai-files/skills/vendor/tool/SKILL.md"
printf -- '---\nname: tool2\ndescription: t\n---\nx\n' > "$DIST/.ai-files/skills/other/tool/SKILL.md"
printf 'helper\n' > "$DIST/.ai-files/agents/helper.md"
printf 'rule1\n'   > "$DIST/.ai-files/rules/r1.md"
printf 'cmd\n'     > "$DIST/.ai-files/commands/cmd1.md"
printf 'alpha\n'   > "$DIST/.ai-files/dotclaude/commands/alpha.md"
printf 'perms\n'   > "$DIST/.ai-files/dotclaude/settings.local.json"
ln -s ../VERSION "$DIST/.ai-files/dotclaude/version-link"
printf 'k\n' > "$DIST/.ai-files/dotkilo/kfile"
printf 'o\n' > "$DIST/.ai-files/dotopencode/ofile"
printf -- '---\nname: explorer\ndescription: native agent\n---\nBody.\n' > "$DIST/.ai-files/dotagents/agents/explorer.md"
# OMO (oh-my-opencode-slim): nested project-level prompt override shipped to client
# repos, mirroring config/opencode/oh-my-opencode/project/ rendered by prepare-dist.
mkdir -p "$DIST/.ai-files/dotopencode/oh-my-opencode-slim"
printf '# Orchestrator: Delegation Only\n' > "$DIST/.ai-files/dotopencode/oh-my-opencode-slim/orchestrator_append.md"
# dist/.opencode carries the same dir symlink as the real dist layout (create-symlinks),
# so `files` syncs it and link-opencode must skip entries already reachable through it.
ln -sfn ../.ai-files/dotopencode/oh-my-opencode-slim "$DIST/.opencode/oh-my-opencode-slim"
printf 'opencode-dist\n' > "$DIST/.opencode/README.md"
printf 'kilo-dist\n'     > "$DIST/.kilo/README.md"
printf 'tpl\n'          > "$DIST/.ai-files/dotspecify/templates/tpl.md"
printf 'constitution\n' > "$DIST/.ai-files/dotspecify/memory/constitution.md"
printf '{}\n'           > "$DIST/.ai-files/dotspecify/config.json"
printf 'agents-stub\n'  > "$DIST/AGENTS.md"
printf 'claude-stub\n'  > "$DIST/CLAUDE.md"

new_proj() { # <tag> [with-yaml] [extra-yaml-lines]
    P="$BASE/proj-$1"; export P
    rm -rf "$P"; mkdir -p "$P"
    git -C "$P" init -q
    if [ -n "${2:-}" ]; then
        { printf 'default_skills:\n  - alpha-skill\n';
          [ -n "${3:-}" ] && printf '  - %s\n' "$3"; } > "$P/default_skills.yaml"
    fi
}
# GIT_CONFIG_GLOBAL=/dev/null: the host's global excludesFile ignores
# .ai-files outright — fixtures must not inherit that.
run_upd() { OUT=$(cd "$P" && GIT_CONFIG_GLOBAL=/dev/null "$UPDATE" "$@" </dev/null 2>&1); RC=$?; export OUT RC; }
populate() { run_upd files -s "$DIST" -y; }
rl() { readlink -f "$1" 2>/dev/null; }   # resolved link target

echo "=== F1: files -s populates .ai-files from dist ==="
new_proj f1
populate
expect "f1 exits 0" test "$RC" -eq 0
expect "f1 VERSION copied" test "$(cat "$P/.ai-files/VERSION" 2>/dev/null)" = "VERSION=vtest"
expect "f1 skills present" \
    bash -c "test -f '$P/.ai-files/skills/alpha-skill/SKILL.md' && test -f '$P/.ai-files/skills/vendor/tool/SKILL.md'"
expect "f1 dotclaude nested symlink preserved" \
    test "$(rl "$P/.ai-files/dotclaude/version-link")" = "$P/.ai-files/VERSION"

echo "=== F2: dry-run leaves modified untracked file untouched ==="
new_proj f2
populate
printf 'changed\n' > "$P/.ai-files/VERSION"
run_upd files -s "$DIST" -d -y
expect "f2 exits 0" test "$RC" -eq 0
expect "f2 file kept" test "$(cat "$P/.ai-files/VERSION")" = "changed"
expect "f2 announces dry run" bash -c "printf '%s' \"\$OUT\" | grep -q 'DRY RUN'"

echo "=== F3: git-tracked modified file skipped even with -y ==="
new_proj f3
populate
GIT_CONFIG_GLOBAL=/dev/null git -C "$P" add -A
GIT_CONFIG_GLOBAL=/dev/null git -C "$P" -c user.email=t@t -c user.name=T commit -qm base
printf 'local-edit\n' > "$P/.ai-files/VERSION"
run_upd files -s "$DIST" -y
expect "f3 tracked file preserved" test "$(cat "$P/.ai-files/VERSION")" = "local-edit"
expect "f3 reports git-tracked skip" bash -c "printf '%s' \"\$OUT\" | grep -q 'Skipping git-tracked file: .ai-files/VERSION'"

echo "=== F4: untracked modified file overwritten with -y ==="
new_proj f4
populate
printf 'changed\n' > "$P/.ai-files/VERSION"
run_upd files -s "$DIST" -y
expect "f4 overwritten from dist" test "$(cat "$P/.ai-files/VERSION")" = "VERSION=vtest"

echo "=== F5: protected dirs and memory.db survive ==="
new_proj f5
populate
mkdir -p "$P/.ai-files/sessions" "$P/.ai-files/memory"
printf 'keep\n' > "$P/.ai-files/sessions/keep.md"
printf 'db\n'    > "$P/.ai-files/memory.db"
run_upd files -s "$DIST" -y
expect "f5 sessions file kept" test -f "$P/.ai-files/sessions/keep.md"
expect "f5 memory.db kept" test -f "$P/.ai-files/memory.db"

echo "=== F6: runtime artifacts untouched, never removal candidates ==="
new_proj f6
populate
mkdir -p "$P/.opencode/node_modules" "$P/.kilo/node_modules"
printf '{}' > "$P/.opencode/package.json"
printf 'j'   > "$P/.opencode/node_modules/x.js"
printf '{}' > "$P/.kilo/package.json"
run_upd files -s "$DIST" -y
expect "f6 runtime files kept" \
    bash -c "test -f '$P/.opencode/package.json' && test -f '$P/.opencode/node_modules/x.js' && test -f '$P/.kilo/package.json'"
expect "f6 node_modules not suggested for removal" \
    bash -c "! printf '%s' \"\$OUT\" | grep -q 'rm \".opencode/node_modules'"

echo "=== F7: target-only files become removal suggestions, kept on disk ==="
new_proj f7
populate
printf 'stale\n' > "$P/.ai-files/stale.txt"
run_upd files -s "$DIST" -y
expect "f7 suggestion printed" bash -c "printf '%s' \"\$OUT\" | grep -qF 'rm \".ai-files/stale.txt\"'"
expect "f7 stale file still on disk" test -f "$P/.ai-files/stale.txt"

echo "=== F8/F9: source handling ==="
new_proj f8
run_upd files -s "$BASE/no-such-dist" -y
expect "f8 missing source exits non-zero" test "$RC" -ne 0
run_upd files -s
expect "f9 --source without value rejected cleanly" test "$RC" -eq 1
expect "f9 usage error message" bash -c "printf '%s' \"\$OUT\" | grep -q 'requires a directory argument'"

echo "=== L: link-claude ==="
new_proj l1 with-yaml
populate
run_upd link-claude -y
expect "l1 exits 0" test "$RC" -eq 0
expect "l1 command file linked relatively" \
    bash -c "test \"\$(readlink -f '$P/.claude/commands/alpha.md')\" = '$P/.ai-files/dotclaude/commands/alpha.md' && case \"\$(readlink '$P/.claude/commands/alpha.md')\" in /*) false;; *) true;; esac"
expect "l1 nested symlink re-resolved" \
    test "$(rl "$P/.claude/version-link")" = "$P/.ai-files/VERSION"
expect "l1 default skill linked" \
    test "$(rl "$P/.claude/skills/alpha-skill")" = "$P/.ai-files/skills/alpha-skill"
expect "l1 vendored skills stay unlisted (not linked)" \
    bash -c "test ! -e '$P/.claude/skills/tool-vendor' && test ! -e '$P/.claude/skills/tool'"
expect "l1 agents NOT linked (opt-in since agents-management)" \
    test ! -e "$P/.claude/agents/helper.md"
expect "l1 settings.local.json copied, not symlinked" \
    bash -c "test -f '$P/.claude/settings.local.json' && test ! -L '$P/.claude/settings.local.json' && test \"\$(cat '$P/.claude/settings.local.json')\" = perms"

echo "=== L-collision: vendored name clash gets namespace suffix ==="
new_proj l2
printf 'default_skills:\n  - alpha-skill\n  - vendor/tool\n  - other/tool\n' > "$P/default_skills.yaml"
populate
run_upd link-claude -y
expect "l2 colliding vendor entry suffixed" \
    test "$(rl "$P/.claude/skills/tool-vendor")" = "$P/.ai-files/skills/vendor/tool"
expect "l2 second colliding entry suffixed too" \
    test "$(rl "$P/.claude/skills/tool-other")" = "$P/.ai-files/skills/other/tool"

echo "=== L3: rerun idempotent + stray flagged ==="
printf 'stray\n' > "$P/.claude/stray.md"
run_upd link-claude -y
expect "l3 rerun exits 0" test "$RC" -eq 0
expect "l3 stray flagged, kept" \
    bash -c "printf '%s' \"\$OUT\" | grep -qF 'rm \".claude/stray.md\"' && test -f '$P/.claude/stray.md'"

echo "=== L4: dry-run creates nothing ==="
new_proj l4 with-yaml
populate
run_upd link-claude -d -y
expect "l4 .claude not created" test ! -e "$P/.claude"
expect "l4 preview announced" bash -c "printf '%s' \"\$OUT\" | grep -q 'Would create directory: .claude'"

echo "=== L5: modified settings.local.json survives -y ==="
new_proj l5 with-yaml
populate
run_upd link-claude -y
printf 'my-local-perms\n' > "$P/.claude/settings.local.json"
run_upd link-claude -y
expect "l5 local edit kept under -y" test "$(cat "$P/.claude/settings.local.json")" = "my-local-perms"
expect "l5 warns about kept local copy" \
    bash -c "printf '%s' \"\$OUT\" | grep -q 'locally modified) — keeping local copy'"

echo "=== L6: legacy settings.local.json symlink converted to real copy ==="
new_proj l6 with-yaml
populate
mkdir -p "$P/.claude"
ln -s ../.ai-files/dotclaude/settings.local.json "$P/.claude/settings.local.json"
run_upd link-claude -y
expect "l6 symlink replaced by real file" \
    bash -c "test -f '$P/.claude/settings.local.json' && test ! -L '$P/.claude/settings.local.json' && test \"\$(cat '$P/.claude/settings.local.json')\" = perms"

echo "=== L7: interactive y overwrites modified settings.local.json ==="
new_proj l7 with-yaml
populate
run_upd link-claude -y
printf 'my-local-perms\n' > "$P/.claude/settings.local.json"
OUT=$(cd "$P" && printf 'y\n' | GIT_CONFIG_GLOBAL=/dev/null "$UPDATE" link-claude 2>&1); RC=$?
expect "l7 exits 0" test "$RC" -eq 0
expect "l7 confirmed overwrite applied" test "$(cat "$P/.claude/settings.local.json")" = "perms"

echo "=== K: link-kilo ==="
new_proj k1 with-yaml
populate
run_upd link-kilo -y
expect "k1 exits 0" test "$RC" -eq 0
expect "k1 dotkilo file linked" \
    test "$(rl "$P/.kilo/kfile")" = "$P/.ai-files/dotkilo/kfile"
expect "k1 rules linked" \
    test "$(rl "$P/.kilo/rules/r1.md")" = "$P/.ai-files/rules/r1.md"
expect "k1 default skill linked" \
    test "$(rl "$P/.kilo/skills/alpha-skill")" = "$P/.ai-files/skills/alpha-skill"

echo "=== K2: .kilo/skills as symlink skips individual linking ==="
new_proj k2 with-yaml
populate
ln -s /tmp/nowhere-kilo "$P/.kilo/skills"
run_upd link-kilo -y
expect "k2 skills dir left as symlink" \
    test "$(readlink "$P/.kilo/skills")" = "/tmp/nowhere-kilo"

echo "=== K3: node_modules symlink leftovers warned, kept ==="
new_proj k3 with-yaml
populate
mkdir -p "$P/.kilo/node_modules"
ln -s "$P/.ai-files/VERSION" "$P/.kilo/node_modules/pkg"
run_upd link-kilo -y
expect "k3 warning printed" \
    bash -c "printf '%s' \"\$OUT\" | grep -q 'node_modules contains symlinks'"
expect "k3 leftover symlink kept" test "$(rl "$P/.kilo/node_modules/pkg")" = "$P/.ai-files/VERSION"

echo "=== O: link-opencode ==="
new_proj o1 with-yaml
populate
run_upd link-opencode -y
expect "o1 exits 0" test "$RC" -eq 0
expect "o1 dotopencode file linked" \
    test "$(rl "$P/.opencode/ofile")" = "$P/.ai-files/dotopencode/ofile"
expect "o1 commands linked from .ai-files/commands" \
    test "$(rl "$P/.opencode/commands/cmd1.md")" = "$P/.ai-files/commands/cmd1.md"
expect "o1 rules linked" \
    test "$(rl "$P/.opencode/rules/r1.md")" = "$P/.ai-files/rules/r1.md"
expect "o1 default skill linked" \
    test "$(rl "$P/.opencode/skills/alpha-skill")" = "$P/.ai-files/skills/alpha-skill"

echo "=== O3: OMO nested prompt overrides (oh-my-opencode-slim) ==="
new_proj o3 with-yaml
populate
run_upd link-opencode -y
expect "o3 exits 0" test "$RC" -eq 0
expect "o3 nested override readable through synced symlink" \
    grep -q "Delegation Only" "$P/.opencode/oh-my-opencode-slim/orchestrator_append.md"
expect "o3 synced source stays a regular file (no rewrite through symlink)" \
    test -f "$P/.ai-files/dotopencode/oh-my-opencode-slim/orchestrator_append.md" && test ! -L "$P/.ai-files/dotopencode/oh-my-opencode-slim/orchestrator_append.md"
expect "o3 no broken symlinks under .opencode" \
    bash -c "! find -L '$P/.opencode' -type l 2>/dev/null | grep -q ."
run_upd link-opencode -y
expect "o3 re-run is idempotent, source still intact" \
    test -f "$P/.ai-files/dotopencode/oh-my-opencode-slim/orchestrator_append.md" && grep -q "Delegation Only" "$P/.opencode/oh-my-opencode-slim/orchestrator_append.md"
expect "o3 machine-global OMO warehouse never provisioned" \
    bash -c "! test -e '$P/.ai-files/dotopencode/oh-my-opencode' && ! test -e '$P/.opencode/oh-my-opencode'"
# Local first: OMO configs are provisioned from the client repo's OWN .ai-files/
# copy (made by `ai-files update files`), never linked back into the main
# ai-files repo — the dir symlink must be relative and resolve under $P.
expect "o3 dir symlink is relative into client-local .ai-files" \
    test "$(readlink "$P/.opencode/oh-my-opencode-slim")" = "../.ai-files/dotopencode/oh-my-opencode-slim"
expect "o3 provisioned file resolves inside the client repo" \
    bash -c "case \"\$(readlink -f '$P/.opencode/oh-my-opencode-slim/orchestrator_append.md')\" in '$P'/*) true ;; *) false ;; esac"
expect "o3 no provisioning link points into the main ai-files repo" \
    bash -c "! find '$P/.opencode' -type l -exec readlink {} \; 2>/dev/null | grep -q '$REPO_ROOT'"

echo "=== O2: runtime artifacts skipped in candidate scan ==="
mkdir -p "$P/.opencode/node_modules"
printf '{}' > "$P/.opencode/package.json"
printf 'j' > "$P/.opencode/node_modules/x.js"
run_upd link-opencode -y
expect "o2 runtime files kept and unflagged" \
    bash -c "test -f '$P/.opencode/package.json' && ! printf '%s' \"\$OUT\" | grep -q 'rm \".opencode/package.json\"'"

echo "=== A: link-agents ==="
new_proj a1 with-yaml
populate
run_upd link-agents -y
expect "a1 exits 0" test "$RC" -eq 0
expect "a1 dotagents agent linked relatively" \
    bash -c "test \"\$(readlink -f '$P/.agents/agents/explorer.md')\" = '$P/.ai-files/dotagents/agents/explorer.md' && case \"\$(readlink '$P/.agents/agents/explorer.md')\" in /*) false;; *) true;; esac"
expect "a1 opt-in warehouse agent NOT linked" \
    test ! -e "$P/.agents/agents/helper.md"
expect "a1 default skill linked" \
    test "$(rl "$P/.agents/skills/alpha-skill")" = "$P/.ai-files/skills/alpha-skill"
expect "a1 rules linked" \
    test "$(rl "$P/.agents/rules/r1.md")" = "$P/.ai-files/rules/r1.md"
expect "a1 commands linked" \
    test "$(rl "$P/.agents/commands/cmd1.md")" = "$P/.ai-files/commands/cmd1.md"
ln -s ../.ai-files/agents/helper.md "$P/.agents/agents/helper.md"
printf 'stray\n' > "$P/.agents/stray.md"
run_upd link-agents -y
expect "a1 rerun keeps opt-in agent unflagged" \
    bash -c "test -L '$P/.agents/agents/helper.md' && ! printf '%s' \"\$OUT\" | grep -q 'rm \".agents/agents/helper.md\"'"
expect "a1 stray file flagged" \
    bash -c "printf '%s' \"\$OUT\" | grep -q 'rm \".agents/stray.md\"'"
new_proj a2 with-yaml
populate
run_upd link-agents -d -y
expect "a2 dry-run exits 0 and does not create .agents" \
    bash -c "test '$RC' -eq 0 && test ! -e '$P/.agents'"

echo "=== S: link-specify ==="
new_proj s1
populate
run_upd link-specify -y
expect "s1 exits 0" test "$RC" -eq 0
expect "s1 .specify is a real directory" bash -c "test -d '$P/.specify' && test ! -L '$P/.specify'"
expect "s1 shared children linked" \
    bash -c "test \"\$(readlink -f '$P/.specify/templates')\" = '$P/.ai-files/dotspecify/templates' && test \"\$(readlink -f '$P/.specify/config.json')\" = '$P/.ai-files/dotspecify/config.json'"
expect "s1 memory copied locally once" \
    bash -c "test -f '$P/.specify/memory/constitution.md' && test ! -L '$P/.specify/memory'"

echo "=== S2: local memory edits survive reruns ==="
printf 'edited\n' > "$P/.specify/memory/constitution.md"
run_upd link-specify -y
expect "s2 local edit kept" test "$(cat "$P/.specify/memory/constitution.md")" = "edited"

echo "=== S3: legacy .specify symlink migrated under -y ==="
new_proj s3
populate
ln -s .ai-files/dotspecify "$P/.specify"
run_upd link-specify -y
expect "s3 replaced by real dir with linked children" \
    bash -c "test -d '$P/.specify' && test ! -L '$P/.specify' && test \"\$(readlink -f '$P/.specify/templates')\" = '$P/.ai-files/dotspecify/templates'"

echo "=== S4: dry-run creates nothing ==="
new_proj s4
populate
run_upd link-specify -d -y
expect "s4 .specify not created" test ! -e "$P/.specify"

echo "=== F10: root AGENTS.md/CLAUDE.md copied only when missing ==="
new_proj f10
populate
expect "f10 AGENTS.md copied when missing" test "$(cat "$P/AGENTS.md" 2>/dev/null)" = "agents-stub"
expect "f10 CLAUDE.md copied when missing" test "$(cat "$P/CLAUDE.md" 2>/dev/null)" = "claude-stub"
printf 'own-agents\n' > "$P/AGENTS.md"
printf 'own-claude\n' > "$P/CLAUDE.md"
run_upd files -s "$DIST" -y
expect "f10 own AGENTS.md kept" test "$(cat "$P/AGENTS.md")" = "own-agents"
expect "f10 own CLAUDE.md kept" test "$(cat "$P/CLAUDE.md")" = "own-claude"
expect "f10 skips reported" bash -c "printf '%s' \"\$OUT\" | grep -q 'AGENTS.md (exists - project has its own)'"

echo "=== D: dispatch ==="
new_proj d1 with-yaml
populate
run_upd -y link-claude
expect "d1 global opts before subcommand honored" \
    bash -c "test \"\$(readlink -f '$P/.claude/commands/alpha.md')\" = '$P/.ai-files/dotclaude/commands/alpha.md'"
run_upd bogus-sub
expect "d2 unknown subcommand rejected" test "$RC" -eq 1
run_upd help
expect "d3 help exits 0" test "$RC" -eq 0

echo ""
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
