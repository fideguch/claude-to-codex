# claude-to-codex

**Claude Code から OpenAI Codex CLI（GPTモデル）をサブエージェントとして駆動する**スキル。
セカンドオピニオン、クロスモデルのコードレビュー、別モデルへのコーディング委譲に使います。
最大の特徴は **認証の永続化と自動再接続** — 認証が切れていても、毎回の起動時に裏側で
（ブラウザを勝手に開くことなく）セッションを復元します。

> 🇬🇧 English README: [README.en.md](./README.en.md)
> 🤖 Codex CLI 0.137.0 で動作検証済み

---

## これは何を解決するか

Claude と Codex（GPT）は補完的なコーディングエージェントです。両方を使うと、
片方の見落としをもう片方が拾えます。しかし手で使うと **認証管理が面倒** で、
セッションが切れるたびにログインし直す必要があります。このスキルは:

- **自動再接続**: `codex login status` を唯一の真実源に、`env認証 → backup復元 → NEEDS_LOGIN`
  の順で有界（無限ループなし）に再接続。**ブラウザloginは絶対に自動実行しない**（人間専用）。
- **認証の永続化**: `auth.json` を `~/.config/claude-to-codex/`（`chmod 600`・gitignore）へ
  アトミックにバックアップ／復元。keyringストアも検知。
- **きれいな出力契約**: `stdout = Codexの最終回答のみ` / `stderr = 全診断ログ`。
  Claude がそのまま回答として扱えます。
- **堅牢なラッパー**: timeout、transientエラーの有界リトライ、終了コード契約、DRY_RUN。

---

## クイックスタート

```bash
SK="$HOME/.claude/skills/claude-to-codex/scripts"

# 1) 初回のみ：Codex にログイン（人間が実行。Claude Code内なら `! codex login`）
#    完全自動化したい場合は CODEX_API_KEY / OPENAI_API_KEY を設定

# 2) タスクを委譲して回答を得る（stdout = 回答のみ）
"$SK/codex-run.sh" "このGoのmutex実装にデッドロックはある？ $(cat mutex.go)"

# 3) リポジトリ内でファイル編集まで任せる
"$SK/codex-run.sh" --write -C /path/to/repo "utils/date.ts のテストを追加して"
```

---

## 終了コード契約

| Code | 意味 | 対応 |
|------|------|------|
| 0 | OK（回答はstdout） | 回答を使う |
| 2 | NEEDS_INSTALL | `npm i -g @openai/codex`（or `C2C_AUTO_INSTALL=1`）|
| 3 | NEEDS_LOGIN | `codex login`（Claude内は `! codex login`）or `CODEX_API_KEY` |
| 4 | TRANSIENT | リトライ済み。時間をおいて再実行 |
| 5 | EXEC_TIMEOUT | `--timeout` を上げるかタスクを分割 |
| 64 | 使い方エラー（不正フラグ/値/prompt無し）| 呼び出しを修正 |
| 1 | その他/致命 | stderr末尾を確認 |

---

## ファイル構成

```
claude-to-codex/
├── SKILL.md                 # Claude が読むスキル本体（when/how）
├── scripts/
│   ├── lib/common.sh        # 共有ヘルパー + 終了コード定数
│   ├── codex-auth.sh        # status/login/backup/restore/store/doctor/logout
│   ├── codex-bootstrap.sh   # 有界・冪等な自動再接続のコア
│   └── codex-run.sh         # 主エントリポイント（codex exec ラッパー）
├── references/              # auth / exec-usage / output-parsing / mcp-mode / troubleshooting
├── examples/                # MCP設定 / SessionStartフック / second-opinion / code-review
├── tests/test-scripts.sh    # 15アサーション（shellcheck含む）
└── .github/workflows/ci.yml # shellcheck + tests
```

---

## セキュリティ

- APIキー・トークンは **stdin経由のみ**（`ps` で漏れる引数渡しはしない）
- `auth.json` とそのバックアップはコミットしない（`.gitignore`）・`chmod 600`
- 健全性確認は `codex doctor --json`（マスク済み）。`auth.json` を `cat` しない

---

## インストール

このリポジトリ自体が Claude Code のスキルです。`~/.claude/skills/claude-to-codex/`
に置けば自動認識されます（cloneでもsymlinkでも可）。

```bash
git clone git@github.com:fideguch/claude-to-codex.git \
  ~/.claude/skills/claude-to-codex
```

詳しい使い方は [SKILL.md](./SKILL.md) と `references/` を参照してください。

## ライセンス

[MIT](./LICENSE)
