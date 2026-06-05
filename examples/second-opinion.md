# Recipe: a second opinion from Codex (GPT)

Use when you want another model to sanity-check Claude's reasoning, a design, or
a tricky bug — read-only, no file changes.

```bash
SK="$HOME/.claude/skills/claude-to-codex/scripts"

# Ask Codex to critique an approach (default sandbox is read-only).
printf '%s' "I plan to fix this deadlock by reordering lock acquisition.
Here is the code and the stack trace. Do you see a flaw or a simpler fix?

$(cat mutex.go)
---
$(cat panic.txt)" | "$SK/codex-run.sh" -m gpt-5-codex
```

`stdout` is Codex's answer; present it to the user as "Codex's second opinion".

## Pattern for Claude

1. Run the command above via the Bash tool.
2. On exit 0: show the user Codex's stdout, then add Claude's own take and note
   where the two models agree/disagree.
3. On exit 3: tell the user to run `! codex login` once, then retry.

## Cross-model review of a specific function

```bash
printf '%s' "Find correctness, security, and performance issues. Be specific
about line numbers. Function:

$(sed -n '40,120p' src/auth.ts)" | "$SK/codex-run.sh"
```

Keep these **read-only** — you want an opinion, not edits. For Codex to actually
change files, see `code-review.md` / use `--write`.
