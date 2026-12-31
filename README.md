# AI Files

## Dist

The `dist/` folder contains distribution files that will be copied to your code repository. This directory serves as a centralized source for AI Files project configuration, commands, skills, rules, prompts, and plugins that are distributed across different AI development tools.

### Directory Structure

The `dist/` directory organizes files into logical subdirectories aligned with target platforms:

- **`.ai-files/`** - Main AI Files distribution directory
  - `commands/` - Custom commands for session management and memory operations
  - `prompts/` - Prompts and instruction templates
  - `rules/` - Rules for different modes (architect, code, debug)
  - `skills/` - Claude Code skills and templates
  - `plugins/` - Plugin files for various tools

- **Root level files** - `AGENTS.md` and `CLAUDE.md` for agent configuration

### Target Platforms

The distribution is designed to work with multiple AI development platforms:

- **`.kilo/`** - Kilocode configuration and workflows
  - `workflows/` - Kilocode workflow definitions
  - `skills/` - Kilocode skills (shared with Claude)
- **`.claude/`** - Claude Code configuration
  - `commands/` - Claude Code commands (linked from `.ai-files/commands/`)

### Symlink Strategy

The build process uses symlinks to maintain flexibility and avoid duplication:

- **Shared resources**: The `skills/` directory is symlinked to both `.kilo/skills/` and `.claude/skills/` to ensure skills are available to both platforms
- **Platform-specific configs**: Each platform (`.kilo/`, `.claude/`) gets its own symlink to the `dist/` directory
- **Single source of truth**: The AI Files repository maintains its own `dist/` directory, which is then symlinked by each platform to their respective configuration directories

### Build Process

The Makefile orchestrates distribution build through several targets:

- **`make build`** - Prepares the `dist/` directory by creating necessary subdirectories and copying source files


## Marketplace

