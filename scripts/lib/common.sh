#!/usr/bin/env bash
# common.sh — shared helpers for claude-to-codex.
#
# Sourced by the entrypoint scripts. Defines functions + constants only; it does
# NOT enable `set -e` so that sourcing cannot change the caller's shell options.
# Each entrypoint sets its own strict mode and umask.
#
# Hardened per Plan Quality Gate review:
#   - `codex login status` exit code is the SINGLE source of truth (keyring-safe).
#   - Secrets only ever travel via stdin; backups are atomic + 0600.
#   - Stdout is reserved for Codex output; ALL diagnostics go to stderr.

# These constants/paths are consumed by the scripts that source this library,
# so ShellCheck cannot see their use when analysing this file in isolation.
# shellcheck disable=SC2034

# --- Exit-code contract (shared across scripts) ------------------------------
readonly C2C_OK=0            # logged in / ready
readonly C2C_TERMINAL=1      # unknown or terminal failure
readonly C2C_NEEDS_INSTALL=2 # codex CLI not installed
readonly C2C_NEEDS_LOGIN=3   # not authenticated, human action required
readonly C2C_TRANSIENT=4     # network / rate-limit — caller may retry
readonly C2C_EXEC_TIMEOUT=5  # codex exec exceeded its time budget

# Pin the codex version this skill was verified against; warn on major drift.
readonly C2C_KNOWN_GOOD_CODEX="0.137.0"

# --- Paths (all overridable via env) -----------------------------------------
: "${CODEX_HOME:=$HOME/.codex}"
: "${C2C_STATE_DIR:=$HOME/.config/claude-to-codex}"
export CODEX_HOME

C2C_AUTH_FILE="$CODEX_HOME/auth.json"
C2C_CONFIG_FILE="$CODEX_HOME/config.toml"
C2C_BACKUP_FILE="$C2C_STATE_DIR/auth.backup.json"
C2C_BOOTSTRAP_MARKER="$C2C_STATE_DIR/.last-bootstrap"

# --- Logging — always to stderr so stdout stays clean for Codex output --------
c2c_log()  { printf '[c2c] %s\n' "$*" >&2; }
c2c_warn() { printf '[c2c][warn] %s\n' "$*" >&2; }
c2c_err()  { printf '[c2c][error] %s\n' "$*" >&2; }

# --- Capability checks --------------------------------------------------------
c2c_have() { command -v "$1" >/dev/null 2>&1; }

c2c_codex_installed() { c2c_have codex; }

c2c_require_codex() {
  c2c_codex_installed || {
    c2c_err "codex CLI not installed (run: npm i -g @openai/codex)"
    return "$C2C_NEEDS_INSTALL"
  }
}

# Single source of truth for auth state. `codex login status` exits 0 when
# logged in regardless of whether creds live in auth.json or the OS keyring.
c2c_logged_in() { codex login status >/dev/null 2>&1; }

# Credential store as configured in config.toml: file | keyring | auto.
# Defaults to "file" (codex default) when unset/unreadable.
c2c_credentials_store() {
  local store="file"
  if [ -f "$C2C_CONFIG_FILE" ]; then
    local line
    line="$(grep -E '^[[:space:]]*cli_auth_credentials_store[[:space:]]*=' "$C2C_CONFIG_FILE" 2>/dev/null | tail -1)"
    case "$line" in
      *keyring*) store="keyring" ;;
      *auto*)    store="auto" ;;
      *file*)    store="file" ;;
    esac
  fi
  printf '%s' "$store"
}

# --- State dir + credential backup (atomic, 0600) ----------------------------
c2c_ensure_state_dir() {
  ( umask 077; mkdir -p "$C2C_STATE_DIR" 2>/dev/null ) || true
  chmod 700 "$C2C_STATE_DIR" 2>/dev/null || true
}

# Back up auth.json if it exists AND the store is file-based. No-op for keyring
# (there is no file to copy — restoring a stale file would corrupt state).
# Returns 0 on success, non-zero when nothing was backed up.
c2c_backup_auth() {
  case "$(c2c_credentials_store)" in
    keyring) return 1 ;;  # nothing on disk to back up
  esac
  [ -f "$C2C_AUTH_FILE" ] || return 1
  c2c_ensure_state_dir
  local tmp="$C2C_BACKUP_FILE.tmp.$$"
  ( umask 077; cp "$C2C_AUTH_FILE" "$tmp" ) 2>/dev/null || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$C2C_BACKUP_FILE" 2>/dev/null || { rm -f "$tmp"; return 1; }
  chmod 600 "$C2C_BACKUP_FILE" 2>/dev/null || true
  return 0
}

# Opportunistic backup; never fails the caller.
c2c_backup_auth_quiet() { c2c_backup_auth >/dev/null 2>&1 || true; }

