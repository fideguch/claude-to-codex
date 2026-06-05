# Authentication & auto-reconnect

Verified against **codex-cli 0.137.0**.

## Methods (in the order bootstrap prefers them)

| Method | Command | Interactive? | Best for |
|--------|---------|--------------|----------|
| ChatGPT OAuth | `codex login` | Yes (browser) | Day-to-day human use |
| Device code | `codex login --device-auth` | Yes (URL+code) | Headless / remote boxes |
| API key | `printenv OPENAI_API_KEY \| codex login --with-api-key` | No | CI, full automation |
| Access token | `printenv CODEX_ACCESS_TOKEN \| codex login --with-access-token` | No | Enterprise non-interactive |

`codex login status` → exit `0` when logged in, `1` otherwise. This exit code is
the **single source of truth** for auth state in this skill (it is correct for
both file-based and OS-keyring credential stores).

## Where credentials live

- `$CODEX_HOME/auth.json` (default `~/.codex/auth.json`) for the **file** store.
- The OS keyring for the **keyring** store.
- Choose via `config.toml`: `cli_auth_credentials_store = "file" | "keyring" | "auto"`.

Treat `auth.json` like a password: never commit, paste, or share it. This skill
gitignores it and backs it up with `chmod 600`.

## Environment variables this skill reads

| Var | Purpose |
|-----|---------|
| `CODEX_API_KEY` / `OPENAI_API_KEY` | Non-interactive API-key login during reconnect |
| `CODEX_ACCESS_TOKEN` | Non-interactive access-token login during reconnect |
| `CODEX_HOME` | Codex state dir (default `~/.codex`) |
| `C2C_STATE_DIR` | Backup/state dir (default `~/.config/claude-to-codex`) |
| `C2C_AUTO_INSTALL=1` | Allow `npm i -g @openai/codex` when codex is missing |
| `C2C_BOOTSTRAP_TTL` | Seconds to trust a recent successful bootstrap (default 300) |
| `C2C_FORCE_BOOTSTRAP=1` | Ignore the TTL guard and re-check now |

## How auto-reconnect works

`codex-bootstrap.sh` (run before every task) is **bounded** — at most one restore
+ one re-check, no loops:

1. `codex login status` == 0 → done (and refresh the on-disk backup).
2. Else try env-based non-interactive login (key/token via stdin).
3. Else restore `auth.json` from the local backup (file store only) and re-check.
4. Else exit `3` (NEEDS_LOGIN) with the exact human command. **Never** opens a
   browser automatically.

## Backup / restore

```bash
scripts/codex-auth.sh backup    # snapshot auth.json -> ~/.config/claude-to-codex/
scripts/codex-auth.sh restore   # put the snapshot back
scripts/codex-auth.sh store     # prints file | keyring | auto
scripts/codex-auth.sh doctor --json   # redacted health report
```

For the **keyring** store there is no file to copy: backup/restore are no-ops and
bootstrap falls through to env-login or NEEDS_LOGIN.