This repository publishes skills as a [Claude Code marketplace](https://docs.anthropic.com/en/docs/claude-code/plugin-marketplaces) via `.claude-plugin/marketplace.json`. The marketplace bundles local skills from `skills/` into installable plugins — 9 plugins in total: two grouped bundles (`ai-files-dev-swiss-knife`, `ai-files-lnav`) and 7 individual skill plugins. Every plugin name is namespaced with the `ai-files-` prefix (e.g. `ai-files-graphify`); the underlying skill invocation names (`/graphify`) stay bare.

### Generating the marketplace

```bash
./bin/ai-files-marketplace-update
# or via the dispatcher:
./bin/ai-files marketplace update
```

This walks `skills/`, reads each `SKILL.md` frontmatter, and writes `.claude-plugin/marketplace.json`.

### Registering the marketplace

**Interactive (recommended):**

```bash
./bin/ai-files marketplace install
```

Registers the ai-files marketplace from GitHub (`Voronenko/ai-files`) at project scope by default and optionally adds the 3rd party vendor skills marketplace. Use `--scope user` for per-user registration. Run `./bin/ai-files marketplace update` first to regenerate `marketplace.json` locally, then commit and push so the remote stays current.

**Non-interactive:**

```bash
./bin/ai-files marketplace install --yes
```

**Manual registration:**

```bash
# From GitHub
claude plugin marketplace add Voronenko/ai-files

# From local path (development)
claude plugin marketplace add .

```

### Installing plugins

```bash
# Install the dev tool bundle (adr-tools, mermaid, obsidian-cli, plantuml)
claude plugin install ai-files-dev-swiss-knife

# Install individual skills
claude plugin install ai-files-graphify
claude plugin install ai-files-lnav
claude plugin install ai-files-playwright-cli
```

### Available plugins

| Plugin | Type | Skills |
|--------|------|--------|
| `ai-files-dev-swiss-knife` | group (4) | adr-tools, mermaid, obsidian-cli, plantuml |
| `ai-files-graphify` | individual | graphify |
| `ai-files-humble-pr-review` | individual | humble-pr-review |
| `ai-files-lnav` | group (2) | lnav, lnav-unattended |
| `ai-files-ops-github-actions-versions` | individual | ops-github-actions-versions |
| `ai-files-playwright-cli` | individual | playwright-cli |
| `ai-files-pyenv-poetry-virtual-env` | individual | pyenv-poetry-virtual-env |
| `ai-files-revealjs-markdown` | individual | revealjs-markdown |
| `ai-files-zellij` | individual | zellij |

### Adding new skill groupings

Edit the `SKILL_GROUPS` dictionary at the top of `bin/ai-files-marketplace-update`:

```python
SKILL_GROUPS = {
    "dev-swiss-knife": {
        "skills": ["adr-tools", "mermaid", "obsidian-cli", "plantuml"],
        "description": "Swiss army knife of dev tools: ADR, diagrams, Obsidian CLI, PlantUML",
    },
    # Add new groups here:
    # "my-group": {
    #     "skills": ["skill-a", "skill-b"],
    #     "description": "Description of the group",
    # },
}
```

Skills listed in a group are combined into one installable plugin. Any skill not listed in `SKILL_GROUPS` becomes its own individual plugin entry automatically. The `ai-files-` prefix is applied to every emitted plugin name by the generator (`PLUGIN_PREFIX` in `bin/ai-files-marketplace-update`), so keep the `SKILL_GROUPS` keys and `SKILL.md` `name:` fields bare.


## ai-files

The `ai-files` is a command-line interface that provides various utilities for managing AI Files project configuration, MCP servers, memory services, and more. It serves as a dispatcher that routes commands to specialized subcommands.

### ai-files mcp

Configure and manage MCP (Model Context Protocol) servers across three project config files:

- `.mcp.json` — **primary** (Claude/Kilo format, source of truth)
- `opencode.json` — secondary (`mcp` section, opencode format)
- `zcode.json` — secondary (`mcp.servers`, zcode format)

Every mutating command (`add`, `add-json`, `remove`) writes the primary first, then applies the equivalent converted change to both secondaries in the same run. Unrelated keys (e.g. `permission`, `lsp` in `opencode.json`) are merged, never overwritten; missing files are created from skeletons. The per-server `autoApprove` list is stored in `.mcp.json` only — opencode/zcode do not support it. The per-server `alwaysLoad` flag (e.g. codegraph) is carried into both secondary configs by the converters. Re-syncing an existing server preserves its secondary `enabled` flag, so a deliberately disabled server stays disabled. Before writing, all three config files are validated as JSON to avoid partial multi-file updates.

**Usage:**
```bash
ai-files mcp <command> [options]
```

**Commands:**

| Command | Description |
|---------|-------------|
| `serve [options] -- <cmd> [args...]` | Start an MCP stdio server with environment variables |
| `add [-y] [--dry-run] <name> <cmd|url> [...]` | Add MCP server entry with specified transport |
| `add [-y] [--dry-run] <known-name>` | Register a built-in server (`repo-memory`, `ssh-manager`, `codegraph`, `graphify`) into all configs |
| `remove [-y] [--dry-run] <name>` | Remove MCP server from all configs (asks for confirmation unless `-y`) |
| `list` | List servers with per-file presence (`✓` in sync, `~` diverged, `-` absent) |
| `get <name>` | Get details about a specific server (primary) |
| `add-json <name> <json>` | Add server via raw JSON configuration |
| `sync [-y] [--dry-run] [--check]` | Propagate `.mcp.json` entries into `opencode.json` / `zcode.json`; `--check` is a read-only drift probe (exit 0/1); reports secondary-only servers untouched |
| `shared-memory [-y] [--dry-run] [--check] [--force]` | Shared memory DB + session files for nested checkouts; `--force` shares at any repo path (see below) |
| `memory-path [-y] [--dry-run] [--check]` | Align the memory DB path across configs (see below) |
| `memory-import <src.db> [tgt.db] [--execute]` | Merge memories from one `memory.db` into another (dry-run by default) |
| `known` | Print built-in server names (one per line) |
| `has <name>` | Exit-code probe: 0 when `<name>` exists in `.mcp.json` |
| `opencode [src] [dst]` | One-shot import into `opencode.json` (backward compatible) |
| `help` | Show help message |

**Options for `add` command:**
- `--transport http|sse|stdio` - Specify transport type (required unless adding a known server by name)
- `--env NAME=VALUE` - Add environment variable (can repeat)
- `-y, --yes` - Auto-confirm prompts
- `--dry-run` - Show what would be written without modifying files
- `--` - End of options marker

**Config shapes (OpenCode V2):** `.mcp.json` is the source of truth; `opencode.json` entries are written to `mcp.servers.<name>` — `{type:"local", command:[…], environment:{…}}` with **no `enabled`** (V2 reads `disabled`; a legacy `enabled:false` is migrated to `disabled:true`), `codemode` only when `false` (V2 default is `true`), and `protocol` carried from the primary. Legacy flat `mcp.<name>` entries (V1, deprecated) are migrated in place on the next `add`/`sync` and deleted. The built-in `repo-memory` registration carries **`protocol: "legacy"`**: OpenCode V2 probes every local server with the 2026-07-28 `server/discover` request, which classic stdio servers ignore — the probe stalls the handshake (measured 97.5 s vs ~2 s for a legacy `initialize`); `protocol: "legacy"` skips it. Two operational consequences worth knowing: a session created while a server is still connecting never gets its Code Mode catalog (`/reload` reconnects servers but does not rebuild an existing session's catalog — open a fresh session), and even with `legacy` the ~4 s connect exceeds the 2 s per-request wait, so the very first request of a brand-new session can start without the tools (later requests get them; `mcp.timeout.{startup,catalog,execution}` knobs exist if needed). Do not enable `pool` for repo-memory — its relative `MCP_MEMORY_SQLITE_PATH` is per-project and pooling would mix databases.

**Examples:**

Register built-in servers by name (writes all three configs):
```bash
ai-files mcp add repo-memory
ai-files mcp add ssh-manager -y
```

Add HTTP transport server:
```bash
ai-files mcp add --transport http sentry https://mcp.sentry.dev/mcp
```

Add SSE transport server:
```bash
ai-files mcp add --transport sse asana https://mcp.asana.com/sse
```

Add stdio transport server with environment variables:
```bash
ai-files mcp add --transport stdio git --env TOKEN=AA -- npx -y git-mcp-server
```

List servers across all configs:
```bash
ai-files mcp list
```

Get server details:
```bash
ai-files mcp get git
```

Remove a server:
```bash
ai-files mcp remove git
```

Repair drift between the primary and the other configs:
```bash
ai-files mcp sync            # interactive
ai-files mcp sync -y         # auto-confirm
ai-files mcp sync --dry-run  # preview only
```

Start MCP server with custom environment:
```bash
ai-files mcp serve --env XYZ=111 -- ./server-binary --stdio
```

**Nested checkouts & shared memory DB**

When a repository is checked out inside a folder named after the repo itself — `<git-repo-name>/<clone-folder>` (e.g. `premapp-backend/mig-repo` or `premapp-backend/premapp-backend`); the repo name is taken from the remote origin URL, falling back to the checkout folder name — sibling clones under the same parent can share one memory database:

```bash
ai-files mcp shared-memory               # detect + propose migration
ai-files mcp shared-memory --check        # silent exit code probe (0 = nested)
ai-files mcp shared-memory --force        # share at ANY repo path
ai-files setup --shared-memory            # same, from the setup wizard
```

It creates `<parent>/.ai-files-shared/`, rewrites `MCP_MEMORY_SQLITE_PATH` from `.ai-files/memory.db` to `../.ai-files-shared/memory.db` in every config that still uses the default path (custom paths are reported but never touched), and offers to copy an existing database using a consistent `sqlite3 .backup` snapshot (raw-copy fallback when sqlite3 is unavailable). An existing `memory.db` in the shared folder is **never touched** — memories can be merged manually with `ai-files mcp memory-import`. It also offers to share session files: `.ai-files/sessions/` is merged into `<parent>/.ai-files-shared/sessions/` (existing shared session files are never overridden) and replaced by a relative symlink, so every clone under the parent records its workouts in one shared history. `--force` applies all of this at any repo path, not only nested checkouts. `ai-files mcp add repo-memory` proposes the shared path automatically when a nested checkout is detected.

**Sharing the memory DB across projects (`memory-path` / `memory-import`)**

To point several projects at one memory DB, export a global `MCP_MEMORY_SQLITE_PATH` — on every `ai-files setup` run (and via `ai-files mcp memory-path` directly) the desired path is resolved as `MCP_MEMORY_SQLITE_PATH` > stored `aifiles.memory-db-path` git-config key > whatever `.mcp.json` currently uses, compared after normalizing relative paths against the repo root. On drift all three configs are realigned and the used path is pinned into `aifiles.memory-db-path`; `--check` is a silent exit-code probe (0 = in sync) for scripting.

```bash
ai-files mcp memory-path --check  # 0 = in sync, 1 = drift
MCP_MEMORY_SQLITE_PATH=~/.ai-files-global/memory.db ai-files mcp memory-path -y
```

When the path changes and both the old and the new `memory.db` exist, an import (merge) of the old DB into the new one is offered. The same merge is available standalone:

```bash
ai-files mcp memory-import ../old-repo/.ai-files/memory.db            # dry-run preview
ai-files mcp memory-import ../old-repo/.ai-files/memory.db --execute  # apply (target defaults to the configured DB)
```

The merge (`bin/ai-files-mcp-memory-import`, python3) uses the `content_hash` as identity — duplicates are skipped, source row ids are never preserved — and inserts via explicit column lists so service schema changes don't break it. Graph edges and beliefs are merged in a second phase, keeping only edges whose endpoints survived. When both DBs use the same embedding dimension and the mcp-memory-service environment is available (pipx venv auto-detected, or `MCP_MEMORY_PYTHON`), embeddings are copied directly; otherwise imported rows are searchable via exact/FTS but not semantic search until re-stored. Imported rows carry an `imported:<label>` tag and a `merge_id` in their metadata for traceability.

### ai-files memory

Manage MCP Memory Service for the current project. This utility helps you check memory service status, view statistics, and launch the HTTP UI interface.

**Usage:**
```bash
ai-files memory <command>
```

**Commands:**

| Command | Description |
|---------|-------------|
| `status` | Show memory service status and statistics |
| `ui` | Start memory service with HTTP UI interface |
| `help` | Show help message |

**Configuration Search Locations:**
The script searches for memory MCP server configuration in:
- `.claude/config.json`
- `.mcp.json`
- `mcp.json`

**Examples:**

Check memory service status:
```bash
ai-files memory status
```

This will display:
- Configuration file location
- Server name
- Total memories count
- Database path
- Memory CLI tool status
- Detailed memory statistics (if CLI tool is available)

Start memory service with HTTP UI:
```bash
ai-files memory ui
```

This will:
- Load environment variables from MCP config
- Start the memory server with HTTP interface
- Allow you to interact with the memory service through a web UI

### ai-files obsidian-add

Add a new entry to Obsidian from an existing markdown file with AI Files defaults. This utility automatically adds relevant tags and organizes notes in your Obsidian vault.

**Usage:**
```bash
ai-files obsidian-add [options] <markdown-file>
```

**Environment Variables (defaults):**
- `AI_FILES_VAULT` - Default vault name
- `AI_FILES_VAULT_DEFAULT_PATH` - Default folder path within vault

**Auto-added Tags:**
- `#session` - Added to every note
- `#repo-<repo_name>` - Current git repository name

**Options:**

| Option | Description |
|--------|-------------|
| `-v vault` | Target vault name (default: `$AI_FILES_VAULT`) |
| `-p <path>` | Folder path within vault (default: `$AI_FILES_VAULT_DEFAULT_PATH` or git repo name) |
| `-t <tags>` | Additional comma-separated tags (e.g., "work,ideas") |
| `-n <name>` | Note name (defaults to source filename) |
| `-o` | Open note after creating in Obsidian |
| `-h, --help` | Show help message |

**Examples:**

Use environment defaults:
```bash
ai-files obsidian-add ./note.md
```

Override vault:
```bash
ai-files obsidian-add -v KB ./note.md
```

Override path:
```bash
ai-files obsidian-add -p "custom/path" ./note.md
```

Add with extra tags and open in Obsidian:
```bash
ai-files obsidian-add -t "work,ideas" ./note.md -o
```

### ai-files skills-add

Install Claude Code skills from git repositories. Project mode (default) installs into `.ai-files/skills/`, records each skill in the committed `skills-lock.json` (vercel-labs compatible), and links it across the agent skill directories (`.claude/`, `.kilo/`, `.opencode/`, `.agents/`). Global mode (`--global`) targets `~/.claude/skills/` and is not lock-tracked.

**Usage:**
```bash
ai-files skills-add <REPO_SOURCE> [OPTIONS]
```

**Arguments:**
- `REPO_SOURCE` - Repository source (URL, shorthand, or path)
  - Examples: `vercel-labs/agent-skills` or `https://github.com/vercel-labs/agent-skills`

**Options:**

| Option | Description |
|--------|-------------|
| `-l, --list` | List available skills without installing |
| `-s, --skill <name>` | Install specific skill(s) (repeatable) |
| `-a, --all` | Install all available skills |
| `-g, --global` | Install to global directory (`~/.claude/skills/`); no lock entry, no agent links |
| `-y, --yes` | Skip confirmation prompts (non-interactive mode) |
| `-m, --method <mode>` | Global mode only: `symlink` or `copy` (default: symlink) |
| `-h, --help` | Show help message |

**Environment Variables:**
- `INSTALL_INTERNAL_SKILLS` - Include skills marked as internal (default: 0)
- `SKILLS_CLONE_TIMEOUT` - Git clone timeout in seconds (default: 300)
- `AI_FILES_SKILLS_ENGINE` - Fetch engine: `gh|git|auto` (default auto — use `gh skill install` when the `gh` CLI has skills support)

**Examples:**

List available skills:
```bash
ai-files skills-add vercel-labs/agent-skills --list
```

Install specific skill (project: `.ai-files/skills` + lock entry + agent links):
```bash
ai-files skills-add vercel-labs/agent-skills --skill frontend-design
```

Install all skills globally:
```bash
ai-files skills-add vercel-labs/agent-skills --all --global
```

Non-interactive installation (CI/CD):
```bash
ai-files skills-add vercel-labs/agent-skills --skill frontend-design --yes
```

### ai-files skills lock / install / remove

`skills-lock.json` at the repository root records every external skill
installed into `.ai-files/skills/` (which is gitignored and wiped by dist
rebuilds) — source, repo-relative `skillPath`, and a `computedHash` — in the
vercel-labs/skills format. Commit it.

```bash
ai-files skills lock list          # inspect entries
ai-files skills lock init          # audit .agents/skills for untracked skills
ai-files skills install            # restore missing locked skills + link agents
ai-files skills install --force    # also reinstall drifted ones (re-stamps hashes)
ai-files skills remove <name>      # unlink + delete skill + drop lock entry
```

Every `skills add` / `skills remove` action refreshes the lock automatically.
See [docs/ai-files-skills-lock.md](docs/ai-files-skills-lock.md),
[docs/ai-files-skills-install.md](docs/ai-files-skills-install.md) and
[docs/ai-files-skills-remove.md](docs/ai-files-skills-remove.md).

### ai-files agents

Agents (subagent `.md` definitions) live in the warehouse
`.ai-files/agents/` (top-level `*.md` + namespace dirs like `ag-kit/`)
and are **opt-in: none are linked by default**. Neither `make build`
nor `ai-files update link-*` activates any agent.

```bash
ai-files agents                    # interactive fzf UI (enable/disable/toggle)
ai-files agent enable <name>       # link one agent into .claude/.kilo/.opencode/.agents
ai-files agent disable <name>      # unlink it
ai-files agents add <REPO>         # install agents from a git repository
ai-files agents add <REPO> --list  # list available agents
ai-files agents add <REPO> --all --global   # install to ~/.claude/agents/
ai-files agents remove <name>      # unlink + delete from the warehouse
```

Names: bare leaf (`debugger`) resolves when unique; use the qualified
name (`ag-kit/debugger`) when the same leaf exists in several
namespaces. Enable links `<leaf>.md` relatively into all four agent
dirs; `--claude-only/--kilo-only/--opencode-only/--agents-only` scope
it to one.

There is no `agents-lock.json`: agent files persist in `.ai-files/agents/`
(`ai-files update files` never deletes them), so commit-installed agents
survive updates.

**Migration note** — deployments from older builds may still carry
every agent linked (including whole-namespace dir links like
`.claude/agents/ag-kit`). Run `ai-files agents`, select all and press
`d`, then `ai-files agent disable ag-kit/<name>` once to remove the
legacy namespace link.

### ai-files worktree

Set up ai-files symlinks in git worktrees. This utility automatically configures AI coding agent symlinks and configuration files when working with git worktrees, ensuring each worktree has access to the main repository's AI files configuration.

**Usage:**
```bash
ai-files worktree
```

**Prerequisites:**
- Must be run from within a git worktree (not the main repository)
- The main repository must have `.ai-files/` directory

**What it does:**
1. **Detects worktree environment** - Verifies the command is running from within a git worktree
2. **Finds main repository** - Locates the main ai-files repository using `git rev-parse --git-common-dir`
3. **Creates `.ai-files` symlink** - Links worktree's `.ai-files` → main repository's `.ai-files`
4. **Copies agent symlinks** - Replicates symlinks for `.claude`, `.kilo`, `.specify` if they exist in the main repository root
5. **Copies `.mcp.json`** - Copies MCP configuration from main repository if it exists

**Examples:**

Create a worktree and set it up:
```bash
# Create a new worktree
git worktree add ../my-project-feature -b feature/new-feature

# Navigate to the worktree
cd ../my-project-feature

# Run the setup script
ai-files worktree
```

**Output example:**
```
✅ Running within git worktree: /path/to/worktree
ℹ️  Finding main ai-files repository...
✅ Found main repository: /path/to/main/repo
ℹ️  Creating .ai-files symlink...
✅ .ai-files linked -> /path/to/main/repo/.ai-files
✅ .claude linked -> .ai-files/dotclaude
✅ .kilo linked -> .ai-files/dotkilo
✅ .mcp.json copied

📋 Summary:
   • .ai-files linked to /path/to/main/repo/.ai-files
   • Agent symlinks copied from main repository
   • .mcp.json copied
```

**Notes:**
- If symlinks or files already exist, the script skips them with a warning
- Existing `.ai-files` symlink will be replaced if found
- The script exits with an error if `.ai-files` exists but is not a symlink
- Run this script once per worktree after creating it

### ai-files update

Update `.ai-files/`, `.claude/`, `.kilo/` directories from `dist/`. This utility handles recursive copying of files and folders, preserves relative symlinks, detects locally modified files, and provides interactive confirmation with diff view.

**Usage:**
```bash
ai-files update [OPTIONS]
```

**Options:**

| Option | Description |
|--------|-------------|
| `-s, --source DIR` | Source directory (default: `./dist`) |
| `-y, --yes` | Automatically overwrite all modified files |
| `-n, --no` | Skip all modified files (no overwrite) |
| `--dry-run` | Show what would be done without making changes |
| `-v, --verbose` | Enable verbose output |
| `-h, --help` | Show help message |

**Features:**
- Preserves relative symlinks
- Detects locally modified files and asks for confirmation with diff
- Tracks and reports copied, deleted, and skipped files
- Shows detailed summary of all changes

**Examples:**

Interactive update (asks for each modified file):
```bash
ai-files update
```

Auto-overwrite all changes:
```bash
ai-files update -y
```

Skip all local changes:
```bash
ai-files update -n
```

Preview changes only (dry run):
```bash
ai-files update --dry-run
```

Verbose output with detailed file operations:
```bash
ai-files update -v
```

Update from custom source directory:
```bash
ai-files update -s /path/to/custom/dist
```

### ai-files setup

Interactive one-shot setup for an ai-files-managed git repository.
Must be run from the **root** of a git repository (exits with an error otherwise).

**Usage:**
```bash
ai-files setup [--shared-memory]
```

`--shared-memory` forces the shared memory proposal of step 6 at **any** repo path (memory DB + session files at `../.ai-files-shared/`), not only for nested checkouts.

**Steps (each interactive):**
0. Bootstrap `.ai-files/` if missing (`ai-files update files`)
1. Sync `.ai-files/VERSION` from `dist/` if stale (`ai-files update files`)
2. Obsidian integration config — shows current config via `ai-files config`, or offers `ai-files config setup` when the `aifiles.*` keys are missing
3. Relink agent folders — per-agent y/N for `link-claude`, `link-kilo`, `link-opencode`, `link-agents`, `link-specify`
4. Initialize graphify — copies `.graphifyignore` to the repo root when `graphify-out/` is absent (a present `.graphifyignore` counts as done); then validates the graphify backend stored in repo git config (`aifiles.graphify-backend` / `aifiles.graphify-model`) — when unset, offers a numbered selection over graphify built-ins + registered custom providers (`ollama-local` is the default). Choosing `ollama-local` asks for the model: an fzf picker over presets (`glm-4.7-flash`, `deepseek-coder-v2:latest`) plus installed models, any custom name accepted (plain prompt when fzf is absent); the choice is validated against `ollama list`, offering `ollama pull` on the spot — a failed pull re-asks, declining keeps the name unverified
5. Create missing dotfile templates — `.mcp.json`, `opencode.json`, `zcode.json` copied from the ai-files install root
6. Register known MCP servers when missing — offers `ai-files mcp add repo-memory` / `add ssh-manager` (each writes `.mcp.json`, `opencode.json`, `zcode.json` in one run); when the repo is a nested checkout (`<git-repo-name>/<clone-folder>`) or `--shared-memory` was passed, additionally proposes sharing the memory DB + session files at `../.ai-files-shared/`; finally validates the memory DB path on every run — a global `MCP_MEMORY_SQLITE_PATH` env var (or the stored `aifiles.memory-db-path` git-config key) wins over whatever the configs use, realigning all three via `ai-files mcp memory-path` and offering a memory import when both old and new DBs exist
7. Suggest ignore entries for untracked setup files (`.claude/`, `.graphifyignore`, `.kilo/`, `.mcp.json`, `.opencode/`, `.specify/`, `opencode.json`, `zcode.json`) — written to `.gitignore.local` (symlink to `./.git/info/exclude`) when present, else `.gitignore`

**Setting up a repo in shared memory + session files mode**

To share the repo-memory database and workout session files with sibling clones at any checkout path (not only nested `<repo>/<clone>` layouts):

```bash
cd <repo-root>
ai-files setup --shared-memory
```

Walk through the steps as usual; at step 6 answer `y` to "Use shared memory DB + session files at ../.ai-files-shared/?". The migration then:

- creates `<parent>/.ai-files-shared/` next to the checkout,
- rewrites `MCP_MEMORY_SQLITE_PATH` from `.ai-files/memory.db` to `../.ai-files-shared/memory.db` in every config still on the default path (custom paths are reported, never touched),
- copies the repo's `memory.db` into the shared folder **only when none exists there yet** — a shared DB from another clone is kept as is (merge memories manually with `ai-files mcp memory-import` when needed),
- merges `.ai-files/sessions/` into `<parent>/.ai-files-shared/sessions/` without overriding existing shared session files, then replaces the directory with a relative symlink — every clone under the same parent records its workouts in one shared history,
- re-pins `aifiles.memory-db-path` to the shared path so later setup runs stay quiet.

Nothing is overridden: existing shared files always win, and answering `n` at the prompt leaves the repo fully per-repo. Run the same command in each sibling clone to adopt the shared state. Note: a global `MCP_MEMORY_SQLITE_PATH` env var outranks the shared path — unset it in this mode. Re-running is safe: an already-shared repo is detected and skipped.

### ai-files doctor — drift detection between .ai-files/ and .ai-files-shared/

Repos can drift half-into-both layouts: session remains + a memory db accumulating in a misplaced `.ai-files-shared/` *inside* the repo root while `.ai-files/` stays bare, configs pointing at a dead (often empty parent-level) shared path. `bin/ai-files-doctor [ROOT]` reports each anomaly with its resolution and recognizes the two legit layouts (clean per-repo; shared mode with the sessions symlink) as clean:

- misplaced `.ai-files-shared/` inside the repo root,
- configured `MCP_MEMORY_SQLITE_PATH` that doesn't resolve to an existing db (incl. stale duplicate config shapes `memory-path` can't see),
- empty parent-level `.ai-files-shared/` orphan,
- session files living outside `.ai-files/sessions/` in a shared dir the repo is wired to.

`--fix` applies the resolution — **absorb** (default; fold everything into `.ai-files/`, repoint all configs via `ai-files mcp memory-path`, archive the misplaced dir as `.ai-files-shared.bak-<ts>`, remove an empty parent orphan) or **promote** (chosen automatically when the parent shared dir is already in use by sibling clones; fold everything *up* into `../.ai-files-shared/`, symlink `.ai-files/sessions`). `-y` for non-interactive runs, `--dry-run` to preview, `--absorb`/`--promote` to override the recommendation. Exit code 0 = clean, 1 = anomalies.

Helpers used by the fix (fine to run by hand):

```bash
bin/ai-files-session-merge <master-dir> <import-dir> [--dry-run]  # merge sessions/, newer mtime wins
bin/ai-files-memory-merge  <master-dir> <import-dir> [--dry-run] [--keep-roles]
# hash-dedup memory merge + session copy; seeds master/memory.db from a snapshot
# when the master has no db yet; --keep-roles never swaps destination roles
```

### ai-files version

Show version information for the ai-files project. The version is derived from git tags, branch names, or commit hashes.

**Usage:**
```bash
ai-files version
```

**Version Detection Logic:**
1. If on a git tag, returns the tag name
2. If not on a tag, returns `branch-commit_hash` format
3. In detached HEAD state, returns `detached-commit_hash`
4. If not in a git repository, returns `unknown`

**Examples:**

```bash
ai-files version
# Output: v1.2.3 (if on tag)
# Output: main-abc1234 (if on branch)
# Output: detached-abc1234 (if detached HEAD)
# Output: unknown (if not in git repo)
```

### Tests

The MCP tooling ships with an integration suite covering the three-config
parallel writes, built-in server registration (`repo-memory`, `ssh-manager`),
drift repair (`sync`), removal confirmation, pre-flight JSON validation, and
the nested-checkout shared-memory migration:

```bash
bash tests/run-tests.sh     # needs bash, git, jq; sqlite3 optional
```

Every other CLI utility ships its own suite: `test-config.sh` (unattended
setup modes), `test-marketplace.sh` (dispatcher routing, install flows via a
fake `claude` CLI, `marketplace.json` generation), and one suite per skills
tool — `test-skills-add.sh`, `test-skills-install.sh`, `test-skills-remove.sh`,
`test-skills-lock.sh`, `test-skills-explore.sh`, `test-skills-sync.sh`,
`test-skill-enable.sh`, `test-skill-disable.sh` — plus
`test-agents-cli.sh` (agent enable/disable/add/remove, opt-in default),
`test-skills-interop-vercel.sh`, which validates the lock against the native
vercel-labs `skills` CLI via `npx` (skips gracefully when offline),
`test-mcp-wrapper-setup.sh` covers the `setup` action of the MCP wrapper
boilerplate (`mcp-servers/examples/mcp-server-wrapper.example`:
`.ai-files`-aware self-registration via `ai-files mcp add`, copy-paste
snippets otherwise), and
`test-update.sh` covers
the `ai-files update` sync/link subcommands (protection rules, default-skill
linking, legacy `.specify` migration).

Fixtures run in a self-cleaning temp workspace outside the checkout. All three
suites execute on every push to `master` and on pull requests via
`.github/workflows/tests.yml`, together with `shellcheck` over the modified
scripts.

## Commands

AI Files provides a comprehensive set of commands for managing development sessions, code reviews, memory operations, and more. These commands help streamline your workflow and maintain context across development sessions.

### pr-review

Conducts a comprehensive code review of a specific Pull Request using git worktree isolation and Pragmatic Quality framework. This command creates an isolated worktree environment for reviewing PRs without contaminating your main working directory, then analyzes changes, checks project guidelines, and generates a structured review report with critical issues, important suggestions, and positive observations. The review is automatically posted as a comment on the GitHub PR after your approval.

### resolve-merge-conflicts

Resolves merge conflicts after a git merge operation by analyzing conflicting files and helping you decide between keeping your changes, keeping their changes, or creating a careful combination of both. The command searches for all conflict markers, presents each conflict with context, and when you're confident about the resolution, edits the file to remove conflict markers and saves the desired final state without staging the resolved files.

### workout.start

Starts a new development session by creating a session file in `.ai-files/sessions/` with format `YYYY-MM-DD-HHMM-SESSION_SUBJECT.md` and tracking the active session in `.ai-files/sessions/.current-session`. The session file includes session name, timestamp, overview section, and workout goals section (asking you for goals if not clear), then confirms the session has started and reminds you of available update and end commands.

### workout.update

Updates the current development session by appending a timestamped entry with your notes or a summary of recent activities, including git status summary showing files added/modified/deleted and current branch, plus todo list status showing completed/in-progress/pending tasks. The update captures any issues encountered, solutions implemented, and code changes made, keeping the session comprehensive for future reference while remaining concise.

### workout.end

Ends the current development session by creating a comprehensive summary including session duration, git summary with total files changed and list of all changed files, number of commits made, and final git status, plus todo summary showing total tasks completed/remaining and lists of completed and incomplete tasks. The summary also includes key accomplishments, all features implemented, problems encountered and solutions, breaking changes or important findings, dependencies added/removed, configuration changes, deployment steps taken, lessons learned, what wasn't completed, and tips for future developers, then empties the `.current-session` file.

### workout.current

Shows the current session status by checking if `.ai-files/sessions/.current-session` exists, and if no active session is found, informs you and suggests starting one. If an active session exists, it displays the session name and filename, calculates and shows duration since start, shows the last few updates, displays current workout goals/tasks, and reminds you of available commands, keeping the output concise and informative.

### workout.list

Lists all development sessions by checking if `.ai-files/sessions/` directory exists, then listing all `.md` files (excluding hidden files and `.current-session`) and for each session file showing the filename, extracting and displaying the session title, showing the date/time, and displaying the first few lines of overview if available. The results are sorted by most recent first, and if `.ai-files/sessions/.current-goal` exists, it highlights which session is currently active, presenting everything in a clean, readable format.

### workout.help

Shows help for the session management system, displaying available commands including `/workout.start [name]` to start a new session with optional name, `/workout.update [notes]` to add notes to current session, `/workout.end` to end session with comprehensive summary, `/workout.list` to list all session files, `/workout.current` to show current session status, and `/workout.help` to show this help. It also explains how sessions work (markdown files in `.ai-files/sessions/` with `YYYY-MM-DD-HHMM-name.md` format, only one session active at a time, tracking progress, issues, solutions, and learnings), provides best practices (start session when beginning significant work, update regularly with important changes or findings, end with thorough summary for future reference, review past sessions before starting similar work), and shows an example workflow.

### mcp-memory-server

A suite of commands for managing the MCP Memory Service, providing comprehensive memory storage, retrieval, and management capabilities for maintaining context across development sessions.

#### memory-context

Captures current conversation and project context as a memory that can be recalled later, perfect for preserving important session insights, decisions, and progress summaries. The command analyzes the current conversation to extract key insights, decisions, and progress made, captures current project state including working directory and git repository status, recent file changes and commits, and current branch and development context, then creates a concise summary of the session including main topics discussed, decisions made or problems solved, action items or next steps identified, and code changes or configurations applied, with automatic smart tagging based on session content and project context including machine hostname as a source identifier.

#### memory-health

Checks the health and status of your MCP Memory Service, providing detailed diagnostics and statistics about your memory storage and service connectivity. The command locates your MCP Memory Service using mDNS auto-discovery or configured endpoints, verifies that the service is running and accessible from Claude Code, checks database health, memory statistics, and service performance, provides insights about your stored memories, database size, and usage patterns, and if issues are found, provides specific recommendations for resolution with common issues checked including service not running, port conflicts, database corruption, permission issues, and model loading, plus auto-fix capabilities including restart service, clear cache, repair database, and update configuration.

#### memory-ingest-dir

Batch ingests all supported documents from a directory into the MCP Memory Service database, scanning the directory for supported file types (PDF, TXT, MD, JSON), applying filtering based on file extensions and max files limit, validating that the service is running and accessible, then uploading files in batch using the documents API endpoint. All documents are processed with consistent tagging and chunking parameters, files are processed in parallel for efficiency, progress is displayed with file counts and chunk statistics, each document gets processed independently so failures in one don't stop others, and large directories may take time so consider using `--max-files` for testing.

#### memory-ingest

Ingests a single document file into the MCP Memory Service database, validating that the file exists and checking if it's a supported format (PDF, TXT, MD, JSON), determining the service endpoint (trying localhost:8080, then 8443), then uploading the document using the documents API endpoint with your specified parameters and monitoring progress. The document will be automatically parsed and chunked for optimal retrieval, each chunk becomes a separate memory entry with semantic embeddings, progress will be displayed during ingestion, and failed chunks will be reported but won't stop the overall process.

#### memory-recall

Retrieves memories from your MCP Memory Service using natural language time expressions and contextual queries, excelling at finding past conversations, decisions, and notes based on when they occurred. The command parses natural language time queries like "yesterday", "last week", "two months ago", "last Tuesday", "this morning", "last summer", or "before the database migration", considers current project context to find relevant memories related to your current work, automatically filters results to show most relevant memories first considering temporal relevance to your query, project and directory context matching, and semantic similarity to current work, then formats retrieved memories with clear context about when they were created and why they're relevant.

#### memory-search

Searches through your stored memories using tags, content keywords, and semantic similarity, perfect for finding specific information across all your stored memories regardless of when they were created. The command performs tag-based search supporting both exact and partial tag matching, content search using semantic search across memory content using the same embedding model used for storage, supports complex searches combining tags, content, and metadata filters, ranks results by relevance considering both semantic similarity and tag match strength, and highlights how found memories relate to your current project and session.

#### memory-store

Stores information in your MCP Memory Service with proper context and tagging, capturing current session context and storing it as a persistent memory that can be recalled later. The command analyzes the current working directory, recent files, and conversation context to understand what you're working on, takes the provided information or current session summary and prepares it for storage, automatically generates relevant tags based on machine hostname (source identifier), current project directory name, programming languages detected, file types and patterns, and any explicit tags you provide, then includes useful metadata like machine hostname for source tracking, timestamp and session context, project path and git repository info, and file associations and dependencies, using a hybrid remote-first approach with local fallback for reliability.

#### session-start

Displays session memory context by running the session-start memory awareness hook manually to show relevant memories, project context, and git analysis, specifically designed as a Windows workaround for SessionStart hook bug (#160). On Windows, SessionStart hooks cause Claude Code to hang indefinitely, so this slash command provides the same functionality but can be triggered manually when you start a new session, working on all platforms (Windows, macOS, Linux), and is recommended to use at the start of each coding session, when switching projects or contexts, after compacting conversations to refresh memory context, or when you need to see what memories are available.

## rtk (Rust Token Killer)

[rtk](https://github.com/rtk-ai/rtk) is a CLI proxy that filters and compresses command output before it reaches your LLM, cutting token usage 60–90% on common operations (`git`, `ls`, `cat`, `grep`, test runners, build/lint, etc.). It is **not** an MCP server — it integrates with each agent through its own hook/plugin/rules mechanism, installed by `rtk init`.

The Makefile provides one-command setup. rtk must be on your `PATH` first:

```bash
# (this repo) install the rtk binary to ~/ai-files/bin
make install-rtk
# (any project) official installer → ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh
```

### Enable rtk per agent

rtk's scope is agent-dependent (enforced by rtk itself):

| Agent | Command | Scope |
|-------|---------|-------|
| Claude Code | `make rtk-enable-claude` | global PreToolUse hook (patches `~/.claude`) |
| OpenCode | `make rtk-enable-opencode` | global plugin (global-only in rtk) |
| Kilo Code | `make rtk-enable-kilocode` | project rules at `.kilocode/rules/rtk-rules.md` |
| zcode | `make rtk-enable-zcode` | not supported by rtk (informational) |

Enable all supported agents at once:

```bash
make rtk-enable          # global/automatic mode for every agent (Claude hook + OpenCode plugin + Kilo rules)
make rtk-enable-local    # project-local mode (Claude CLAUDE.md instructions + Kilo rules; OpenCode has none)
```

After enabling, **restart your agent**. Verify with `rtk init --show` and test with `git status` — it is transparently rewritten to `rtk git status`.

> **Note:** only Bash tool calls are auto-rewritten. Built-in tools (`Read`, `Grep`, `Glob`) bypass the hook — use shell commands or explicit `rtk read` / `rtk grep` / `rtk find` for filtered output there.

### Disable / uninstall

```bash
make rtk-disable         # global disable (removes the Claude hook + RTK.md + settings.json entry)
make rtk-disable-local   # local disable: strips the <!-- rtk-instructions --> block from CLAUDE.md,
                         #   and removes .rtk/ + .kilocode/rules/rtk-rules.md
```

`rtk-disable-local` removes artifacts by hand because rtk itself refuses local uninstall — `rtk init --uninstall` only works with `--global`.

### Using rtk directly

You can always invoke rtk explicitly for compact output, regardless of hooks:

```bash
rtk git status           # compact status
rtk git diff             # condensed diff
rtk read file.py         # smart file read
rtk grep "pattern" .     # grouped search results
rtk test                 # generic test wrapper (failures only)
rtk gain                 # token-savings stats
```

Per-project TOML filters live in `.rtk/filters.toml` (created by local enablement). See the [rtk guide](https://www.rtk-ai.app/guide) for the full command reference.

## graphify

[graphify](https://github.com/Graphify-Labs/graphify) maps a project (code, docs, PDFs, images, video) into a **knowledge graph** you query instead of grepping. Code is parsed locally with tree-sitter (no LLM, nothing leaves your machine); the `/graphify` skill is registered per agent by `graphify install --platform <p>`. The PyPI package is `graphifyy` (double-y); the CLI command is `graphify`.

The Makefile provides one-command setup. graphify must be on your `PATH` first:

```bash
# (this repo) install the graphify CLI + extras
make install-graphify
# (any project) official installer → ~/.local/bin
uv tool install graphifyy        # or: pipx install graphifyy
```

### Enable graphify per agent

graphify copies the `/graphify` skill into each platform's config dir:

| Agent | Command | Scope |
|-------|---------|-------|
| Claude Code | `make graphify-enable-claude` | global skill (`~/.claude/skills/graphify`) |
| OpenCode | `make graphify-enable-opencode` | global skill + project plugin (`.opencode/`) |
| Kilo Code | `make graphify-enable-kilocode` | global skill + `/graphify` command (kilo config dir) |
| zcode | `make graphify-enable-zcode` | not supported by graphify (informational) |

Enable all supported agents at once (user/global scope), or into the current repo (project scope):

```bash
make graphify-enable          # global: install the skill for Claude + OpenCode + Kilo
make graphify-enable-local    # project-local: write the skill into this repo (--project)
```

After enabling, **restart your agent**, then run `/graphify .` in a project to build the graph. Query it with `graphify query "..."`, `graphify path A B`, or `graphify explain X`.

### Local Ollama as the LLM backend

graphify's semantic pass (docs/papers/images; code is local AST) can run on a local Ollama instead of a paid API:

```bash
make configure-graphify-ollama    # register provider "ollama-local" → http://localhost:11434/v1
```

- Model is auto-picked from the models installed in your Ollama (override: `GRAPHIFY_OLLAMA_MODEL=…`, host: `GRAPHIFY_OLLAMA_HOST=…`). An already-registered provider is respected — re-register with `GRAPHIFY_OLLAMA_FORCE=1`.
- graphify deliberately never lets local shadow a paid key (its F-029 rule). To make `ollama-local` the auto-detected default, export `OLLAMA_API_KEY` (any non-empty value; Ollama ignores auth) in your shell profile — auto-detect picks it whenever no paid API key is set.
- Model naming: on the ollama registry `glm-5.3` / `glm-5.3-flash` / `glm-5.2` exist **only as `:cloud` tags** (no local weights); `glm-4.7-flash` is the newest GLM Flash that actually pulls and runs locally — hence the setup preset.

### Per-repo backend: the `ai-files-graphify` wrapper

> Not to be confused with the `ai-files-graphify` **marketplace plugin** (the `/graphify` skill) — this is the `bin/ai-files-graphify` script.

`ai-files setup` (step 4) stores the graphify backend per repo in git config; the wrapper pre-applies it so you never type `--backend`/`--model`:

| git config key | written when | effect |
|---|---|---|
| `aifiles.graphify-backend` | backend selected in setup | injected as `--backend` |
| `aifiles.graphify-model` | `ollama-local` selected in setup | injected as `--model` |

```bash
bin/ai-files-graphify extract .                 # backend+model from git config
bin/ai-files-graphify extract . --force         # force full reindex (skip caches)
GRAPHIFY_FORCE=1 bin/ai-files-graphify extract . # same via env
bin/ai-files-graphify query "how does auth work?"  # non-LLM subcommand: plain passthrough
bin/ai-files-graphify extract . --backend gemini   # explicit flags override the config
GRAPHIFY_BIN=echo bin/ai-files-graphify extract .  # debug: print the assembled command
```

Injection applies only to the LLM subcommands (`extract`, `label`, `cluster-only`) and only for flags you did not pass yourself; everything else is forwarded verbatim. For `ollama`/`ollama-local` the wrapper also exports `OLLAMA_API_KEY` (required by graphify's custom providers, ignored by local Ollama). Outside a git repo, or with nothing configured, it is a plain `graphify` passthrough.

### Disable / uninstall

```bash
make graphify-disable         # remove the graphify skill from ALL detected platforms
make graphify-disable-purge   # same, and also delete graphify-out/
```

graphify's `uninstall` is all-platforms (this version has no per-platform or project-only uninstall), so `graphify-disable` removes every detected install at once.

### Using graphify directly

```bash
/graphify .                    # build the graph for the current folder (in your agent)
graphify query "how does auth reach the db?"
graphify path "UserService" "DatabasePool"
graphify explain "RateLimiter"
graphify update .              # re-extract changed files (no LLM)
graphify hook install          # auto-rebuild the graph on every git commit
```

The graph lives in `graphify-out/` (`graph.html`, `GRAPH_REPORT.md`, `graph.json`) and is meant to be committed so the team shares one map. See the [graphify README](https://github.com/Graphify-Labs/graphify/blob/v8/README.md) for the full reference.

## Specification toolkits

### BMAD Method CLI

A command-line tool for applying the BMAD (Behavior, Model, Action, Data) method to structure and guide software development.

#### Installation

##### Global Installation
```bash
npm install -g bmad-method
```

##### Local Installation
```bash
npx bmad-method install
```

##### Usage
```bash
bmad-method <command>
```

##### Commands

| Command | Description |
| --- | --- |
| `init` | Initialize a new project with the BMAD method |
| `generate` | Generate a new component based on the BMAD method |
| `lint` | Lint a component based on the BMAD method |

### Speckit

Spec Kit enables **Spec-Driven Development**—a methodology where executable specifications drive the creation of working software. It integrates with AI coding agents to guide development through structured prompts and workflows.

#### Installation

Using `pipx` (Recommended)

Ensure you have Python 3.11+ and `pipx` installed, then run:

```bash
pipx install --python "$(pyenv which python)" "git+https://github.com/github/spec-kit.git#egg=specify-cli"
```

Alternative: Using uv (from official docs)

```sh
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git
```

#### Usage

Check system requirements:
```sh
specify check
```

Initialize a new project:
```sh
specify init my-project
```

Features

| Command               | Description                     |
|-----------------------|---------------------------------|
| /speckit.constitution | Define project principles       |
| /speckit.specify      | Describe what to build          |
| /speckit.plan         | Choose your tech stack          |
| /speckit.tasks        | Generate implementation tasks   |
| /speckit.implement    | Auto-generate code              |

Works with AI agents: Claude, Copilot, Cursor, Gemini, Qwen, Windsurf, and more.


### OpenSpec

OpenSpec is a specification framework that enables AI-assisted, contract-first development. It helps teams define, validate, and implement APIs and system behaviors using structured, human-readable specs.

#### Installation

Global Installation

```bash
npm install -g @fission-ai/openspec@latest
```

Local Installation
```bash
npx @fission-ai/openspec@latest install
```

#### Usage

Common workflows include:

- Generating client/server stubs from OpenAPI or custom spec formats
- Validating spec consistency
- Integrating with AI development agents for spec-driven coding

```bash
openspec <command>
```

Commands
| Command | Description |
| --- | --- |
| `init` | Initialize a new project with the OpenSpec method |
| `generate` | Generate a new component based on the OpenSpec method |
| `lint` | Lint a component based on the OpenSpec method |




## MCP servers

```json
  {
    "mcpServers": {
      "memory": {
        "command": "npx",
        "args": ["-y", "@modelcontextprotocol/server-memory"]
      },
      "playwright": {
        "command": "npx",
        "args": ["-y", "@playwright/mcp@latest"]
      },
      "ssh": {
        "command": "npx",
        "args": ["-y", "@iflow-mcp/ssh-mcp-server"]
      },
      "browsermcp": {
        "command": "npx",
        "args": ["-y", "@anthropic/mcp-server-browserbase@latest"],
        "env": {
          "BROWSERBASE_API_KEY": "<YOUR_BROWSERBASE_API_KEY>",
          "BROWSERBASE_PROJECT_ID": "<YOUR_BROWSERBASE_PROJECT_ID>"
        }
      },
      "atlassian": {
        "command": "npx",
        "args": ["-y", "@anthropic/mcp-server-atlassian@latest"],
        "env": {
          "ATLASSIAN_CLIENT_ID": "<YOUR_ATLASSIAN_CLIENT_ID>",
          "ATLASSIAN_CLIENT_SECRET": "<YOUR_ATLASSIAN_CLIENT_SECRET>",
          "ATLASSIAN_CALLBACK_PORT": "48923"
        }
      },
      "slack": {
        "command": "npx",
        "args": ["-y", "@anthropic/mcp-server-slack@latest"],
        "env": {
          "SLACK_BOT_TOKEN": "<YOUR_SLACK_BOT_TOKEN>",
          "SLACK_TEAM_ID": "<YOUR_SLACK_TEAM_ID>"
        }
      },
      "circleci": {
        "command": "npx",
        "args": ["-y", "@anthropic/mcp-server-circleci@latest"],
        "env": {
          "CIRCLECI_TOKEN": "<YOUR_CIRCLECI_TOKEN>",
          "CIRCLECI_BASE_URL": "https://circleci.com"
        }
      }
    }
  }
```

  Де взяти credentials:

  | Сервіс      | Де отримати                                                            |
  |-------------|------------------------------------------------------------------------|
  | Browserbase | https://browserbase.com → Dashboard → API Keys                         |
  | Atlassian   | https://developer.atlassian.com/console/myapps/ → Create OAuth 2.0 app |
  | Slack       | https://api.slack.com/apps → Create App → OAuth & Permissions          |
  | CircleCI    | https://app.circleci.com → User Settings → Personal API Tokens         |


## mcp-memory-server organization


```
project/
├── .claude/
│   ├── settings.json        ← MCP HERE (only here)
│   └── settings.local.json  ← permissions/statusLine HERE
├── .ai-files/
│   └── memory.db
```

install mcp-memory-server to claude

```sh
claude mcp add repo-memory --scope project --env MCP_MEMORY_SQLITE_PATH=.ai-files/memory.db --env MCP_MEMORY_STORAGE_BACKEND=sqlite_vec --env PYTHONUNBUFFERED=1 -- memory server
```

which corresponds to `.mcp.json`:

```json
{
  "mcpServers": {
    "memory": {
      "command": "memory",
      "args": [
        "server"
      ],
      "env": {
        "MCP_MEMORY_SQLITE_PATH": ".ai-files/memory.db",
        "MCP_MEMORY_STORAGE_BACKEND": "sqlite_vec",
        "PYTHONUNBUFFERED": "1"
      }
    }
  }
}
```

to see dashboard, option also would be
```
{
  "mcpServers": {
    "repo-memory": {
      "transport": "streamablehttp",
      "url": "http://your-server:8000/mcp",
      "headers": {
        "Authorization": "Bearer your-secure-api-key"
      }
    }
  }
}
```

```sh
# Generate a secure API key
export MCP_API_KEY=$(openssl rand -hex 32)

# Configure HTTPS (recommended for production)
export MCP_HTTPS_ENABLED=true
export MCP_SSL_CERT_FILE=/path/to/cert.pem
export MCP_SSL_KEY_FILE=/path/to/key.pem
```

https://github.com/doobidoo/mcp-memory-service/blob/main/docs/integration/multi-client.md

## 3rd party work and ideas used

### claude sessions
  - https://github.com/iannuttall/claude-sessions/
  - see video https://www.youtube.com/watch?v=higAxJk_zig

## Dist

The `dist/` folder contains the distribution files that will be copied to your code repository. This directory serves as a centralized source for AI Files project configuration, commands, skills, rules, prompts, and plugins that are distributed across different AI development tools.

### Directory Structure

The `dist/` directory organizes files into logical subdirectories aligned with the target platforms:

- **`.ai-files/`** - Main AI Files distribution directory
  - `commands/` - Custom commands for session management and memory operations
  - `prompts/` - Prompts and instruction templates
  - `rules/` - Rules for different modes (architect, code, debug)
  - `skills/` - Claude Code skills and templates
  - `plugins/` - Plugin files for various tools
- **Root level files** - `AGENTS.md` and `CLAUDE.md` for agent configuration

### Target Platforms

The distribution is designed to work with multiple AI development platforms:

- **`.kilo/`** - Kilocode configuration and workflows
  - `workflows/` - Kilocode workflow definitions
  - `skills/` - Kilocode skills (shared with Claude)
- **`.claude/`** - Claude Code configuration
  - `commands/` - Claude Code commands (linked from .ai-files/commands/)

### Symlink Strategy

The build process uses symlinks to maintain flexibility and avoid duplication:

- **Shared resources**: The `skills/` directory is symlinked to both `.kilo/skills/` and `.claude/skills/` to ensure skills are available to both platforms
- **Platform-specific configs**: Each platform (`.kilo/`, `.claude/`) gets its own symlink to the `dist/` directory
- **Single source of truth**: The AI Files repository maintains its own `dist/` directory, which is then symlinked by each platform to their respective configuration directories

### Build Process

The Makefile orchestrates the distribution build through several targets:

- **`make build`** - Prepares the `dist/` directory by creating necessary subdirectories and copying source files
- **`make prepare-dist`** - Copies and organizes all source files into the `dist/` directory structure
- **`make relink-from-dist`** - Creates symlinks from `dist/` to platform-specific directories (`.kilo/`, `.claude/`)
- **`make prepare-claude`** - Sets up Claude Code specific commands by linking from `.ai-files/commands/`
- **`make publish-spec-kit`** - Downloads and integrates Spec Kit templates for all platforms
- **`make publish-memory-bank`** - Publishes memory bank instructions to all agent directories

### Installation

To install the AI Files distribution to your code repository:

```bash
# Build the distribution
make build

# Link to your platform (choose one)
make relink-from-dist  # For Kilocode
# OR
make link-claude        # For Claude Code
```

This setup ensures that each AI development tool has access to the appropriate configuration files, commands, and resources while maintaining a clean separation between the AI Files repository and the platform-specific configurations.


