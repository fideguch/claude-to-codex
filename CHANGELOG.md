# Changelog

All notable changes to **claude-to-codex** are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/); versions use SemVer.

## [0.1.1] — 2026-06-10

Bug fixes for prompt delivery on macOS (no `timeout`/`gtimeout` binary present,
so the built-in bash watchdog path is exercised). Verified end-to-end against
**codex-cli 0.137.0**.

### Fixed
- `scripts/codex-run.sh` — the non-resume branch assembled `codex exec` argv
  without the trailing `-` positional, so codex did not read the prompt from
  stdin and exited with "No prompt provided via stdin". The `-` is now appended
  in both branches.
- `scripts/lib/common.sh` (`c2c_run_timed`) — backgrounding the command with
  `"$@" &` in a non-interactive script rewires its stdin to `/dev/null`, dropping
  the piped prompt. Now uses `"$@" <&0 &` to inherit the caller's stdin.

## [0.1.0] — 2026-06-05

Initial release. Verified against **codex-cli 0.137.0**.

### Added
- `scripts/codex-bootstrap.sh` — idempotent, bounded auto-reconnect (status →
  env login → restore → NEEDS_LOGIN). Never auto-launches the browser OAuth flow.
- `scripts/codex-auth.sh` — `status | login [--device] | login-nonint | backup |
  restore | store | doctor | logout`, with keyring-store awareness.
- `scripts/codex-run.sh` — non-interactive `codex exec` wrapper. Clean final
  message on stdout, all diagnostics on stderr, bounded transient retry, timeout
  wrapping, dry-run mode, and session resume.
- `scripts/lib/common.sh` — shared helpers + the exit-code contract.
- Exit-code contract: `0` ok, `2` needs install, `3` needs login, `4` transient,
  `5` timeout, `1` other.
- Docs: `SKILL.md`, `README.md` (日本語), `README.en.md`, `AGENTS.md`,
  `references/` (auth, exec-usage, output-parsing, mcp-mode, troubleshooting),
  `examples/` (MCP config, SessionStart hook, second-opinion, code-review).
- `tests/test-scripts.sh` — 15 assertions (shellcheck, stdout/stderr discipline,
  DRY_RUN argv, resume constraints, logged-out reconnect). CI workflow runs them.

### Security
- Secrets passed to `codex` via **stdin only** (never as process args).
- `auth.json` + backups are gitignored, `chmod 600`; state dir `chmod 700`;
  backups written atomically.
