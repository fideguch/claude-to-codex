# AGENTS.md — context for Codex

Codex reads the nearest `AGENTS.md` (from its working directory, set via `--cd`)
the way Claude Code reads `CLAUDE.md`. When you delegate a task to Codex through
this skill, ship an `AGENTS.md` in the target repo so the delegated run inherits
your guardrails. This file is the skill repo's own minimal example.

## Repository

`claude-to-codex` — a Claude Code skill that drives the OpenAI Codex CLI as a
sub-agent, with persistent auth and bounded auto-reconnect. Pure POSIX-ish Bash;
no build step.

## Conventions

- Shell only. Target Bash 3.2+ (macOS default). Keep `shellcheck -x` clean.
- `set -euo pipefail` + `umask 077` in every entrypoint; `common.sh` defines
  functions/constants and must not enable `set -e`.
- **stdout is sacred**: only a command's real result goes there. All logs,
  warnings, and diagnostics go to **stderr** (`c2c_log` / `c2c_warn` / `c2c_err`).
- Secrets travel via **stdin only** — never as CLI arguments.
- Honor the exit-code contract in `scripts/lib/common.sh`.

## Checks before declaring done

```bash
shellcheck -x scripts/*.sh scripts/lib/*.sh
bash tests/test-scripts.sh
```

Both must be green. Do not weaken a test to make it pass.
