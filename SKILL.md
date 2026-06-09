---
name: claude-to-codex
description: Delegate coding tasks to the OpenAI Codex CLI (GPT models) as a sub-agent from Claude Code — use for a second opinion, cross-model code review, or running a coding task on a different model. Handles persistent Codex auth and auto-reconnects when login is dropped. Trigger when the user mentions Codex, ChatGPT/GPT for coding, a "second opinion" from another model, cross-checking with OpenAI, or running `codex`.
license: MIT
metadata:
  version: 0.1.1
  verified-against: codex-cli 0.137.0
---

# claude-to-codex

Drive the **OpenAI Codex CLI** as a sub-agent from inside Claude Code. Use it to
get a second opinion from a GPT model, run a cross-model code review, or delegate
a focused coding task — without manually babysitting Codex's auth or sessions.

The skill ships small, hardened shell wrappers. The headline feature is
**transparent auto-reconnect**: every invocation first runs a bounded bootstrap
that confirms Codex is installed and authenticated, silently restoring a saved
session when login was dropped, and asking the human to log in only when there is
genuinely no other way.

> ⚠️ **HIGH RISK note (OAuth):** `codex login` opens a browser and is a
> **human-only** action. The automation here **never** auto-launches it. When
> credentials cannot be restored non-interactively, the skill stops and prints
> the exact command for the user to run.

## When to use

- "Ask Codex / GPT what it thinks about this" → second opinion
- "Cross-check / get a second model to review this diff" → cross-model review
- "Have Codex implement / refactor X" → delegate a coding task
- The user explicitly invokes `codex` or this skill

When NOT to use: pure Claude-only tasks, or when no OpenAI/ChatGPT access exists.

## Quick start

```bash
SK="$HOME/.claude/skills/claude-to-codex/scripts"

# 1) One-time: make sure Codex is authenticated (HUMAN runs this in the prompt)
#    In Claude Code, type:  ! codex login
#    …or set CODEX_API_KEY / OPENAI_API_KEY for fully non-interactive use.

# 2) Delegate a task and capture Codex's answer (stdout = answer only):
"$SK/codex-run.sh" "Review this function for race conditions: $(cat foo.go)"

# 3) Let Codex edit files in a project directory:
"$SK/codex-run.sh" --write -C /path/to/repo "Add unit tests for utils/date.ts"
```

## How Claude should invoke it

`codex-run.sh` is the primary entrypoint. **stdout carries only Codex's final
message** — read it as "the answer". **stderr carries all diagnostics** — read it
only to explain failures. Drive it via the Bash tool:

```bash
# Prompt as argument (short) …
"$SK/codex-run.sh" -m gpt-5-codex "Explain the bug in this stack trace: ..."

# … or piped on stdin (long / contains quotes):
printf '%s' "$LONG_PROMPT" | "$SK/codex-run.sh" --write -C "$REPO"
```

Then surface Codex's stdout to the user as the second model's response. If the
command exits non-zero, read the exit code (below) and stderr, and act on it
(e.g. tell the user to run `codex login`).

### Exit-code contract

| Code | Meaning | What Claude should do |
|------|---------|-----------------------|
| 0 | OK — answer is on stdout | Use / present the answer |
| 2 | NEEDS_INSTALL | Tell user: `npm i -g @openai/codex` (or set `C2C_AUTO_INSTALL=1`) |
| 3 | NEEDS_LOGIN | Tell user to run `! codex login` (or set `CODEX_API_KEY`) |
| 4 | TRANSIENT (network/rate-limit) | Already retried; suggest retrying later |
| 5 | EXEC_TIMEOUT | Task exceeded `--timeout`; narrow it or raise the limit |
| 64 | Usage error (bad flag / invalid value / no prompt) | Fix the invocation |
| 1 | Other/terminal | Read stderr tail; report the real error |

### Key options (verified against codex 0.137.0)

