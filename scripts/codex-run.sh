#!/usr/bin/env bash
# codex-run.sh — run a task through the Codex CLI non-interactively and print
# the agent's final message. This is the PRIMARY entrypoint Claude uses to
# delegate to Codex (second opinion / cross-model review / coding task).
#
# Contract:
#   stdout = ONLY Codex's final message (so the caller can use it directly).
#   stderr = ALL diagnostics, logs, and bootstrap chatter.
#   exit   = 0 ok | 2 needs install | 3 needs login | 4 transient | 5 timeout | 1 other.
#
# The prompt may be passed as the final argument or piped on stdin.
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

usage() {
  cat >&2 <<'EOF'
Usage: codex-run.sh [options] "<prompt>"
       printf '%s' "<prompt>" | codex-run.sh [options]

Options:
  -m, --model <name>     Model override (e.g. gpt-5-codex)
  -C, --cd <dir>         Working directory Codex should operate in
  -s, --sandbox <mode>   read-only (default) | workspace-write | danger-full-access
      --write            Shortcut for --sandbox workspace-write
      --resume <id|last> Resume a previous exec session
      --timeout <sec>    Kill codex exec after N seconds (default 300)
      --no-bootstrap     Skip the install/auth bootstrap (assume ready)
      --json-log <file>  Save the full JSONL event stream to <file>
  -h, --help             Show this help

Env:
  C2C_AUTO_INSTALL=1     Allow auto `npm i -g @openai/codex` when missing
  C2C_EXEC_TIMEOUT=<s>   Default timeout (overridden by --timeout)
  C2C_MAX_RETRIES=<n>    Bounded retries on TRANSIENT failures (default 2)
  C2C_EPHEMERAL=1        Run codex exec with --ephemeral (no session persisted)
  C2C_DRY_RUN=1          Print the assembled codex argv to stderr; do not execute
  CODEX_API_KEY / OPENAI_API_KEY / CODEX_ACCESS_TOKEN  used for auto-reconnect
EOF
}

MODEL=""; CD_DIR=""; SANDBOX="read-only"; RESUME=""
TIMEOUT="${C2C_EXEC_TIMEOUT:-300}"; BOOTSTRAP=1; JSON_LOG=""; PROMPT=""

while [ $# -gt 0 ]; do
  case "$1" in
    -m|--model)    MODEL="${2:?--model needs a value}"; shift 2 ;;
    -C|--cd)       CD_DIR="${2:?--cd needs a value}"; shift 2 ;;
    -s|--sandbox)  SANDBOX="${2:?--sandbox needs a value}"; shift 2 ;;
    --write)       SANDBOX="workspace-write"; shift ;;
    --resume)      RESUME="${2:?--resume needs a value}"; shift 2 ;;
    --timeout)     TIMEOUT="${2:?--timeout needs a value}"; shift 2 ;;
    --no-bootstrap) BOOTSTRAP=0; shift ;;
    --json-log)    JSON_LOG="${2:?--json-log needs a value}"; shift 2 ;;
    -h|--help)     usage; exit 0 ;;
    --)            shift; PROMPT="$*"; break ;;
    -*)            c2c_err "unknown option: $1"; usage; exit 64 ;;
    *)             PROMPT="$*"; break ;;
  esac
done

# Prompt from stdin when not supplied as an argument.
if [ -z "$PROMPT" ] && [ ! -t 0 ]; then PROMPT="$(cat)"; fi
if [ -z "$PROMPT" ]; then c2c_err "no prompt provided"; usage; exit 64; fi

case "$SANDBOX" in
  read-only|workspace-write|danger-full-access) ;;
  *) c2c_err "invalid sandbox: $SANDBOX"; exit 64 ;;
esac

case "$TIMEOUT" in
  ''|*[!0-9]*) c2c_err "invalid --timeout: $TIMEOUT (want a positive integer)"; exit 64 ;;
esac

# --- Bootstrap (auto-reconnect). Propagate its exit code verbatim. -----------
# NOTE: capture the code with `cmd || rc=$?`. Using `if ! cmd; then rc=$?` would
# read the exit status of the `!` negation (always 0), silently swallowing a
# bootstrap failure into a successful-looking exit 0.
if [ "$BOOTSTRAP" = "1" ] && [ "${C2C_DRY_RUN:-0}" != "1" ]; then
  rc=0
  "$SCRIPT_DIR/codex-bootstrap.sh" || rc=$?
  if [ "$rc" -ne 0 ]; then
    c2c_err "bootstrap failed (rc=$rc); cannot run codex"
    exit "$rc"
  fi
fi

# --- Assemble the codex argv -------------------------------------------------
# Explicit TMPDIR-based templates behave identically on GNU and BSD/macOS mktemp.
LAST_MSG="$(mktemp "${TMPDIR:-/tmp}/c2c-last.XXXXXX")"
PROMPT_FILE="$(mktemp "${TMPDIR:-/tmp}/c2c-prompt.XXXXXX")"
chmod 600 "$PROMPT_FILE" 2>/dev/null || true
if [ -z "$JSON_LOG" ]; then JSON_LOG="$(mktemp "${TMPDIR:-/tmp}/c2c-log.XXXXXX")"; CLEAN_LOG=1; else CLEAN_LOG=0; fi
# shellcheck disable=SC2317,SC2329  # invoked indirectly via the EXIT trap (SC2317 older / SC2329 newer ShellCheck)
cleanup() { rm -f "$LAST_MSG" "$PROMPT_FILE"; [ "$CLEAN_LOG" = "1" ] && rm -f "$JSON_LOG"; }
trap cleanup EXIT