# Restore auth.json from the local backup. Only meaningful for file-based stores.
# Returns 0 on success, non-zero when no backup / keyring store.
c2c_restore_auth() {
  case "$(c2c_credentials_store)" in
    keyring) return 1 ;;
  esac
  [ -f "$C2C_BACKUP_FILE" ] || return 1
  ( umask 077; mkdir -p "$CODEX_HOME" ) 2>/dev/null || true
  local tmp="$C2C_AUTH_FILE.tmp.$$"
  ( umask 077; cp "$C2C_BACKUP_FILE" "$tmp" ) 2>/dev/null || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$C2C_AUTH_FILE" 2>/dev/null || { rm -f "$tmp"; return 1; }
  chmod 600 "$C2C_AUTH_FILE" 2>/dev/null || true
  return 0
}

# --- Version drift warning ----------------------------------------------------
c2c_codex_version() { codex --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1; }

c2c_check_version() {
  c2c_codex_installed || return 0
  local cur major_cur major_good
  cur="$(c2c_codex_version)"
  [ -n "$cur" ] || return 0
  major_cur="${cur%%.*}"
  major_good="${C2C_KNOWN_GOOD_CODEX%%.*}"
  if [ "$major_cur" != "$major_good" ]; then
    c2c_warn "codex $cur differs in MAJOR version from tested $C2C_KNOWN_GOOD_CODEX — verify flags with 'codex exec --help'"
  fi
  return 0
}

# --- Portable timeout: echo a usable binary name, or empty if none -----------
# macOS ships neither `timeout` nor `gtimeout` by default (coreutils provides
# `gtimeout`). Callers must tolerate an empty result.
c2c_timeout_bin() {
  if c2c_have timeout; then printf 'timeout'
  elif c2c_have gtimeout; then printf 'gtimeout'
  else printf ''
  fi
}

# --- Pure-bash timeout (fallback when timeout/gtimeout are absent) ------------
# macOS ships neither binary by default, so the wrapper's --timeout would be a
# silent no-op without this. Runs "$@" with a watchdog; returns 124 on timeout
# (matching GNU `timeout`), otherwise the command's own exit code. Callers MUST
# invoke it as `c2c_run_timed N cmd... || rc=$?` so a non-zero return is caught.
c2c_run_timed() {
  local secs="$1"; shift
  local flag; flag="$(mktemp "${TMPDIR:-/tmp}/c2c-to.XXXXXX")"
  # `<&0` is REQUIRED: in a non-interactive script (job control off), bash
  # redirects a backgrounded job's stdin to /dev/null. Without this, a prompt
  # piped via `c2c_run_timed ... <"$PROMPT_FILE"` never reaches the command.
  "$@" <&0 &
  local cmd_pid=$!
  (
    waited=0
    while kill -0 "$cmd_pid" 2>/dev/null; do
      sleep 1
      waited=$((waited + 1))
      [ "$waited" -ge "$secs" ] || continue
      echo timeout > "$flag"   # non-empty marker: `[ -s "$flag" ]` => timed out
      kill -TERM "$cmd_pid" 2>/dev/null || true
      sleep 2
      kill -KILL "$cmd_pid" 2>/dev/null || true
      break
    done
  ) &
  local watch_pid=$!
  local rc=0
  wait "$cmd_pid" 2>/dev/null || rc=$?
  kill "$watch_pid" 2>/dev/null || true
  wait "$watch_pid" 2>/dev/null || true
  [ -s "$flag" ] && rc=124
  rm -f "$flag"
  return "$rc"
}

# --- Secret redaction (defence in depth for diagnostic tails) ----------------
# Mask common credential shapes before echoing a log tail to stderr. Portable
# (no GNU-only `I` flag).
c2c_redact() {
  sed -E \
    -e 's/sk-[A-Za-z0-9_-]{8,}/sk-***REDACTED***/g' \
    -e 's/(eyJ[A-Za-z0-9_-]{6,})\.[A-Za-z0-9._-]+/***REDACTED-JWT***/g' \
    -e 's/(("?(access_token|refresh_token|id_token|api_key|apikey|client_secret|secret|password)"?[[:space:]]*[:=][[:space:]]*"?))[^",}[:space:]]+/\1***REDACTED***/g' \
    -e 's/([Bb]earer[[:space:]]+)[A-Za-z0-9._-]+/\1***REDACTED***/g'
}

# --- Transient-failure classification ----------------------------------------
# Inspect a codex stderr/JSONL log for retryable error signatures.
c2c_is_transient_log() {
  local f="$1"
  [ -f "$f" ] || return 1
  grep -qiE '(rate.?limit|429|50[0-9] |timed? ?out|temporar|ECONN|ETIMEDOUT|connection reset|network error|service unavailable)' "$f"
}
