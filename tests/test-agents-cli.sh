#!/usr/bin/env bash
# Test suite for the agents CLI family: ai-files-agent-enable / -disable /
# ai-files-agents-add / ai-files-agents-remove (opt-in agent activation).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

BASE="$(mktemp -d "${TMPDIR:-/tmp}/ai-files-agents-test.XXXXXX")"
trap 'rm -rf "$BASE"' EXIT

# Project fixture: bin copies + agent warehouse (own + two namespaces with a
# colliding leaf name to force the ambiguity path).
new_proj() { # new_proj <tag>
    P="$BASE/proj-$1"
    rm -rf "$P"
    mkdir -p "$P/bin" \
             "$P/.ai-files/agents/ag-kit" \
             "$P/.ai-files/agents/ns2" \
             "$P/.claude/agents" "$P/.kilo/agents" \
             "$P/.opencode/agents" "$P/.agents/agents"
    cp "$REPO_ROOT/bin/ai-files-agent-enable"  "$P/bin/"
    cp "$REPO_ROOT/bin/ai-files-agent-disable" "$P/bin/"
    cp "$REPO_ROOT/bin/ai-files-agents-add"    "$P/bin/"
    cp "$REPO_ROOT/bin/ai-files-agents-remove"  "$P/bin/"
    cp "$REPO_ROOT/bin/ai-files-skills-lock"    "$P/bin/"
    printf -- '---\nname: code-reviewer\ndescription: own top-level agent\n---\nBody.\n' \
        > "$P/.ai-files/agents/code-reviewer.md"
    printf -- '---\nname: debugger\ndescription: ag-kit debugger\n---\nBody.\n' \
        > "$P/.ai-files/agents/ag-kit/debugger.md"
    printf -- '---\nname: planner\ndescription: ag-kit planner\n---\nBody.\n' \
        > "$P/.ai-files/agents/ag-kit/planner.md"
    printf -- '---\nname: debugger\ndescription: ns2 debugger\n---\nBody.\n' \
        > "$P/.ai-files/agents/ns2/debugger.md"
    ENABLE="$P/bin/ai-files-agent-enable"
    DISABLE="$P/bin/ai-files-agent-disable"
    ADD="$P/bin/ai-files-agents-add"
    REMOVE="$P/bin/ai-files-agents-remove"
}

agent_link_count() { # count of symlinks named <leaf>.md across the four dirs
    local leaf="$1" n=0 d
    for d in .claude .kilo .opencode .agents; do
        [ -L "$P/$d/agents/$leaf.md" ] && n=$((n+1))
    done
    echo "$n"
}

run_in() { # run_in <cmd...> — captures OUT/RC from inside the fixture
    OUT=$(cd "$P" && "$@" </dev/null 2>&1)
    RC=$?
    export OUT RC
}

echo "=== agt1: enable (qualified name) creates 4 relative symlinks, idempotent ==="
new_proj one
run_in "$ENABLE" ag-kit/debugger
expect "agt1 exits 0" test "$RC" -eq 0
expect "agt1 creates 4 links" test "$(agent_link_count debugger)" -eq 4
expect "agt1 claude link resolves to warehouse file" \
    test "$(readlink -f "$P/.claude/agents/debugger.md")" = "$P/.ai-files/agents/ag-kit/debugger.md"
expect "agt1 link is relative" bash -c "! readlink '$P/.claude/agents/debugger.md' | grep -q '^/'"
run_in "$ENABLE" ag-kit/debugger
expect "agt1 rerun exits 0" test "$RC" -eq 0
expect "agt1 rerun still 4 links" test "$(agent_link_count debugger)" -eq 4
expect "agt1 rerun reports already enabled" bash -c "printf '%s' \"\$OUT\" | grep -q 'Already enabled'"

echo "=== agt2: --claude-only links one dir; two --only flags rejected ==="
new_proj two
run_in "$ENABLE" ag-kit/planner --claude-only
expect "agt2 exits 0" test "$RC" -eq 0
expect "agt2 exactly 1 link" test "$(agent_link_count planner)" -eq 1
expect "agt2 the link is claude" test -L "$P/.claude/agents/planner.md"
run_in "$ENABLE" ag-kit/planner --claude-only --kilo-only
expect "agt2 conflicting flags exit 3" test "$RC" -eq 3

echo "=== agt3: disable removes all links; no-op disable exits 0 ==="
new_proj three
run_in "$ENABLE" code-reviewer
expect "agt3 enabled 4 links" test "$(agent_link_count code-reviewer)" -eq 4
run_in "$DISABLE" code-reviewer
expect "agt3 disable exits 0" test "$RC" -eq 0
expect "agt3 all links removed" test "$(agent_link_count code-reviewer)" -eq 0
run_in "$DISABLE" code-reviewer
expect "agt3 no-op disable exits 0" test "$RC" -eq 0
expect "agt3 no-op reports not linked" bash -c "printf '%s' \"\$OUT\" | grep -q 'not linked in any target'"