# Deliver the prompt via a file (not a pipe): avoids SIGPIPE/pipefail misclassi-
# fication if codex exits before draining stdin, and is robust for huge prompts.
printf '%s' "$PROMPT" > "$PROMPT_FILE"

# Assemble argv. Verified against codex 0.137.0:
#   `codex exec` accepts -s/--sandbox and -C/--cd; `codex exec resume` does NOT
#   (a resumed session keeps its original sandbox/cwd). BOTH paths need an
#   explicit `-` positional to read the prompt from stdin — without it, codex
#   0.137.0 prints "No prompt provided via stdin" and exits 1.
codex_cmd=(codex exec)
if [ -n "$RESUME" ]; then
  codex_cmd+=(resume)
  if [ "$RESUME" = "last" ]; then codex_cmd+=(--last); else codex_cmd+=("$RESUME"); fi
  if [ "$SANDBOX" != "read-only" ] || [ -n "$CD_DIR" ]; then
    c2c_warn "resume ignores --sandbox/--cd (resumed session keeps its original settings)"
  fi
  codex_cmd+=(--json -o "$LAST_MSG" --skip-git-repo-check)
  [ -n "$MODEL" ] && codex_cmd+=(-m "$MODEL")
  [ "${C2C_EPHEMERAL:-0}" = "1" ] && codex_cmd+=(--ephemeral)
  codex_cmd+=(-)   # read the follow-up prompt from stdin
else
  codex_cmd+=(--json -o "$LAST_MSG" --skip-git-repo-check -s "$SANDBOX")
  [ -n "$MODEL" ]  && codex_cmd+=(-m "$MODEL")
  [ -n "$CD_DIR" ] && codex_cmd+=(-C "$CD_DIR")
  [ "${C2C_EPHEMERAL:-0}" = "1" ] && codex_cmd+=(--ephemeral)
  codex_cmd+=(-)   # read the prompt from stdin (PROMPT_FILE); required by codex exec
fi

if [ "${C2C_DRY_RUN:-0}" = "1" ]; then
  c2c_log "DRY_RUN argv: ${codex_cmd[*]}"
  c2c_log "DRY_RUN prompt bytes: ${#PROMPT}"
  exit 0
fi

TO="$(c2c_timeout_bin)"
[ -n "$TO" ] || c2c_log "no timeout binary found; using the built-in bash watchdog for --timeout"

# stdout (JSONL events) and stderr (human errors) are merged into one log with a
# SINGLE redirection (`>F 2>&1`). Never `>F 2>>F`: the two FDs keep independent
# offsets and would clobber each other, corrupting transient-error detection.
run_once() {
  : > "$LAST_MSG"
  local rc=0
  if [ -n "$TO" ]; then
    "$TO" "$TIMEOUT" "${codex_cmd[@]}" <"$PROMPT_FILE" >"$JSON_LOG" 2>&1 || rc=$?
  else
    c2c_run_timed "$TIMEOUT" "${codex_cmd[@]}" <"$PROMPT_FILE" >"$JSON_LOG" 2>&1 || rc=$?
  fi
  return "$rc"
}

classify_and_exit() {
  local rc="$1"
  if [ "$rc" -eq 124 ]; then
    c2c_err "codex exec timed out after ${TIMEOUT}s"; exit "$C2C_EXEC_TIMEOUT"
  fi
  tail -n 15 "$JSON_LOG" 2>/dev/null | c2c_redact >&2 || true
  if c2c_is_transient_log "$JSON_LOG"; then
    c2c_err "codex exec failed (transient, rc=$rc)"; exit "$C2C_TRANSIENT"
  fi
  c2c_err "codex exec failed (rc=$rc)"; exit "$C2C_TERMINAL"
}

attempt=0; max="${C2C_MAX_RETRIES:-2}"
while :; do
  rc=0; run_once || rc=$?
  [ "$rc" -eq 0 ] && break
  if [ "$rc" -ne 124 ] && c2c_is_transient_log "$JSON_LOG" && [ "$attempt" -lt "$max" ]; then
    attempt=$((attempt + 1)); backoff=$((attempt * attempt))
    c2c_warn "transient failure (rc=$rc); retry $attempt/$max in ${backoff}s"
    sleep "$backoff"; continue
  fi
  classify_and_exit "$rc"
done

# Success — emit ONLY the final message on stdout.
if [ -s "$LAST_MSG" ]; then
  cat "$LAST_MSG"
else
  c2c_warn "codex produced no final-message file; dumping JSONL tail to stderr"
  tail -n 20 "$JSON_LOG" 2>/dev/null | c2c_redact >&2 || true
fi
exit "$C2C_OK"
