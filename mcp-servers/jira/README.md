# jira — MCP wrapper example (Atlassian / Jira + Confluence)

[MCP](https://modelcontextprotocol.io) wrapper around
**[mcp-atlassian](https://github.com/sooperset/mcp-atlassian)** (by sooperset) —
a Model Context Protocol server for Atlassian products with **98 tools**
(`jira_search`, `jira_get_issue`, `jira_create_issue`, `confluence_search`,
`confluence_get_page`, …) supporting both **Cloud** and **Server/Data Center**
deployments (Jira v8.14+, Confluence v6.0+).

The wrapper provides the necessary environment (Atlassian URLs/username +
API tokens loaded from the [pass](https://www.passwordstore.org/) password
store) and execs the real server — secrets never appear in agent config
files. Derived from a real per-org wrapper (`puls-jira-mcp-server`), with
all org-specific values replaced by placeholders.

## Install the binary

Per the upstream README (Installation section: uvx, Docker, pip, from source):

```bash
# preferred: pipx (isolated CLI install, used by the wrapper's fallback)
pipx install mcp-atlassian

# alternative: uv
uv tool install mcp-atlassian        # then run via `uvx mcp-atlassian`

# alternative: docker (no pip tooling)
# see upstream README "Running from Docker"
```

## Get credentials

1. Create an API token at <https://id.atlassian.com/manage-profile/security/api-tokens>.
2. For **Server/Data Center** deployments use a Personal Access Token instead
   (`JIRA_PERSONAL_TOKEN` env var — see upstream Authentication docs).

## Configure the wrapper

Edit the placeholders in `jira-mcp-server`:

| Placeholder | Meaning |
|---|---|
| `https://your-org.atlassian.net` | Your Atlassian Cloud site |
| `you@your-org.com` | Your Atlassian account |
| `psst/your-org/jira/api_token` | pass entry holding the API token |

Create the pass entry (pass entry may hold both JIRA and Confluence tokens
when they are the same):

```bash
pass insert psst/your-org/jira/api_token
```

Environment variables exported by the wrapper (see upstream docs for the
full list): `JIRA_URL`, `JIRA_USERNAME`, `JIRA_API_TOKEN`,
`CONFLUENCE_URL`, `CONFLUENCE_USERNAME`, `CONFLUENCE_API_TOKEN`.

## Use

```bash
./jira-mcp-server          # run the stdio MCP server
./jira-mcp-server setup    # self-register in the current repo (see ../examples/)
```

`setup` registers the wrapper as a stdio server named `jira` in
`.mcp.json` + `opencode.json` + `zcode.json` when the repo has an
`.ai-files` folder; without it, copy-paste snippets are printed.

Multiple organizations: copy the file per org, e.g.
`company2-jira-mcp-server` — the registered server name derives from the
file name (`company2-jira`).
