#!/usr/bin/env bash
# codex-auth.sh — manage Codex CLI authentication for claude-to-codex.
#
# Subcommands: status | login [--device] | login-nonint | backup | restore
#              | store | doctor | logout
#
# Security: API keys / access tokens are ONLY ever passed to codex via stdin,
# never as process arguments (which leak through `ps`). All diagnostics go to
# stderr; stdout is reserved for machine-readable answers (e.g. `store`).
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

usage() {
  cat >&2 <<'EOF'
Usage: codex-auth.sh <command> [options]

Commands:
  status          Show login status (exit 0 logged in, 3 not logged in, 2 no codex)
  login           Interactive ChatGPT OAuth login (opens a browser — HUMAN ONLY)
  login --device  Device-code login for headless machines (HUMAN ONLY)
  login-nonint    Non-interactive login from env (stdin): CODEX_API_KEY /
                  OPENAI_API_KEY (API key) or CODEX_ACCESS_TOKEN (access token)
  backup          Copy auth.json to the secure local backup (file store only)
  restore         Restore auth.json from the secure local backup (file store only)
  store           Print the configured credential store (file|keyring|auto)
  doctor          Run `codex doctor` (use --json for a redacted machine report)
  logout          Remove stored credentials

Env:
  CODEX_HOME            Codex state dir (default ~/.codex)
  C2C_STATE_DIR         Backup/state dir (default ~/.config/claude-to-codex)
EOF
}

cmd_status() {
  c2c_require_codex || return $?
  if codex login status >&2; then
    return "$C2C_OK"
  fi
  return "$C2C_NEEDS_LOGIN"
}

# Interactive logins are HUMAN-ONLY paths. bootstrap never calls these.
cmd_login() {
  c2c_require_codex || return $?
  if [ "${1:-}" = "--device" ]; then
    c2c_log "starting device-code login (follow the printed URL/code)"
    codex login --device-auth
  else
    c2c_log "starting browser OAuth login"
    codex login
  fi
  c2c_backup_auth_quiet
}

# Non-interactive login from environment. Keys go via stdin only.
cmd_login_nonint() {
  c2c_require_codex || return $?
  local key="${CODEX_API_KEY:-${OPENAI_API_KEY:-}}"
  if [ -n "$key" ]; then
    c2c_log "logging in with API key from env (stdin)"
    printf '%s' "$key" | codex login --with-api-key
    c2c_backup_auth_quiet
    return "$C2C_OK"
  fi
  if [ -n "${CODEX_ACCESS_TOKEN:-}" ]; then
    c2c_log "logging in with access token from env (stdin)"
    printf '%s' "$CODEX_ACCESS_TOKEN" | codex login --with-access-token
    c2c_backup_auth_quiet
    return "$C2C_OK"
  fi
  c2c_warn "no CODEX_API_KEY / OPENAI_API_KEY / CODEX_ACCESS_TOKEN in environment"
  return "$C2C_NEEDS_LOGIN"
}

cmd_backup() {
  if c2c_backup_auth; then
    c2c_log "auth backed up -> $C2C_BACKUP_FILE"
    return "$C2C_OK"
  fi
  case "$(c2c_credentials_store)" in
    keyring) c2c_warn "credential store is 'keyring' — nothing on disk to back up" ;;
    *)       c2c_warn "no auth.json at $C2C_AUTH_FILE to back up" ;;
  esac
  return "$C2C_TERMINAL"
}

cmd_restore() {
  if c2c_restore_auth; then
    c2c_log "auth restored from $C2C_BACKUP_FILE"
    return "$C2C_OK"
  fi
  case "$(c2c_credentials_store)" in
    keyring) c2c_warn "credential store is 'keyring' — cannot restore a file backup" ;;
    *)       c2c_warn "no backup at $C2C_BACKUP_FILE" ;;
  esac
  return "$C2C_TERMINAL"
}

cmd_store() { c2c_credentials_store; printf '\n'; }

cmd_doctor() {
  c2c_require_codex || return $?
  codex doctor "$@"
}

cmd_logout() {
  c2c_require_codex || return $?
  codex logout
}

main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    status)        cmd_status ;;
    login)         cmd_login "$@" ;;
    login-nonint)  cmd_login_nonint ;;
    backup)        cmd_backup ;;
    restore)       cmd_restore ;;
    store)         cmd_store ;;
    doctor)        cmd_doctor "$@" ;;
    logout)        cmd_logout ;;
    -h|--help|help|"") usage; [ -n "$cmd" ] ;;
    *) c2c_err "unknown command: $cmd"; usage; return 64 ;;
  esac
}

main "$@"
