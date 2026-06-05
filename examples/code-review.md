# Recipe: cross-model code review with Codex

Two ways to get Codex to review code: the generic wrapper (read-only opinion) or
Codex's native `review` mode (repo-aware).

## A. Wrapper, read-only opinion on a diff

```bash
SK="$HOME/.claude/skills/claude-to-codex/scripts"
REPO="/path/to/repo"

git -C "$REPO" diff --staged > /tmp/staged.diff
printf '%s' "Review this staged diff. Flag correctness, security, and concurrency
bugs with severity and a concrete fix. Diff:

$(cat /tmp/staged.diff)" | "$SK/codex-run.sh" -C "$REPO"
```

## B. Native `codex exec review` (repo-aware)

```bash
REPO="/path/to/repo"
# NOTE: `codex exec review` has no -C/--cd and no -s/--sandbox; cd into the repo.
( cd "$REPO" && printf '%s' "Review the current branch vs main for security and data-loss risks." \
  | codex exec review --json -o /tmp/review.txt --skip-git-repo-check - )
cat /tmp/review.txt
```

`-` makes Codex read the custom review instructions from stdin; `-o` writes the
final review to a file.

## C. Let Codex apply fixes (write mode — use deliberately)

```bash
SK="$HOME/.claude/skills/claude-to-codex/scripts"
"$SK/codex-run.sh" --write -C "$REPO" \
  "Fix the N+1 query in repository/orders.ts and add a regression test."
```

After a write run, **always** review the resulting diff (`git -C "$REPO" diff`)
before committing — this skill is a bridge, not a rubber stamp.