| Option | Effect |
|--------|--------|
| `-m, --model <name>` | Model override (e.g. `gpt-5-codex`) |
| `-C, --cd <dir>` | Working directory Codex operates in |
| `-s, --sandbox <mode>` | `read-only` (default), `workspace-write`, `danger-full-access` |
| `--write` | Shortcut for `--sandbox workspace-write` |
| `--resume <id\|last>` | Continue a previous exec session (`--sandbox`/`--cd` are ignored; the resumed session keeps its original ones) |
| `--timeout <sec>` | Time budget (default 300) |
| `--json-log <file>` | Keep the full JSONL event stream |

Default sandbox is **read-only** (fail-safe): Codex can read and reason but not
modify files unless you pass `--write`. Use `danger-full-access` only when you
fully trust the task.

## Auth & auto-reconnect (the core value)

`codex-bootstrap.sh` runs before every task and is **idempotent + bounded** (at
most one restore + one re-check, no loops; a TTL guard skips redundant work):

1. `codex login status` is the **single source of truth** (works with both
   `auth.json` and OS-keyring credential stores).
2. If not logged in → try non-interactive env login (`CODEX_API_KEY` /
   `OPENAI_API_KEY` / `CODEX_ACCESS_TOKEN`, always via stdin).
3. Else → restore `auth.json` from the `0600`-protected local backup
   (`~/.config/claude-to-codex/`; not encrypted — protected by file permissions).
4. Else → exit `3` and print the human login command. **Never auto-opens a browser.**

Manage auth directly with `codex-auth.sh`: `status | login [--device] |
login-nonint | backup | restore | store | doctor | logout`.

To reconnect automatically at the start of every Claude Code session, install the
optional SessionStart hook (`examples/session-start-hook.json`,
`references/troubleshooting.md`).

## MCP mode (alternative integration)

Codex can also run as an MCP server (`codex mcp-server`) so Claude calls it as a
tool instead of via the wrapper. See `references/mcp-mode.md` and
`examples/mcp-config.json`. Wrappers remain the default because only they can
self-heal auth *before* a server would start.

## Security

- Secrets (`*_API_KEY`, access tokens) are passed to `codex` via **stdin only**,
  never as process arguments (which leak through `ps`).
- `auth.json` and its backup are **never committed** (`.gitignore`) and are
  `chmod 600`; the state dir is `chmod 700`; backups are written atomically.
- Health is inspected with `codex doctor --json` (redacted) — never by `cat`-ing
  `auth.json`.

## Implementation status

| Capability | Status | Evidence |
|------------|--------|----------|
| Install detection + opt-in auto-install | ✅ | `codex-bootstrap.sh: ensure_installed` |
| Bounded, browser-free auto-reconnect | ✅ | `tests/test-scripts.sh` §7 (exit 3 + NEEDS_LOGIN) |
| Persistent auth backup/restore (file store) | ✅ | `common.sh: c2c_backup_auth/c2c_restore_auth` |
| Keyring-store awareness | ✅ | `common.sh: c2c_credentials_store` |
| Non-interactive exec + clean final message | ✅ | `codex-run.sh` (`-o` + stdout discipline) |
| Timeout + transient retry/backoff | ✅ | `codex-run.sh: run_once / classify_and_exit` |
| Resume sessions (no `-s`/`-C`) | ✅ | `tests/test-scripts.sh` §5 |
| MCP server mode | 📄 documented | `references/mcp-mode.md`, `examples/mcp-config.json` |
| SessionStart auto-reconnect hook | 📄 documented | `examples/session-start-hook.json` |
| Live `codex exec` against the API | ⏳ needs user login | requires `codex login` (browser) |

## References

- `references/auth.md` — auth methods, env vars, backup/restore deep dive
- `references/exec-usage.md` — exec flags, resume, review, sandbox modes
- `references/output-parsing.md` — how to consume stdout/stderr/JSONL
- `references/mcp-mode.md` — running Codex as an MCP server
- `references/troubleshooting.md` — common failures + the SessionStart hook
- `AGENTS.md` — project context Codex reads when run with `--cd`