echo "=== agt4: bare leaf resolution — unique resolves, ambiguous errors ==="
new_proj four
run_in "$ENABLE" planner
expect "agt4 unique leaf exits 0" test "$RC" -eq 0
expect "agt4 unique leaf links 4" test "$(agent_link_count planner)" -eq 4
run_in "$ENABLE" debugger
expect "agt4 ambiguous leaf exits 1" test "$RC" -eq 1
expect "agt4 ambiguity lists candidates" \
    bash -c "printf '%s' \"\$OUT\" | grep -q 'ag-kit/debugger' && printf '%s' \"\$OUT\" | grep -q 'ns2/debugger'"
expect "agt4 ambiguous links nothing" test "$(agent_link_count debugger)" -eq 0
run_in "$ENABLE" nonexistent-agent
expect "agt4 unknown agent exits 1" test "$RC" -eq 1
expect "agt4 unknown lists available" bash -c "printf '%s' \"\$OUT\" | grep -q 'Available agents'"

echo "=== agt5: agents-add from a local git repo (--list, --all --yes, last-wins) ==="
new_proj five
R="$BASE/repo-src"
mkdir -p "$R/agents"
printf -- '---\nname: repo-agent\ndescription: from fixture repo\n---\nBody one.\n' \
    > "$R/agents/repo-agent.md"
printf -- '---\nname: second-agent\ndescription: another one\n---\nBody.\n' \
    > "$R/agents/second-agent.md"
printf -- '# not an agent\n' > "$R/README.md"
git -C "$R" init -q -b main
git -C "$R" -c user.email=t@t -c user.name=t add -A
git -C "$R" -c user.email=t@t -c user.name=t commit --no-gpg-sign -qm fixture
run_in "$ADD" "$R" --list
expect "agt5 --list exits 0" test "$RC" -eq 0
expect "agt5 --list shows repo-agent" bash -c "printf '%s' \"\$OUT\" | grep -q 'repo-agent'"
expect "agt5 --list filters README (no frontmatter)" bash -c "! printf '%s' \"\$OUT\" | grep -q 'README'"
run_in "$ADD" "$R" --all --yes
expect "agt5 --all --yes exits 0" test "$RC" -eq 0
expect "agt5 installed repo-agent flat" test -f "$P/.ai-files/agents/repo-agent.md"
expect "agt5 installed second-agent flat" test -f "$P/.ai-files/agents/second-agent.md"
expect "agt5 hints activation command" bash -c "printf '%s' \"\$OUT\" | grep -q 'Activate with: ai-files agent enable repo-agent'"
printf -- '---\nname: repo-agent\ndescription: updated\n---\nBody two.\n' > "$R/agents/repo-agent.md"
git -C "$R" -c user.email=t@t -c user.name=t commit --no-gpg-sign -qam update
run_in "$ADD" "$R" --agent repo-agent --yes
expect "agt5 re-add exits 0" test "$RC" -eq 0
expect "agt5 --yes silences replace note" bash -c "! printf '%s' \"\$OUT\" | grep -q 'Replacing existing'"
expect "agt5 last install wins (content updated)" \
    bash -c "grep -q 'Body two.' '$P/.ai-files/agents/repo-agent.md'"
run_in "$ADD" "$R" --agent no-such-agent
expect "agt5 unknown --agent exits 5" test "$RC" -eq 5

echo "=== agt6: agents-remove unlinks + deletes; unknown name exits 1 ==="
new_proj six
printf -- '---\nname: repo-agent\ndescription: x\n---\nBody.\n' > "$P/.ai-files/agents/repo-agent.md"
run_in "$ENABLE" repo-agent
expect "agt6 enabled 4 links" test "$(agent_link_count repo-agent)" -eq 4
run_in "$REMOVE" repo-agent
expect "agt6 remove exits 0" test "$RC" -eq 0
expect "agt6 file deleted" test ! -e "$P/.ai-files/agents/repo-agent.md"
expect "agt6 links gone" test "$(agent_link_count repo-agent)" -eq 0
run_in "$REMOVE" repo-agent
expect "agt6 unknown name exits 1" test "$RC" -eq 1

echo "=== agt7: disable removes legacy namespace dir symlink ==="
new_proj seven
ln -sfn "$P/.ai-files/agents/ag-kit" "$P/.claude/agents/ag-kit"
ln -sfn "$P/.ai-files/agents/ag-kit" "$P/.kilo/agents/ag-kit"
run_in "$DISABLE" ag-kit/debugger
expect "agt7 exits 0" test "$RC" -eq 0
expect "agt7 legacy claude dir link removed" test ! -L "$P/.claude/agents/ag-kit"
expect "agt7 legacy kilo dir link removed" test ! -L "$P/.kilo/agents/ag-kit"
expect "agt7 warns about legacy link" bash -c "printf '%s' \"\$OUT\" | grep -q 'legacy namespace link'"

echo ""
echo "================================"
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
