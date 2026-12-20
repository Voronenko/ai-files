# oh-my-opencode (slim) configuration

Custom configuration for the [oh-my-opencode-slim](https://github.com/alvinunreal/oh-my-opencode-slim)
plugin (OMO) on top of the [opencode](https://opencode.ai) CLI. Deployed to
`~/.config/opencode/` by `make config-opencode`.

## Layout

```
oh-my-opencode/
├── oh-my-opencode-slim.jsonc        # user config: presets + custom agents (deployed as ...slim.jsonc)
├── oh-my-opencode-slim/             # user-level prompt overrides (deployed as ~/.config/opencode/oh-my-opencode-slim/)
│   ├── code-reviewer.md             #   replacement prompt for custom agent `code-reviewer`
│   └── github-workflow-builder.md   #   replacement prompt for custom agent `github-workflow-builder`
├── project/                         # rendered INTO managed repos via .ai-files/dotopencode/
│   └── oh-my-opencode-slim/
│       └── orchestrator_append.md   #   "delegation only" discipline appended to the orchestrator prompt
└── README.md
```

Deployment targets differ:
- `oh-my-opencode-slim.jsonc` + `oh-my-opencode-slim/` → machine-global, symlinked into
  `~/.config/opencode/` by `make config-opencode`. Never rendered into repos.
- `project/` → copied to `dist/.ai-files/dotopencode/` by `make prepare-dist`. Client repos
  provision it **local first**: `ai-files update files` copies it into the client's own
  `.ai-files/dotopencode/oh-my-opencode-slim/`, and `.opencode/oh-my-opencode-slim` becomes a
  relative symlink into that client-local copy — links resolve inside the client repo,
  never back into the ai-files repo. `ai-files update link-opencode` (setup step 3) links any
  remaining entries and skips ones already reachable through the dir symlink. Project files
  win over user-level ones (OMO resolves nearest-first) — per-repo tweaks stay possible by
  replacing the symlink with a local file.

Note the `-slim` suffix everywhere: this machine runs the **slim fork**, whose config
file/dir names are `oh-my-opencode-slim.jsonc` / `oh-my-opencode-slim/` (the full
oh-my-opencode plugin uses `oh-my-opencode.*`).

## How custom subagents work

OMO custom subagents are **JSON entries** under root `"agents"` — not separate definition
files. Unknown safe names become specialist subagents; the builtins are
`orchestrator`, `explorer`, `oracle`, `designer`, `fixer`, `observer`, `council`,
`councillor` (`librarian` is a reserved alias of `explorer`).

```jsonc
"agents": {
  "code-reviewer": {
    "inheritModelFrom": "session",              // or "model": "provider/model"
    "description": "When the orchestrator should delegate here.",
    "permission": { "*": "deny", "read": "allow", "glob": "allow", "grep": "allow" },
    "color": "orange"
  }
}
```

Rules and tips (from `docs/configuration.md` in the reference repo; requires the
plugin **≥ 3.x** — 2.2.20 silently ignored custom `agents` entries):

- Name must match `^[a-z][a-z0-9_-]*$`, must not collide with a builtin, and must not
  start with `councillor-` (reserved for council seats).
- `model` is required unless `inheritModelFrom` is `"session"` or `"orchestrator"`;
  agents missing a model are silently skipped at startup.
- There is no per-agent tool list — restrict tools via `permission`
  (`"*": "deny"` + per-tool `"allow"` for read-only specialists).
- Long prompts go in `oh-my-opencode-slim/<agent>.md` (replacement) or
  `<agent>_append.md`; precedence: inline `prompt` > prompt file > agent default.
- Other fields: `variant`, `temperature`, `options`, `skills`/`skills_add`/`skills_remove`,
  `mcps`, `displayName`, `color`.
- Root `agents` apply **on top of any preset** (precedence: ancestor preset < preset <
  root `agents` < native `opencode.json` agents), so custom agents work with every preset.

## Per-project overrides

Beyond the shared `project/` files, any repo can override locally via
`.opencode/oh-my-opencode-slim.jsonc` (nearest ancestor wins; objects merge, arrays
replace) and `.opencode/oh-my-opencode-slim/<agent>.md` / `<agent>_append.md`.
Do not commit machine-global copies of the user config into project `.opencode/`
dirs — `prepare-dist` strips the warehouse for exactly that reason.

## Deployment

```
make config-opencode   # symlinks ~/.config/opencode/oh-my-opencode-slim.{jsonc,} and ...slim/ here
```

The old `oh-my-opencode-slim.json` in `~/keyfiles/dotopencode/` is stale and no longer
managed from there; this repo is the source of truth.

## Reference

Local clone of the plugin source: `~/tmp/external-repos/oh-my-opencode-slim`
(`docs/configuration.md` → "Custom agents", `oh-my-opencode-slim.schema.json`).
