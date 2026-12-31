# HANDOFF: repo-memory registration for OpenCode V2 (Code Mode)

- Date: 2026-12-31
- Found while: starting a workout session in `~/personal/HOMETORIUM/proxmox` — repo-memory MCP showed "connected" in the OpenCode UI but its namespace was absent from Code Mode (`tools["repo-memory"]` -> "Unknown tool namespace").
- Prior art in this repo: commit `0604dc4` "fix(repo-memory) addressed issue when repo-memory is not detectable in recent opencode2 release" (2026-12-29) — it did NOT fix the two causes below; the deployed project still failed the next day.
- Status: **RESOLVED 2026-12-31.** Fixed manually in proxmox same day; later the same day `bin/ai-files-mcp` converters were updated to emit the V2 shape (`mcp.servers.<name>`, no `enabled`, `codemode` only when false, `protocol` carried) with `protocol: "legacy"` on the built-in repo-memory entry, this repo's own `opencode.json` regenerated (so the `ai-files setup` template copies the fixed shape), flat V1 entries migrate in place on the next `add`/`sync`, and `bin/ai-files-doctor` reads the V2 spot. Suites green: run-tests 138/0, mcp-list 6/0, wrapper-setup 19/0, doctor 31/0, session-merge 13/0. Remaining owner follow-up: re-sync the 4 deployed `~/keyfiles/bin/*-mcp-server` wrapper snippets (out of repo) and redeploy/patch already-registered projects (fresh `ai-files mcp sync -y` per repo migrates them).

## Root cause (two stacked causes)

1. **V1-flat registration shape.** `bin/ai-files-mcp` writes OpenCode registration as
   `mcp.<name>` (flat, with `enabled: true`, `codemode: true`). OpenCode V2 requires
   servers under `mcp.servers.<name>` ("V2 does not place server names directly under
   `mcp`"); V1 shape still loads the server (backcompat) but is deprecated, and the
   deployed proxmox config was additionally half-migrated (flat entries + a nested
   `mcp.servers.codegraph`).

2. **Protocol probe stall — the actual killer.** OpenCode V2 probes every local server
   with the 2026-07-28 revision `server/discover` request before falling back to the
   classic `initialize`. MCP Memory Service (`memory server`, v14.1.0, pyenv shim) is a
   classic stdio server that ignores unknown methods, so the probe stalls until the
   startup timeout. Measured: **97.5 s handshake** (opencode.log `http.span=97519`)
   while the server itself answers legacy `initialize` in **1.8 s** (verified by piping
   a raw JSON-RPC initialize into `memory server`).

   OpenCode waits at most 2 seconds per server before a request proceeds without its
   tools ("Later requests can use them once they're ready") — and a session created in
   that window never gets the namespace: the Code Mode catalog is snapshotted per
   session, and `/reload` reconnects servers but does NOT refresh an existing session's
   catalog. The UI showing "connected" (and `opencode mcp list` ✓) masked the whole
   problem.

## How it was addressed (in the consuming project, proxmox/opencode.json)

- Restructured to V2: `mcp.servers.{repo-memory, graphify, ssh-manager, codegraph}`.
- Dropped `enabled: true` (V2 reads `disabled`; `enabled` is ignored) and redundant
  `codemode: true` (V2 default is `true`; `codemode: false` kept for codegraph to keep
  it as a direct tool).
- Added **`"protocol": "legacy"`** to `mcp.servers.repo-memory` — skips the
  `server/discover` probe. Result: reconnect in ~4 s (was 97.5 s).
- Verified: a fresh child session (subagent) sees `tools["repo-memory"]` with all 12
  tools and can call them; repo-memory permission rules evaluate. The pre-fix session
  still lacks the namespace (catalog snapshot) — bridged by storing memories through a
  child session.

Evidence: `~/.local/share/opencode/log/opencode.log` —
`12:15:32.815 mcp connected server=repo-memory tools=12 http.span=97519` (before) vs
`12:49:10.200 ... http.span=2114904`-family entries where repo-memory lands within ~4 s
of config save (after, with `protocol: "legacy"`).

## What needs fixing here (owner actions)

1. **`bin/ai-files-mcp` converters (`convert_to_opencode` / sync)**: emit V2 shape —
   `mcp.servers.<name>`, `command` array, `environment`, no `enabled` field (only
   `disabled` when needed), `codemode` only when non-default. The header comment in
   `bin/ai-files-mcp` still documents the old flat form and must be updated too.
2. **Carry `protocol` from the primary `.mcp.json`** (e.g. `"protocol": "legacy"` on
   the repo-memory entry) into the opencode secondary; set it for repo-memory. Any
   classic stdio server predating the 2026-07-28 MCP revision should get `legacy` to
   skip the probe stall.
3. **Regenerate this repo's own `opencode.json`** with the new converter shape (the
   checked-in one is still V1-flat) and re-sync/patch deployed projects. The proxmox
   repo's `opencode.json` (fixed 2026-12-31, uncommitted) can serve as the reference
   diff.
4. **Normalize the permission entry**: `permission."repo-memory_*": "allow"` inside the
   V1-style `permission` object is not the V2 form; V2 expects a `permissions` array of
   `{action, resource, effect}` (e.g. `{action: "repo-memory_*", resource: "*", effect:
   "allow"}`). Rules were still evaluated in practice, but the template should speak V2.
5. **Do not enable `pool: true` for repo-memory**: `MCP_MEMORY_SQLITE_PATH` is relative
   (`.ai-files/memory.db`, per-project DB). A pooled/shared local connection requires a
   fixed `cwd`; pooling with the relative path would mix projects' memory DBs.
6. **Document the operational model** for whoever debugs this next: session-created-
   during-connect = namespace missing for that session's whole life; `/reload` does not
   rebuild an existing session's catalog; fresh sessions/child sessions are fine; even
   with `legacy`, the ~4 s connect exceeds the 2 s per-request wait, so the very first
   request of a brand-new session can still start without repo-memory tools (subsequent
   requests get them). `mcp.timeout.{startup,catalog,execution}` knobs exist if that
   ever needs tuning.
7. `.mcp.json`'s `codemode: true` is only consumed by the converters — Claude Code
   itself ignores it; OpenCode reads only `opencode.json`. Keep it as converter input,
   but don't treat it as fixing OpenCode behavior.
