# 付属の実行ファイル（`scripts/`）の一覧表

どの実行ファイルが何を渡され何を返すかを調べるときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

毎回同じ形で叩く・読むものは、本文にコードを写さず、このスキルの `scripts/` の実行ファイルにしてある
（Python 3 標準ライブラリのみ。`gh` と `herdr` に依存する。置き場所と呼び方の決まりは
ADR DOC-2612181735_skill-scripts-placement）。**スキルのディレクトリ**（`SKILL.md` があるディレクトリ。このファイルは `references/` の中にあるので、このファイルのある
ディレクトリの1つ上。スキルを読み込んだときに AI のエージェントが示す。示されなければ `~/.claude/skills/pr-review-loop`、
Codex は `${CODEX_HOME:-~/.codex}/skills/pr-review-loop`、OpenCode は
`${XDG_CONFIG_HOME:-~/.config}/opencode/skills/pr-review-loop`）を `<スキルのディレクトリ>` と書く。
呼び方は `python3 <スキルのディレクトリ>/scripts/<名前>.py …`。どれも `--help` で使い方が出る。
`umbrella-orchestrator` と同じことをするもの（文脈の大きさの測り方・CI の読み方・レビュー判定の読み方）は、
新しく作らず、兄弟のスキルの実行ファイル（`<スキルのディレクトリ>/../umbrella-orchestrator/scripts/…`）を使う。

| 実行ファイル | 何を渡し・何が返るか | 使う節 |
|---|---|---|
| `reviewer_state.py agent <ペインID>` | ペイン自身が報告している agent 種別（無ければ空行） | Phase 0 |
| `reviewer_state.py status <ペインID>` | `agent_status`（無ければ空行） | Phase 2 Step 2・Phase 3a |
| `reviewer_state.py name <ペインID>` | `herdr agent start` の NAME（`wEB:p3` → `rv-web-p3`） | Phase 2 Step 2 |
| `reviewer_state.py wait-ready <ペインID>` | `pane run` で起動した後、最大30秒、`idle` / `done` / `blocked` を待ち、最後の `agent_status` を返す | Phase 2 Step 2 |
| `reviewer_state.py wait-gone <ペインID>` | `/exit` の後、最大15秒、agent が消えるのを待ち、`gone` か `remains` を返す | Phase 6「レビュワーの会話を新しくする」 |
| `pr_review_config.py declared <PR> [-R <owner/name>]` | PR の base のリモートの版の `.claude/pr-review.yml` から宣言を読む → JSON（`default_branch_merge`（true は宣言あり。読めない・404・形が違うは false）・`ci_gate`・`child_pr_ci`・`fetched`） | 「既定ブランチへのマージの宣言」 |
| `pr_review_config.py declared --file .claude/pr-review.yml` | 手元の設定ファイルから同じ形で読む（`ci_gate` / `child_pr_ci` 用。`default_branch_merge` の根拠にしない） | 「CI の扱いの解決」 |
| `pr_review_config.py lang` | リポジトリ構成から言語を1語（`ruby` / `python` / `javascript` / `go` / `rust` / `unknown`） | Phase 0.5 Step 1 |

`reviewer_state.py` は `herdr pane get` が失敗したとき何も出さず終了コード1で終わる（その場合は推測で値を作らず、
本文の「unknown 時の確認手順」のとおりペインを目視する）。
