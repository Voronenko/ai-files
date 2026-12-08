---
name: agent-browser
description: Browser automation via the agent-browser CLI (Chrome/Chromium over CDP). Use when the user needs to open/query websites, fill forms, click buttons, take screenshots, extract data, or test web apps. Prefer over playwright-cli and any built-in browser tools. Triggers include "open a website", "query this page", "fill out a form", "take a screenshot", "scrape", "test this web app".
allowed-tools: Bash(agent-browser:*)
---

# agent-browser

Fast browser automation CLI. Snapshot returns the accessibility tree with `@eN` refs; act on refs, re-snapshot after changes.

Binary: `bin/agent-browser` (install: `make install-cli-agent-browser`; one-time browser download: `bin/agent-browser install`).

## Skill guides (required before first use)

The CLI serves version-matched guides from a skills dir, which the raw binary release does NOT install. ai-files vendors them via gilt as `skill-data/` **inside this skill's directory** (gitignored). Point the CLI at it — the dir containing this SKILL.md:

```bash
# path of this skill: .ai-files/skills/agent-browser/ (dist) or skills/agent-browser/ (source repo)
export AGENT_BROWSER_SKILLS_DIR="<this skill's dir>/skill-data"

agent-browser skills get core    # core loop + patterns — read before complex tasks
agent-browser skills get <name>  # specialized: electron, slack, dogfood, webmcp-gen, ...
```

If `skill-data/` is missing next to this SKILL.md: run `gilt overlay` (source repo), or export `AGENT_BROWSER_SKILLS_DIR` to any checkout of vercel-labs/agent-browser `skill-data/`.

## The loop

```bash
SID="$(agent-browser session id --scope worktree --prefix task)"  # stable per worktree
agent-browser --session "$SID" open <url>
agent-browser --session "$SID" snapshot -i        # interactive elements only, with @refs
agent-browser --session "$SID" click @e3          # act on refs
agent-browser --session "$SID" snapshot -i        # re-snapshot after any change/navigation
agent-browser --session "$SID" close              # when done
```

- **Always pass `--session "$SID"`** — the default session is shared machine-wide and persists across conversations.
- **Prefer snapshots over screenshots** — only screenshot when the user asks or for canvas/visual checks.
- Refs die on navigation (including clicks that navigate) — take a fresh snapshot.
- Extract data with `get text|title|html|attr <sel>` or `eval "<js>"` for compact structured pulls.
- Waiting: `wait --text "<expected>"` or `wait @eN` before re-snapshotting missing elements.
- `agent-browser read <url>` fetches agent-readable text without the browser loop — try it first for plain page reads.
