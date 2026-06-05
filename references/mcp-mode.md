# MCP mode — running Codex as a server

Codex can run as an MCP server over stdio so an MCP client (Claude Code, the
Agents SDK, etc.) calls it as a tool instead of via the shell wrapper.

> Verified against codex 0.137.0: the subcommand is **`codex mcp-server`**
> ("Start Codex as an MCP server (stdio)"). Note `codex mcp` is a *different*
> command — it manages external MCP servers that Codex itself connects to.

## When to prefer MCP mode vs the wrapper

| | Wrapper (`codex-run.sh`) | MCP (`codex mcp-server`) |
|---|---|---|
| Self-heals auth before use | ✅ bootstrap runs first | ❌ server assumes auth already valid |
| One-shot delegation | ✅ simple | ⚠️ heavier |
| Long multi-turn sub-conversation | ⚠️ via `--resume` | ✅ native (`codex` + `codex-reply` tools) |
| Setup | none | edit `.mcp.json` |

The wrapper is the default precisely because only it can reconnect auth *before*
a server would otherwise fail to start. Use MCP mode when you want Codex as a
persistent, multi-turn tool and you keep it logged in.

## Register it

See `examples/mcp-config.json`. Add to your project `.mcp.json` (or Claude Code
MCP settings):

```json
{
  "mcpServers": {
    "codex": { "command": "codex", "args": ["mcp-server"] }
  }
}
```

Run `scripts/codex-auth.sh status` first — if it is not `0`, log in before
starting any client that spawns the server.

## Security

The stdio channel is trusted: any process that can write to the server's stdin
can issue arbitrary Codex commands. Keep it behind the MCP client; never expose
it over an unauthenticated network transport.
