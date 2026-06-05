# Troubleshooting

## Symptom → fix

| Symptom | Exit | Fix |
|---------|------|-----|
| `NEEDS_INSTALL` / `codex: command not found` | 2 | `npm i -g @openai/codex` (or `brew install codex`); or `C2C_AUTO_INSTALL=1` |
| `NEEDS_LOGIN` / `Not logged in` | 3 | `codex login` (browser) — in Claude Code type `! codex login`; or `codex login --device-auth`; or set `CODEX_API_KEY` |
| Hangs forever | — | `--timeout` (default 300s) always applies: it uses `timeout`/`gtimeout` when present, else a built-in bash watchdog. `brew install coreutils` gives the more precise `gtimeout` |
| `EXEC_TIMEOUT` | 5 | Raise `--timeout`, narrow the task, or split it |
| Transient/rate-limit even after retries | 4 | Wait and retry; check your OpenAI plan limits |
| `codex` installed but not found by the skill | 2 | PATH issue (nvm/volta/nodebrew) — ensure the npm global bin is on PATH for non-login shells |
| Reconnect "works" but next run logs out again | — | You may be on the **keyring** store with no env key; set `CODEX_API_KEY`, or log in interactively once |

## Quick diagnostics

```bash
scripts/codex-auth.sh status        # exit 0 logged in / 3 not
scripts/codex-auth.sh store         # file | keyring | auto
scripts/codex-auth.sh doctor --json # redacted health report
C2C_DRY_RUN=1 scripts/codex-run.sh "x"   # print assembled argv, no execution
bash tests/test-scripts.sh          # full self-check
```

## Optional: reconnect at the start of every Claude Code session

Add a `SessionStart` hook (see `examples/session-start-hook.json`) so Codex is
re-checked/reconnected automatically when a session begins. It runs
`codex-bootstrap.sh`, which is non-blocking for the browser flow — if it cannot
reconnect non-interactively it simply logs `NEEDS_LOGIN` to stderr and exits;
it never pops a browser during session start.

Merge the example into `~/.claude/settings.json` under the `hooks` key (use the
`/update-config` skill, or edit by hand). Adjust the absolute path to the script.
