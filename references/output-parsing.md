# Consuming codex-run.sh output

The wrapper has a strict I/O contract so Claude can treat results mechanically.

## The three channels

| Channel | Contains | How Claude should use it |
|---------|----------|--------------------------|
| **stdout** | ONLY Codex's final message (from `-o`) | This *is* the answer. Present/use it. |
| **stderr** | All `[c2c]` logs, warnings, bootstrap chatter, error tails | Read only to diagnose a non-zero exit. |
| **JSONL log** | Full event stream (`--json`) | Optional. Inspect tool calls / turns when debugging. Path via `--json-log`. |

Because stdout is clean, this works directly:

```bash
answer="$("$SK/codex-run.sh" "Is this regex catastrophic? $(cat re.txt)")"
# $answer is exactly Codex's reply — no log lines mixed in.
```

## Exit codes drive control flow

```bash
if answer="$("$SK/codex-run.sh" --write -C "$REPO" "$task" 2>/tmp/c2c.err)"; then
  printf '%s\n' "$answer"          # success — use the answer
else
  rc=$?
  case "$rc" in
    2) echo "Install codex: npm i -g @openai/codex" ;;
    3) echo "Run: codex login   (or set CODEX_API_KEY)" ;;
    4) echo "Transient error after retries — try again shortly" ;;
    5) echo "Codex timed out — raise --timeout or narrow the task" ;;
    64) echo "Usage error — fix the flags / provide a prompt" ;;
    *) tail -n 20 /tmp/c2c.err ;;  # terminal — show the real error
  esac
fi
```

## Don't

- Don't parse stdout for log lines — there aren't any by design.
- Don't `cat ~/.codex/auth.json` to "check auth" — use `codex-auth.sh status` or
  `codex-auth.sh doctor --json` (redacted).
- Don't treat a `--json` JSONL dump as the answer — the answer is the `-o` file
  (already on stdout).
