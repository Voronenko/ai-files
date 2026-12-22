#!/usr/bin/env python3
"""Dummy stdio MCP server for the wrapper boilerplate
(mcp-servers/examples/mcp-server-wrapper.example).

Requires the official python SDK: pip install mcp
(mcp 2.x renamed FastMCP to MCPServer — pin "mcp<2" only for old v1 code.)

Used as the wrapped tool in the ai-files MCP wrapper boilerplate so the
example is runnable end-to-end: register it with `<wrapper> setup`, launch
it from an agent client, call the `echo` tool.
"""

from mcp.server.mcpserver import MCPServer

mcp = MCPServer("dummy")


@mcp.tool()
def echo(text: str) -> str:
    """Echo the input text back."""
    return text


if __name__ == "__main__":
    mcp.run()  # stdio transport
