#!/usr/bin/env bash
# test-scripts.sh — verification suite for claude-to-codex.
#
# Runs everywhere (CI included). Assertions that need the codex CLI are skipped
# gracefully when codex is absent, so the suite is green in a clean CI runner
# yet exercises the real reconnect path on a developer machine.
# shellcheck disable=SC1091  # lib/common.sh is sourced dynamically in subshells
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="$ROOT/scripts"
PASS=0; FAIL=0; SKIP=0

ok()   { printf '  \033[32mPASS\033[0m %s\n' "$1"; PASS=$((PASS + 1)); }
no()   { printf '  \033[31mFAIL\033[0m %s\n' "$1"; FAIL=$((FAIL + 1)); }
skip() { printf '  \033[33mSKIP\033[0m %s\n' "$1"; SKIP=$((SKIP + 1)); }
have() { command -v "$1" >/dev/null 2>&1; }

# assert_zero <desc> <rc>            : pass when rc == 0
assert_eq()  { if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (got '$3' want '$2')"; fi; }
assert_has() { if printf '%s' "$2" | grep -q -- "$3"; then ok "$1"; else no "$1 (missing '$3')"; fi; }
assert_not() { if printf '%s' "$2" | grep -Eq -- "$3"; then no "$1 (matched '$3')"; else ok "$1"; fi; }

# Use a throwaway state dir so tests never touch real credentials/markers.
TEST_STATE="$(mktemp -d -t c2c-test.XXXXXX)"
export C2C_STATE_DIR="$TEST_STATE"
trap 'rm -rf "$TEST_STATE"' EXIT

echo "== 1. shellcheck =="
if have shellcheck; then
  if shellcheck -x "$SCRIPTS"/codex-auth.sh "$SCRIPTS"/codex-bootstrap.sh \
                   "$SCRIPTS"/codex-run.sh "$SCRIPTS"/lib/common.sh; then
    ok "shellcheck clean (production scripts)"
  else
    no "shellcheck reported issues"
  fi
else
  skip "shellcheck not installed"
fi

echo "== 2. --help exits 0, stdout discipline =="
out="$("$SCRIPTS/codex-run.sh" --help 2>/dev/null)"; rc=$?
assert_eq "codex-run.sh --help exit 0" 0 "$rc"
assert_eq "codex-run.sh --help writes nothing to stdout (help is stderr)" "" "$out"

echo "== 3. credential store detection =="
store="$("$SCRIPTS/codex-auth.sh" store 2>/dev/null)"
case "$store" in
  file|keyring|auto) ok "store detection returned '$store'" ;;
  *) no "store detection returned unexpected '$store'" ;;
esac

echo "== 4. DRY_RUN assembles argv without executing =="
dry_err="$(C2C_DRY_RUN=1 "$SCRIPTS/codex-run.sh" --write -m gpt-5-codex "hello" 2>&1 1>/dev/null)"; rc=$?
dry_out="$(C2C_DRY_RUN=1 "$SCRIPTS/codex-run.sh" --write -m gpt-5-codex "hello" 2>/dev/null)"
assert_eq  "DRY_RUN exit 0" 0 "$rc"
assert_eq  "DRY_RUN keeps stdout empty" "" "$dry_out"
assert_has "DRY_RUN argv contains 'codex exec'" "$dry_err" "codex exec"
assert_has "DRY_RUN honoured --write (workspace-write)" "$dry_err" "workspace-write"
assert_has "DRY_RUN honoured --model" "$dry_err" "gpt-5-codex"

echo "== 5. resume omits -s/-C (verified codex constraint) =="
dry_resume="$(C2C_DRY_RUN=1 "$SCRIPTS/codex-run.sh" --resume last "more" 2>&1 1>/dev/null)"
assert_has "resume argv well-formed" "$dry_resume" "exec resume --last"
assert_not "resume argv correctly omits -s/--sandbox" "$dry_resume" '\-s (read-only|workspace-write)'

echo "== 6. bad input handling =="
"$SCRIPTS/codex-run.sh" --sandbox bogus "x" </dev/null >/dev/null 2>&1; rc=$?
assert_eq "invalid --sandbox rejected (exit 64)" 64 "$rc"

echo "== 7. reconnect scenario (needs codex) =="
if have codex; then
  if codex login status >/dev/null 2>&1; then
    skip "codex is logged in — logged-out reconnect path not exercised"
  else
    b_out="$(C2C_FORCE_BOOTSTRAP=1 "$SCRIPTS/codex-bootstrap.sh" 2>/dev/null)"; rc=$?
    b_err="$(C2C_FORCE_BOOTSTRAP=1 "$SCRIPTS/codex-bootstrap.sh" 2>&1 1>/dev/null)"
    assert_eq  "logged-out bootstrap exits 3 (NEEDS_LOGIN)" 3 "$rc"
    assert_eq  "logged-out bootstrap keeps stdout empty" "" "$b_out"
    assert_has "bootstrap emits NEEDS_LOGIN on stderr" "$b_err" "NEEDS_LOGIN"
    # Regression guard: codex-run must PROPAGATE the bootstrap exit code, not
    # swallow it into a misleading exit 0 with empty stdout.
    r_out="$(C2C_FORCE_BOOTSTRAP=1 "$SCRIPTS/codex-run.sh" "x" 2>/dev/null)"; rc=$?
    assert_eq "codex-run propagates bootstrap NEEDS_LOGIN (exit 3)" 3 "$rc"
    assert_eq "codex-run keeps stdout empty on bootstrap failure" "" "$r_out"
  fi
else
  skip "codex not installed — reconnect scenario skipped (CI-safe)"
fi

echo "== 8. timeout watchdog + secret redaction (unit) =="
( . "$SCRIPTS/lib/common.sh"; rc=0; c2c_run_timed 5 true   || rc=$?; exit "$rc" ) >/dev/null 2>&1; rc=$?
assert_eq "watchdog: fast command returns 0" 0 "$rc"
( . "$SCRIPTS/lib/common.sh"; rc=0; c2c_run_timed 1 sleep 5 || rc=$?; exit "$rc" ) >/dev/null 2>&1; rc=$?
assert_eq "watchdog: slow command times out (124)" 124 "$rc"
red="$( . "$SCRIPTS/lib/common.sh"; printf 'a sk-ABCDEFGH1234 b "access_token":"sekret9999" c' | c2c_redact )"
assert_not "redact masks api key" "$red" 'sk-ABCDEFGH1234'
assert_not "redact masks access_token value" "$red" 'sekret9999'
assert_has "redact leaves a REDACTED marker" "$red" 'REDACTED'

echo
echo "== summary: PASS=$PASS FAIL=$FAIL SKIP=$SKIP =="
[ "$FAIL" -eq 0 ]
