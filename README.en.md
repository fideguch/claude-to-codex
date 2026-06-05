# claude-to-codex

A Claude Code **skill that drives the OpenAI Codex CLI (GPT models) as a
sub-agent** — for a second opinion, cross-model code review, or delegating a
coding task to a different model. Its headline feature is **persistent auth with
bounded auto-reconnect**: every run silently restores a dropped Codex session
(without ever auto-opening a browser).

> 🇯🇵 日本語 README: [README.md](./README.md)
> 🤖 Verified against Codex CLI 0.137.0

## What it solves

Claude and Codex are complementary coding agents; running both catches what
either misses. But by hand, **auth management is the friction** — sessions drop
and you re-login. This skill removes that:

- **Auto-reconnect** — `codex login status` is the single source of truth;
  bootstrap tries `env login → restore backup → NEEDS_LOGIN`, bounded (no loops),
  and **never auto-launches the browser OAuth flow** (human-only).
- **Persistent auth** — atomic `chmod 600` backup/restore of `auth.json` under
  `~/.config/claude-to-codex/` (gitignored); keyring store detected.
- **Clean I/O contract** — `stdout` = Codex's final answer only; `stderr` = all
  diagnostics. Claude consumes stdout directly.
- **Robust wrapper** — timeouts, bounded transient retries, an exit-code
  contract, and a dry-run mode.

## Quick start

```bash
SK="$HOME/.claude/skills/claude-to-codex/scripts"

# 1) One-time: a human logs in  (in Claude Code:  ! codex login)
#    or set CODEX_API_KEY / OPENAI_API_KEY for full automation.

# 2) Delegate and capture the answer (stdout = answer only):
"$SK/codex-run.sh" "Any deadlock in this mutex code? $(cat mutex.go)"

# 3) Let Codex edit files in a repo:
"$SK/codex-run.sh" --write -C /path/to/repo "Add tests for utils/date.ts"
```

## Exit-code contract

| Code | Meaning | Action |
|------|---------|--------|
| 0 | OK (answer on stdout) | use it |
| 2 | NEEDS_INSTALL | `npm i -g @openai/codex` (or `C2C_AUTO_INSTALL=1`) |
| 3 | NEEDS_LOGIN | `codex login` / set `CODEX_API_KEY` |
| 4 | TRANSIENT | retried already; try later |
| 5 | EXEC_TIMEOUT | raise `--timeout` / split the task |
| 64 | usage error (bad flag / value / no prompt) | fix the invocation |
| 1 | other/terminal | read stderr tail |

## Install

This repo *is* the skill. Place it at `~/.claude/skills/claude-to-codex/`:

```bash
git clone git@github.com:fideguch/claude-to-codex.git \
  ~/.claude/skills/claude-to-codex
```

See [SKILL.md](./SKILL.md) and `references/` for full usage.

## Security

- Secrets via **stdin only** (never CLI args — they leak in `ps`).
- `auth.json` + backups are gitignored, `chmod 600`; health via
  `codex doctor --json` (redacted), never `cat auth.json`.

## License

[MIT](./LICENSE)
