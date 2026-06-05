#!/usr/bin/env bash
# codex-bootstrap.sh — ensure the Codex CLI is installed AND authenticated.
#
# This is the "auto-reconnect" mechanism. It is idempotent and BOUNDED: at most
# one restore + one re-check per invocation, no internal retry loops. Run it
# before every codex invocation; a TTL guard skips redundant work.
#
# It NEVER triggers the interactive browser OAuth flow — that is a human-only
# path. Bootstrap only does: status-check -> env login -> restore -> NEEDS_LOGIN.
#
# Exit codes (see lib/common.sh): 0 ready | 2 needs install | 3 needs login.
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

: "${C2C_BOOTSTRAP_TTL:=300}"   # seconds; skip re-bootstrap if recently OK
: "${C2C_AUTO_INSTALL:=0}"      # 1 = allow `npm i -g @openai/codex`
: "${C2C_FORCE_BOOTSTRAP:=0}"   # 1 = ignore the TTL guard

# Return 0 if a successful bootstrap happened within the TTL window.
fresh_enough() {
  [ "$C2C_FORCE_BOOTSTRAP" = "1" ] && return 1
  [ -f "$C2C_BOOTSTRAP_MARKER" ] || return 1
  local last now age
  last="$(cat "$C2C_BOOTSTRAP_MARKER" 2>/dev/null || printf '0')"
  case "$last" in (*[!0-9]*|"") return 1 ;; esac
  now="$(date +%s)"
  age=$(( now - last ))
  [ "$age" -ge 0 ] && [ "$age" -lt "$C2C_BOOTSTRAP_TTL" ]
}

mark_fresh() {
  c2c_ensure_state_dir
  date +%s > "$C2C_BOOTSTRAP_MARKER" 2>/dev/null || true
}

ensure_installed() {
  if c2c_codex_installed; then return "$C2C_OK"; fi
  c2c_warn "codex CLI not found on PATH"
  if [ "$C2C_AUTO_INSTALL" = "1" ]; then
    if ! c2c_have npm; then
      c2c_err "npm not found — install Node.js, then: npm i -g @openai/codex"
      return "$C2C_NEEDS_INSTALL"
    fi
    c2c_log "installing @openai/codex globally (C2C_AUTO_INSTALL=1)"
    npm install -g @openai/codex >&2 || { c2c_err "npm install failed"; return "$C2C_NEEDS_INSTALL"; }
  else
    c2c_err "NEEDS_INSTALL: run 'npm i -g @openai/codex' (or 'brew install codex'), or set C2C_AUTO_INSTALL=1"
    return "$C2C_NEEDS_INSTALL"
  fi
  c2c_codex_installed || { c2c_err "codex still not on PATH after install"; return "$C2C_NEEDS_INSTALL"; }
  return "$C2C_OK"
}

# Bounded reconnect: status -> env login -> restore -> NEEDS_LOGIN.
ensure_authenticated() {
  if c2c_logged_in; then
    c2c_log "codex: already authenticated"
    c2c_backup_auth_quiet     # keep the backup current for next time
    return "$C2C_OK"
  fi

  c2c_warn "codex: not logged in — attempting non-interactive reconnect"

  # (1) environment-based non-interactive login (API key / access token)
  if "$SCRIPT_DIR/codex-auth.sh" login-nonint >/dev/null 2>&1 && c2c_logged_in; then
    c2c_log "codex: reconnected via env credentials"
    c2c_backup_auth_quiet
    return "$C2C_OK"
  fi

  # (2) restore from the local backup (file store only) — single attempt
  if c2c_restore_auth && c2c_logged_in; then
    c2c_log "codex: reconnected from local auth backup"
    return "$C2C_OK"
  fi

  # (3) human action required — never auto-open a browser here
  c2c_err "NEEDS_LOGIN: run 'codex login' (in Claude Code: type '! codex login'),"
  c2c_err "             or 'codex login --device-auth' on a headless box,"
  c2c_err "             or export CODEX_API_KEY / OPENAI_API_KEY and re-run."
  return "$C2C_NEEDS_LOGIN"
}

main() {
  if fresh_enough && c2c_codex_installed; then
    # Recently bootstrapped successfully; trust it within the TTL window.
    return "$C2C_OK"
  fi

  c2c_check_version

  ensure_installed   || return $?
  ensure_authenticated || return $?

  mark_fresh
  c2c_log "bootstrap OK"
  return "$C2C_OK"
}

main "$@"
