# Phase 0.5 の設定の読み取り（キー一覧・言語の既定コマンド・マーカー）

Phase 0.5 で `.claude/pr-review.yml` を読む・自動検出するときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

### Step 1: 設定ファイルの確認

```bash
cat .claude/pr-review.yml 2>/dev/null || echo "NOT_FOUND"
```

### Step 2: 設定の解決

**設定ファイルがある場合**、以下のキーを読み取る:

```yaml
# .claude/pr-review.yml（すべて省略可。省略時は自動検出またはデフォルト）
lint_cmd: "bundle exec rubocop"    # null でlintスキップ
test_cmd: "bundle exec rspec"      # null でテストスキップ
convention_docs:                   # レビュー規約が書かれたdocのパス（省略可）
  - "docs/CONTRIBUTING.md"
markers:
  approved: "🤖✅ 承認"
  changes_requested: "🤖🔍 レビュー指摘"
  reply: "🤖💬 対応報告"
reviewer_cmd: "claude"            # レビュワーペインでエージェントを起動し直すコマンド
ui_review: ".claude/ui-review.yml" # 画面を触る PR の確認の入口ファイル（省略可。形は ui-review スキル）
ci_gate: "after_approval"          # 承認の前に CI の完了を待たない（省略可。既定は before_approval。条件は下の「CI の扱いの解決」）
child_pr_ci: "narrowed"            # 既定ブランチ以外向きの PR の CI は絞って流す、の宣言（省略可。既定は full）
default_branch_merge: "auto"       # 既定ブランチ向きの PR を、条件を満たしたら AI がマージしてよい、の宣言（省略可。宣言なしが既定。下の「既定ブランチへのマージの宣言」）
```

**設定ファイルがない場合**、リポジトリ構成から自動検出:

```bash
python3 <スキルのディレクトリ>/scripts/pr_review_config.py lang
```

（`Gemfile` → ruby、`pyproject.toml` / `setup.py` / `setup.cfg` → python、`package.json` → javascript、
`go.mod` → go、`Cargo.toml` → rust、どれも無ければ unknown。この順で最初に当たったもの）

検出結果に応じたデフォルトコマンド:

| 言語 | LINT_CMD | TEST_CMD |
|------|----------|----------|
| ruby | `bundle exec rubocop` | `bundle exec rspec` |
| python | `ruff check` | `python -m pytest` |
| javascript | `npx eslint .` | `npx jest` |
| go | `go vet ./...` | `go test ./...` |
| rust | `cargo clippy --all-targets` | `cargo test` |
| unknown | （スキップ） | （スキップ） |

この表の実体は `scripts/pr_review_config.py` の `DETECT_ORDER`（umbrella-orchestrator の `verify_cmds.py` も同じ表を読む）。変えるときはこの表と合わせる。

**マーカー**は未設定なら以下のデフォルト値:

- 承認: `🤖✅ 承認`
- 変更要求: `🤖🔍 レビュー指摘`
- 返信: `🤖💬 対応報告`

**convention_docs** が未設定の場合、このスキル自体のレビュー規約を唯一の情報源とする。

**reviewer_cmd** が未設定なら、Phase 0 で読み取った `$REVIEWER_AGENT` を KIND として
`herdr agent start` で起動する（Herdr が報告する agent 名は起動の KIND と一致するのが通例）。
`$REVIEWER_AGENT` も空なら、Phase 2 Step 2 の「起動コマンドの決定」に従う。

以降のフェーズでは、解決した設定値を以下の変数で参照する:

- `LINT_CMD` / `TEST_CMD` — コマンド（空または `null` ならスキップ）
- `APPROVED_MARKER` / `CHANGES_REQUESTED_MARKER` / `REPLY_MARKER` — マーカー文字列
- `CONVENTION_DOCS` — 規約docのパスリスト（空ならスキル内蔵規約のみ）
- `REVIEWER_CMD` — レビュワーを再起動するコマンド（空なら Phase 2 Step 2 で決める）
- `UI_REVIEW_ENTRY` — `ui_review` の値（画面確認の入口ファイルのパス。未設定なら空）
- `CI_GATE` / `CI_SCOPE` — PR ごとに下の「CI の扱いの解決」で決める（`before` / `after`、`full` / `narrowed`）
