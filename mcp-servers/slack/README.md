# slack — MCP wrapper example (Slack workspace)

[MCP](https://modelcontextprotocol.io) wrapper around
**[slack-mcp-server](https://github.com/korotovsky/slack-mcp-server)**
(by korotovsky) — a Model Context Protocol server for Slack workspaces
supporting Stdio/SSE/HTTP transports, DMs and Group DMs, smart history
fetch (by date or count), message search, reactions and more. Runs in
**stealth mode** (browser session tokens, no bot install, no workspace
permissions) or OAuth mode (`xoxp`/`xoxb` tokens).

The wrapper provides the necessary environment (tokens loaded from the
[pass](https://www.passwordstore.org/) password store, nvm-based node
setup) and execs the real server — secrets never appear in agent config
files. Derived from a real per-org wrapper (`dcny-slack-mcp-server`), with
all org-specific values replaced by placeholders.

## Install the binary

Per the upstream README (Installation section):

```bash
# npm global install (what the wrapper expects)
npm install -g slack-mcp-server
```

Requires node ≥ 18. If you use [nvm](https://github.com/nvm-sh/nvm), install
inside your default node version and adjust `DEFAULT_NODEJS_BIN` in the
wrapper to match (e.g. `~/.nvm/versions/node/v22.14.0/bin`). A Docker image
is also available upstream for containerized setups.

## Token acquisition (stealth mode — xoxc/xoxd)

1. **`xoxc` token** — log in to your Slack workspace in a browser, open DevTools
   console and run:

   ```js
   JSON.parse(localStorage.localConfig_v2).teams[
     document.location.pathname.match(/^\/client\/([A-Z0-9]+)/)[1]
   ].token
   ```

2. **`xoxd` token** — in the same DevTools, switch to the *Application* tab,
   select *Cookies*, find the cookie named `d` (just the letter d) and copy
   its Value.

3. Store both in the password store (paths are placeholders — edit the
   wrapper):

   ```bash
   pass insert psst/your-org/slack/xoxc_token
   pass insert psst/your-org/slack/xoxd_token
   ```

OAuth alternative: use `SLACK_MCP_XOXP_TOKEN` (user) or `SLACK_MCP_XOXB_TOKEN`
(bot, no search) instead of the xoxc/xoxd pair — see upstream docs.

## Safety notes (from upstream)

Read-only tools are registered by default; write tools are **disabled**
unless enabled via env vars in the wrapper:

| Variable | Enables |
|---|---|
| `SLACK_MCP_ADD_MESSAGE_TOOL` | `conversations_add_message` (optionally restricted to channel IDs) |
| `SLACK_MCP_REACTION_TOOL` | `reactions_add` / `reactions_remove` |
| `SLACK_MCP_MARK_TOOL` | `conversations_mark` |

## Use

```bash
./slack-mcp-server          # run the stdio MCP server
./slack-mcp-server setup    # self-register in the current repo (see ../examples/)
```

`setup` registers the wrapper as a stdio server named `slack` in
`.mcp.json` + `opencode.json` + `zcode.json` when the repo has an
`.ai-files` folder; without it, copy-paste snippets are printed.

Multiple workspaces: copy the file per org, e.g.
`company-slack-mcp-server` — the registered server name derives from the
file name (`company-slack`).
