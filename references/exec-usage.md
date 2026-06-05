# `codex exec` usage (as wrapped by codex-run.sh)

Verified against **codex-cli 0.137.0**. Run `codex exec --help` to confirm on
your version; `codex-run.sh` warns on a MAJOR-version mismatch.

## The wrapper

```
codex-run.sh [options] "<prompt>"
printf '%s' "<prompt>" | codex-run.sh [options]
```

Long prompts (or prompts with quotes) should be piped on **stdin**.

| Option | Maps to | Notes |
|--------|---------|-------|
| `-m, --model` | `codex exec -m` | e.g. `gpt-5-codex` |
| `-C, --cd` | `codex exec -C` | Codex's working root |
| `-s, --sandbox` | `codex exec -s` | `read-only` (default) / `workspace-write` / `danger-full-access` |
| `--write` | `-s workspace-write` | Convenience |
| `--resume <id\|last>` | `codex exec resume` | See constraints below |
| `--timeout <sec>` | `timeout`/`gtimeout`, else bash watchdog | Default 300; exit `5` on timeout (works even without coreutils) |
| `--json-log <file>` | keeps `--json` JSONL | Otherwise a temp file, removed on exit |

Always-applied flags: `--json` (event stream → log), `-o <file>` (clean final
message → stdout), `--skip-git-repo-check` (works outside a git repo).

## Sandbox modes

- **read-only** (default, fail-safe): Codex reads and reasons, cannot edit files.
  Right for second opinions and reviews.
- **workspace-write** (`--write`): Codex may edit files under `--cd`. Right for
  delegated coding tasks.
- **danger-full-access**: no sandbox. Only for fully trusted tasks.

## Resume (important constraints)

`codex exec resume [SESSION_ID|--last] [PROMPT]` **does not accept** `-s/--sandbox`
or `-C/--cd` — a resumed session keeps its original sandbox and working directory.
`codex-run.sh` enforces this: it omits those flags on resume and warns if you pass
them. The follow-up prompt is delivered via stdin (the wrapper appends `-`).

```bash
codex-run.sh --write -C "$REPO" "Start: add tests for parser.ts"   # note the session id in JSONL
codex-run.sh --resume last "Now also cover the error branch"
```

## Code-review mode

`codex exec review [PROMPT]` runs a repo code review. Use it directly for a
second-model review of the current branch:

```bash
# `codex exec review` takes neither -C/--cd nor -s/--sandbox; cd into the repo.
( cd "$REPO" && printf '%s' "Review the staged diff for security and concurrency bugs." \
  | codex exec review --json -o /tmp/review.txt --skip-git-repo-check - )
cat /tmp/review.txt
```

See `examples/code-review.md`.

## Structured output

`codex exec --output-schema <file.json>` constrains the final message to a JSON
Schema — handy when Claude needs to parse Codex's answer programmatically.
