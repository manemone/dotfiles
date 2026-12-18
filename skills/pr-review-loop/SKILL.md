---
name: pr-review-loop
description: "PRレビューサイクルを自動化。Herdrワークスペースのreviewerペインと連携してレビュー→修正→返信→再レビューを承認まで繰り返す。AI 不問（Claude Code / Codex / OpenCode）。自動発動はしない。/pr-review-loop で明示的に起動。"
---

# PRレビューループ

Herdrワークスペース内の `reviewer` ペインと連携してPRレビューサイクルを自動化する。

**AI 不問。** 司令官（このスキルを読んでいる側）もレビュワーも、特定の AI コーディング
エージェントを前提としない。Herdr が対応するエージェント（`herdr integration status` で
一覧できる。Claude Code / Codex / OpenCode など）であれば、`agent_status` による状態
取得と `umbrella-orchestrator` §5 の送信手順（`herdr agent prompt` を含む）による依頼送信という本スキルの2つの接点はどれも同じように使える。
司令官とレビュワーが別のエージェントであってもよい。

本スキルには工程計測用の `ocw-meter` 呼び出しが含まれる。すべて fail-open であり、
`ocw-meter` が存在しない環境でも本スキルは完全に動作する。
計測はレビュー判定に一切影響しない。

Figma の変更の PR は、リポの差分に変更が出ない。差分でなく記録（前後の数・絵）で見る。見方は
`figma-design-workflow` の `references/record.md`。

相手が他人の PR をレビュワーとしてレビューするなら `pr-group-review`、自分の PR 群の
レビューを他人に頼む準備は `pr-group-request` を使う（本スキルは他人から返ってきた指摘への対応に使う）。

この SKILL.md は、流れと判断と「壊すと事故になる線引き」だけを持つ。手順の細部・コマンドの書き方・フォールバック・
レビュー指示ファイルのテンプレート・経緯の説明は、スキルのディレクトリの `references/` にある（本文の各節末の「→」が案内する）。
**各節の「→」で案内された場面に来たら、そのファイルを読んでから動く**（芯だけで即興しない）。コンパクトの後に足し直されるのは
このファイルだけなので、迷ったら該当節の「→」を開き直す。`references/` の文は元の本文をそのまま移したもので、ルールは変わらない。

## 付属の実行ファイル（`scripts/`）

毎回同じ形で叩く・読むものは `scripts/` の実行ファイルにしてある（Python 3 標準ライブラリのみ。`gh` と `herdr` に依存。ADR DOC-2612181735_skill-scripts-placement）。
呼び方は `python3 <スキルのディレクトリ>/scripts/<名前>.py …`（`--help` で使い方が出る）。**スキルのディレクトリ**は、スキルを読み込んだときにエージェントが示す
（示されなければ `~/.claude/skills/pr-review-loop`、Codex は `${CODEX_HOME:-~/.codex}/skills/pr-review-loop`、OpenCode は `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/pr-review-loop`）。
文脈の大きさの測り方・CI の読み方・レビュー判定の読み方は、兄弟のスキルの実行ファイル（`<スキルのディレクトリ>/../umbrella-orchestrator/scripts/…`）を使う。

- `reviewer_state.py agent|status|name|wait-ready|wait-gone <ペインID>` — レビュワーのペインの agent 種別・`agent_status`・NAME・起動待ち・終了待ち
- `pr_review_config.py declared <PR> [-R <owner/name>]` / `declared --file …` / `lang` — 宣言の読み取り・言語の検出

何を渡し・何が返るかの表は → `scripts.md`。`reviewer_state.py` は `herdr pane get` が失敗したとき何も出さず終了コード1で終わる（推測で値を作らず、ペインを目視する）。

### references/ の読みどき

| 場面 | 読むファイル（`references/`） |
|---|---|
| 設定のキー・言語別の既定コマンド／既定ブランチへのマージの宣言／`CI_GATE` と `CI_SCOPE` | `config-resolution.md` / `declaration-default-branch-merge.md` / `ci-gate-scope.md` |
| PR を作る・Ready にする・push する／全件を流すフック | `draft-ready.md` / `push-hooks.md` |
| Phase 1（コンテキスト収集）・Phase 1.5（自己レビュー） | `phase1-context.md` / `self-review.md` |
| finding・テスト不足の判定基準（レビュー指示ファイルに貼る本文もここ） | `finding-gate.md` / `risk-based-testing.md` |
| GitHub への投稿 | `github-write.md` |
| レビュー指示ファイルを作る（Phase 2 Step 1） | `review-request-file.md`（置き場所・置換）/ `review-request-template.md`（本体） |
| レビュワーの状態確認・起動し直し／依頼の送信・配信確認 | `reviewer-launch.md` / `send-request.md` |
| 区切りでの自己 compact | `self-compact.md` |
| Phase 3 / Phase 5 / Phase 6 / レビュワーの会話を新しくする | `review-wait.md` / `fix-phase.md` / `reply-rereview.md` / `fresh-reviewer.md` |
| Phase 7（承認の確認・マージの分岐・完了報告）／宣言のあるリポの既定ブランチ向きのマージ | `approval-and-report.md` / `merge-declared-default-branch.md` |

各 Phase の開始・終了にある `ocw-meter` の呼び出し（fail-open。`phase.start` / `phase.end` / `review.round`）は、その Phase の
`references/` に元のコマンドのまま書いてある。計測はレビュー判定に影響しない。

## 前提条件

Herdr内で実行されていること。確認:

```bash
test "${HERDR_ENV:-}" = 1
```

失敗したら「Herdr内ではありません」と報告して停止。

レビュワーペインで動くエージェントについては、Herdr の agent 連携がインストール済みで
あること。未インストールだと `agent_status` が常に取れず、Phase 3 の完了待ちが機能しない:

```bash
herdr integration status
```

## 呼び出し

```
/pr-review-loop [PR_NUMBER_OR_URL]
```

- PR番号またはURLが与えられたらそれを使う。
- 省略時は現在のgitブランチからPRを特定:

```bash
gh pr view --json number,url
```

- 現在のブランチに PR がまだ無ければ、「PR の Draft と Ready」に従って Draft で作る。

## Phase 0: reviewerペインの特定

推測するな。neighborsや位置レイアウトを使うな。

```bash
herdr pane list --workspace "$HERDR_WORKSPACE_ID"
```

`label` が `"reviewer"` と完全一致するペインを1つだけ探す。その `pane_id` を使う。

- 0件 → 停止。「'reviewer' ラベルのペインがありません。`herdr pane split --current --direction right --no-focus` で分割、`herdr pane rename <id> reviewer` でリネーム、レビュー役に使う AI エージェント（`claude` / `codex` / `opencode` など）を起動してください」と伝える。
- 2件以上 → 停止。「'reviewer' ラベルのペインが複数あります。1つだけ残してリネームしてください」と伝える。

レビュワーペインIDを `$REVIEWER_PANE` に保存（例: `w4:p3`）。

### レビュワーのエージェント種別を記録する

**推測するな。ペイン自身が報告している値を読む。**

```bash
python3 <スキルのディレクトリ>/scripts/reviewer_state.py agent "$REVIEWER_PANE"
```

得られた値（`claude` / `codex` / `opencode` など）を `$REVIEWER_AGENT` として保存する。
Phase 2 Step 2 で、終了していたレビュワーを再起動するときの起動コマンドに使う。

空だった場合（そのペインでまだエージェントが起動していない、または agent 連携が未導入）は
`$REVIEWER_AGENT` を空のままにし、Phase 2 Step 2 の「起動コマンドの決定」に従う。

## Phase 0.5: プロジェクト設定の読み取り

プロジェクト固有の設定を収集する。以下の優先順位で解決:

1. `.claude/pr-review.yml`（あれば最優先）
2. リポジトリ構成からの自動検出
3. スキル内蔵のデフォルト値

**`.claude/` というディレクトリ名だが、これは Claude Code の設定ではない。** このファイルを
読むのは本スキル自身であり、どの AI エージェントから実行しても同じように読める。既存の
リポジトリに配置済みのものを尊重するため、パスはこのまま維持している。


### Step 1: 設定ファイルの確認

```bash
cat .claude/pr-review.yml 2>/dev/null || echo "NOT_FOUND"
```

### Step 2: 設定の解決

**設定ファイルがある場合**は `lint_cmd` / `test_cmd` / `convention_docs` / `markers` / `reviewer_cmd` / `ui_review` / `ci_gate` / `child_pr_ci` /
`default_branch_merge`（すべて省略可）を読む。**ない場合**は `python3 <スキルのディレクトリ>/scripts/pr_review_config.py lang` で言語を検出し、言語ごとの既定の
`LINT_CMD` / `TEST_CMD` を使う（`unknown` ならスキップ）。マーカーの既定は承認 `🤖✅ 承認`・変更要求 `🤖🔍 レビュー指摘`・返信 `🤖💬 対応報告`。
`convention_docs` が未設定ならこのスキル自体のレビュー規約が唯一の情報源。`reviewer_cmd` が未設定なら Phase 0 の `$REVIEWER_AGENT` を KIND として `herdr agent start` で起動する
（これも空なら Phase 2 Step 2 の「起動コマンドの決定」に従う）。→ `config-resolution.md`（キーの一覧と例・言語別の既定コマンドの表）

以降のフェーズでは、解決した設定値を以下の変数で参照する:

- `LINT_CMD` / `TEST_CMD` — コマンド（空または `null` ならスキップ）
- `APPROVED_MARKER` / `CHANGES_REQUESTED_MARKER` / `REPLY_MARKER` — マーカー文字列
- `CONVENTION_DOCS` — 規約docのパスリスト（空ならスキル内蔵規約のみ）
- `REVIEWER_CMD` — レビュワーを再起動するコマンド（空なら Phase 2 Step 2 で決める）
- `UI_REVIEW_ENTRY` — `ui_review` の値（画面確認の入口ファイルのパス。未設定なら空）
- `CI_GATE` / `CI_SCOPE` — PR ごとに下の「CI の扱いの解決」で決める（`before` / `after`、`full` / `narrowed`）

### 既定ブランチへのマージの宣言（`DEFAULT_BRANCH_MERGE`）

**宣言が無いリポでは、従来どおり既定ブランチ向きの PR を AI はマージしない**（承認後に人間へ依頼して止まる。Phase 7 手順5）。
宣言は、そのリポの `.claude/pr-review.yml` の先頭の階層に `default_branch_merge: auto` と書かれたときだけ有効（それ以外・読めない・取得に失敗したはすべて宣言なし）。
**読む版は PR の base ブランチのリモート上の版**（作業ツリーや head から読むと、同じ PR の中で宣言を足して自分でマージできてしまう）:
`python3 <スキルのディレクトリ>/scripts/pr_review_config.py declared <PR番号> [-R <owner/name>]` の `default_branch_merge` が `true` のときだけ宣言あり。
**そのコマンドの中にキー名を書かない**（承認ダイアログが出る条件にコマンド文字列の `merge` が含まれるため）。Phase 7 手順5で base が既定ブランチと確定した PR についてだけ行う。
→ `declaration-default-branch-merge.md`

### CI の扱いの解決（`CI_GATE` / `CI_SCOPE`）

**宣言が無いリポでは、従来どおり `CI_GATE=before`・`CI_SCOPE=full`**（CI が現HEADで green であることを承認の前に full suite の
一番強い証拠として使う）。`ci_gate: after_approval`（→ `CI_GATE=after`）と `child_pr_ci: narrowed`（→ `CI_SCOPE=narrowed`）は、
リポ側が `.claude/pr-review.yml` で宣言したときだけ効く。PR の base を既定ブランチ名と突合してから決める。
**base が既定ブランチなら、宣言があっても `before` / `full` のまま**。`after` にしてよいのは、base が既定ブランチでなく、
**かつ起動時の指示で司令官の Herdr ペインが渡されている**ときだけで、さらに現HEADの CI が赤（failure）でないとき。
**CI が既に赤なら承認しない**。→ `ci-gate-scope.md`（`CI_GATE` / `CI_SCOPE` を決めるときに必ず読む）

### 画面を触る PR かどうかの判定

`UI_REVIEW_ENTRY` が空なら、画面の確認は行わない（今までと同じ。以下は読まなくてよい）。
空でなければ、入口ファイルの `screen_paths`（グロブ）を読み、PR の変更ファイル
（`gh pr diff <PR> --name-only`）のどれかが当たるときだけ、`UI_REVIEW=on` とする。
入口ファイルが無い・`screen_paths` が無い場合も `UI_REVIEW=off`（失敗にしない）。
画面を触らない PR は `off` のままで、`ui-review` スキルは回らない。

## PR の Draft と Ready（正典）

PR を作る・push する側の運用は、この節が正典である（`umbrella-orchestrator` などはここを参照する）。
**PR は Draft で立て、レビューを頼む直前に Ready にする。** GitHub Actions の分数を節約するためで、
Draft の間のジョブを飛ばす CI の設定では、Ready にして初めて CI が回る（理由と CI 側の約束は ADR
[DOC-2611300426](../../docs/adr/DOC-2611300426_ci-minutes-budget.md) の §3）。
**運用はリポを問わず同じ**（Draft を飛ばす設定が無いリポや public のリポでも分岐しない）。


- **作る**: PR がまだ無ければ `gh pr create --draft`。すでに Ready の PR は、そのまま使ってよい
- **Ready にする**: 実装を push しきってから、**レビューを頼む直前**（Phase 2 Step 3 の送信の直前）に `gh pr ready <PR番号>`。レビュー中は Ready のままにする
- **Ready にしてよい Draft は、自分（この作業の実装側）が Draft にしたものだけ。** 人間が Draft に戻して止めていることがあり、Ready にするとその停止が消える。
  読み方と、Ready にしてよい2つの場合は → `draft-ready.md`。どちらでもない・人間が Draft のままにするよう言っているときは、Ready にもレビューの依頼もせず人間に確認する
- **修正を push する**: **1ラウンド分をコミットしてから1回で push する**。分けるなら**先に `gh pr ready <PR番号> --undo` で Draft に戻し**、push し終えてから `gh pr ready` で戻す
- **再レビューを頼む直前**にも `gh pr view <PR番号> --json isDraft` で Draft でないことを確認する

CI の読み方（Draft の PR・`skipping` だけの check・Ready にした直後）は `umbrella-orchestrator/SKILL.md`
§2.4「CI の確認」が正典で、承認の前の確認にもマージの前の確認にも同じ読み方を使う。

### 全件を流すフックと push の打ち方

full suite をどのフックが流すかは、リポの `AGENTS.md`・`.githooks/`・`.pre-commit-config.yaml` を読んで決める。
**pre-push フックが全件を流すリポの push は、数分かかることがある。** コマンドの時間切れで殺されない形（Claude Code なら
Bash の `run_in_background: true`）で打ち、終了コード 0 と `git ls-remote origin <ブランチ>` の SHA が手元の HEAD と同じことを
確かめてから次（PR の作成・Ready・レビューの依頼）へ進む。`gh pr create` は push 済みのブランチに打つ。
終了コード 0 だけでは全件が緑とは言えないので、push の出力で全件の合格を確かめる。→ `push-hooks.md`

## Phase 1: コンテキスト収集

サイクル開始時に1回だけ、PR の情報（番号・URL・base/head・state）と現在の HEAD SHA（`$HEAD_SHA`）と規約 doc（`CONVENTION_DOCS`）を集める。
**プロジェクト固有の doc があればその規約を優先するが、doc がないからといって停止しない。** → `phase1-context.md`

`$ROUND`・`$PR`・`$HEAD_SHA`・`$REVIEW_REQUEST` などの `$XXX` はシェル変数ではない。各コードブロックは独立した Bash 呼び出しで、シェル変数は呼び出しをまたいで保持されない。
**エージェントが追跡している現在の値（`$ROUND` はレビューサイクル数。1始まり）を、その場でリテラルに埋めて使う。** 特に `$REVIEW_REQUEST`（レビュー指示ファイルの絶対パス）は
レビュワーへ渡す文字列に入るので、必ずリテラルな絶対パスで埋める（レビュワーのペインは別プロセスでこちらのシェル変数を参照できない）。

## finding の判定基準（general finding qualification gate）

実装者（Phase 1.5）とレビュワー（Phase 2）が**同じ基準**で使う。まず「そもそもこれは finding か」を判定する。認定したものの扱いは従来どおり厳格（全件 blocking、全件修正要求）。

- blocking にしてよいのは、correctness・契約の誤り・安全性・後方互換性・誤操作を誘発する文書不整合・将来の壊れ方を具体的に説明できる保守性・scope 違反・入口判定を通ったテスト不足
- 害を説明できない pure nit（折り返し幅・好み）は finding にせず、原則 GitHub へ投稿もしない
- **実バグ・安全性・データ破壊・security・後方互換性は、後続ラウンドで気づいても必ず出す。** ラウンド2以降の新規 finding は、今回の修正が導入した問題か、前回見落とした明確な問題に限る
- blocking finding には failure scenario（どの入力・状態で → 何が起き → 何がどう見えるか）を書く。書けない指摘は finding ではない

→ `finding-gate.md`（finding を書く・判定する前、レビュー指示ファイルの `{{FINDING_GATE}}` に貼るときに読む。**貼る本文はこのファイルのもの**）

## テストの判断基準（risk-based testing）

実装者とレビュワーが**同じ基準**で使う。**テスト不足を finding にしてよいのは、そのテストが無いと逃す具体的で現実的な regression を説明でき、既存テストでは検出できず、
下位層で保証済みの性質の再検証でも implementation detail でもない場合だけ。新しい example を足す前に、既存 example への assertion 追加や scenario 統合で補えないかを確認し、補えるならその形で指摘する。** 「あったほうが安心」「新しい method だから」「念のため」は理由にならない。
逃す regression と、なぜ既存 spec では捕まらないかを書けない指摘は finding ではない。→ `risk-based-testing.md`
（入口判定の5項目・リスク分類・edge case の扱い。`{{RISK_BASED_TESTING}}` に貼る本文もこのファイル）

## Phase 1.5: PR提出前の自己レビュー（必須）

**実装が完了したら、レビュワーに依頼する前に、自分で自分をレビューする。**
このステップをスキップしてレビュー依頼するな。

自分のコードを他人が書いたものとして読み、レビュワーと同じ7次元（正当性・エッジケース・テスト・無関係変更・後方互換性・保守性・スタイル）で
チェックし、`LINT_CMD` / `TEST_CMD` を実行し、見つけた問題はレビュー前に自分で直す。PR 説明文に「自己レビュー」の結果を書く。
自分のコードにも同じ finding の gate を使う（pure nit は直してよいが、「レビュワーに特に見てほしい点」にして往復の材料にしない）。
**PR の本文・コミットメッセージに、人間の発言の逐語と非公開の名前が入っていないか**を、PR を作る前・本文を直す前に自分で読んで意味で点検する
（語の照合に頼らない。見つけたら要点を自分の言葉で書き直す。公開リポジトリでは外から読めて消せない）。→ `self-review.md`

### 完了条件

- 全7次元をチェックしたと言える
- `LINT_CMD` + `TEST_CMD` が設定されていれば実行し、緑であること（pre-push フックが full suite を流すリポでは、
  全件の緑は「全件を流すフックと push の打ち方」の出力の確認で確かめる）
- 「ここ大丈夫かな」と一瞬でも思った箇所を修正した
- どうしても自信がない箇所だけ、PR説明文に「レビュワーに特に見てほしい点」として明記した

このフェーズを通過してから Phase 2 へ進む。**通過せずにレビュー依頼した場合、
往復の全責任は実装者にある。**

## GitHub への書き込み手順

レビュー AI の review・コメントの投稿と、実装 AI の返信（Phase 6）は、この節の形で打つ。**本文・JSON はエージェントのファイル書き込み機能で作り**
（ヒアドキュメント・`echo`・`python -c` で組み立てない。作業ツリーの外に置き、絶対パスで渡す）、**投稿は単体のコマンド1つで打つ**
（`cd`・`;`・`&&`・パイプ・変数代入・`$(...)`・クォートを付けない。owner / repo / PR 番号 / コメント ID は値をそのまま書く）。形は次の3つに固定する:

| 用途 | コマンド |
|---|---|
| review（本文＋インラインコメントを1回で） | `gh api -X POST repos/<owner>/<repo>/pulls/<n>/reviews --input <JSON の絶対パス>` |
| インラインコメントへの返信 | `gh api -X POST repos/<owner>/<repo>/pulls/<n>/comments/<コメント ID>/replies --input <JSON の絶対パス>` |
| 会話コメント（対応報告・サマリー） | `gh pr comment <n> -R <owner>/<repo> --body-file <本文の絶対パス>` |

review の JSON の `event` は **`COMMENT` 固定**（`APPROVE` / `REQUEST_CHANGES` は使わない。承認・変更要求はマーカーで示す）。
**レビューのスレッドは解決しない。** 対応は返信（と、その返信に書いたコミット SHA）で示す。
**止められたら、形を変えて同じ書き込みを試し直さない。** 投稿しようとしたファイルの絶対パスと打とうとしたコマンドを書き留めて、人間（または司令官）に伝えて止まる。
→ `github-write.md`（JSON の形・理由の注記。レビュー指示ファイルの `{{GITHUB_WRITE}}` には、そのファイルの `**手順（` の次の行から `### 注記（貼らない）` の手前までを貼る）

## Phase 2: レビュー依頼

レビュー指示をファイルに書き出し、短い依頼文でレビュワーに読ませる。**依頼文に長文を詰め込まない**（0.9.0 より前の `herdr pane run` ではペースト確認が入って2往復になった。経緯はADR DOC-2609072215）。

### Step 1: レビュー指示ファイルを作成

レビュー指示は、ユーザーごとのディレクトリの下に、**リポジトリ名と PR 番号を含む絶対パス**で書き出す（`$REVIEW_REQUEST`）:

```bash
d="/tmp/pr-review-loop-$(id -u)"
mkdir -p -m 700 "$d"
[ -d "$d" ] && [ ! -L "$d" ] && [ -O "$d" ] && chmod 700 "$d" || echo "STOP: $d が自分の持ち物のディレクトリでない"
gh repo view --json nameWithOwner -q .nameWithOwner    # 例: manemone/dotfiles
```

`owner/repo` の `/` を `-` に置き換え、パスを `/tmp/pr-review-loop-<uid>/<owner>-<repo>-<PR番号>.md` とする（`<uid>` は `id -u`）。
`STOP:` が出たら**書き込まず人間に報告して止まる**（別のパスへ逃げない）。リポジトリ名をファイル名に含めるのは必須（別リポジトリの同番号の PR と取り合うため）。
作業中のリポジトリの中・`$TMPDIR` には置かない。

テンプレート内の `{{...}}` は実際の値で置換する。`{{LINT_CMD}}` / `{{TEST_CMD}}` には Phase 0.5 で**解決済みの**コマンドをそのまま入れる（レビュワーはこのファイルしか読まない）。
`{{UI_REVIEW}}`・`{{CI_POLICY}}` は `UI_REVIEW` / `CI_GATE` / `CI_SCOPE` に応じて節を貼るか行ごと消す。`{{FINDING_GATE}}` / `{{RISK_BASED_TESTING}}` / `{{GITHUB_WRITE}}` は
**上の各節の本文**（`references/` のファイルのもの）で置換する（参照ではなく本文を貼る。実装者とレビュワーが同じ基準を使うため）。
→ 置き場所の理由・置換の詳細は `review-request-file.md`、テンプレート本体は `review-request-template.md`

### Step 2: レビュワーの状態確認と起動

**依頼を送る前（およびレビュワーを起動し直す前）にこの手順を実行すること。`agent_status` が `unknown` なのは「エージェントがいない」場合だけではない。**

```bash
STATUS=$(python3 <スキルのディレクトリ>/scripts/reviewer_state.py status "$REVIEWER_PANE")
```

| status | 取るべき行動 |
|--------|-------------|
| `idle` / `done` | 待機状態。Step 3へ |
| `working` | `herdr agent wait "$REVIEWER_PANE" --timeout 600000`（`--until` なし）で待ち、**抜けたら `agent_status` を取り直してこの表を引き直す**（`blocked` でも待ちは成立するため、`idle` / `done` を確認してから Step 3 へ） |
| `blocked` | ペイン出力を読んで可能なら回答。人手が必要ならユーザーに伝える |
| `unknown` または空 | **`unknown` だけでは終了とは決められない**（エージェントはいるが分類できない場合がある）。`herdr pane read "$REVIEWER_PANE" --source detection --lines 3` で目視し、入力欄に本文を抱えて確定待ち → `Enter` で確定、シェルプロンプトだけ → エージェントはいない（起動する）、エージェントの応答が出ている → 起動中、の3つで判断する。入力欄に見えるだけの文は Claude Code の入力候補のことがあり、本文とは判定しない |

エージェントがいないときの起動は、`ocw agent`（`ocw -H` のワークスペースで起動行が残っているときだけ）→「起動コマンドの決定」→ `herdr agent start`（主経路）→ `herdr pane run`（フォールバック）の順。
**起動コマンドを推測しない**（`REVIEWER_CMD` も `$REVIEWER_AGENT` も空なら、停止してユーザーに伝える）。`herdr agent start` が失敗したら同じ呼び出しを繰り返さず、エラーコードで分ける。→ `reviewer-launch.md`

### Step 3: 依頼を送信

レビュワーが `idle` または `done` であることを確認した上で、依頼を送信する。
**送信の直前に、PR が Draft なら Ready にする**（対象HEAD まで push 済みであることを先に確認する。
「PR の Draft と Ready」の「Ready にしてよい Draft」に当たらなければ、Ready にも送信もせず人間に確認する）。

**送信は `umbrella-orchestrator/SKILL.md` §5「AI間送信手順（二段構え）」に従う**（正典はそちらで、全文をコピーしない）: **既定は `SendMessage`**
（宛先は `ListAgents` で、保存された reviewer の起動行の会話名から引く）。**自分が `SendMessage` を呼べない・レビュワーが Codex / OpenCode である・
宛先が1つに決まらない場合に限り**フォールバック（`herdr agent prompt`）へ落ち、その理由を記録に一言残す。
`timeout` / `agent_prompt_stalled` は未達の証明にならず**再送しない**、`agent_blocked` は何も送られていない。→ `send-request.md`（フォールバックのコマンド）

### Step 4: 配信確認

`SendMessage` を使った場合は、送信直前に記録した `agent_status` から変化したかを確認し、変化していなければ `herdr pane read` で目視して、
新しい応答が無ければフォールバックへ切り替える。フォールバックを使った場合は返り値で確認する。**同じ本文を再送しない。**
→ `send-request.md`

次は「区切りでの自己 compact（実装側のみ）」の判断をしてから Phase 3 へ進む（閾値以下・使えないなら飛ばす）。

## 区切りでの自己 compact（実装側のみ）

実装者の会話は、PR を出してレビューを待つ間に文脈が大きく膨らんでいることが多く、文脈が大きいほどレビュー待ちのあとの毎ターンの読み込みが重い。
そこで次の**3つの区切り**で、文脈が閾値を超えていれば専用コマンド `ocw self-compact` で自分を compact する（Claude Code 固有。ADR DOC-2610130913）:
(1) PR を出してレビューを依頼した直後、(2) レビュー指摘への対応を push して再レビューを依頼した直後（承認後の追加修正の再レビュー依頼を含む）、
(3) **PR を出す前の実装の途中で、検証が通ってコミットした直後**。**指摘対応の修正の途中、Phase 7（承認後の完了報告）、レビュワーでは行わない。**

1. 測る: `python3 <スキルのディレクトリ>/../umbrella-orchestrator/scripts/context_size.py`（整数を1つ返す。何も出さず終了コード1なら、この節を丸ごと飛ばす）
2. **150,000（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を超えていなければ飛ばす。**
3. 超えていたら、リポの外の一時ファイルに復帰メモを書く（先頭に compact 後に何をするか。(1)(2) は「Phase 3 に戻る・依頼は再送しない」、(3) は「計画書の続きから実装を再開する。レビュー待ちではない」。
   続きに要る値・済んだこと・作業中の判断とその理由・残り・次の一手も書く）。
4. `ocw self-compact "復帰メモ <メモの絶対パス> を最初に読む。…"` を実行し、**成功したら新しい作業を始めずそのターンを終える。** `herdr agent prompt` を自分で直接打たない。
5. **使えない・拒否・失敗・Claude Code 以外なら、何もせず先へ進む。** 人間に提案も通知もしない。拒否は回避せず、同じ区切りで繰り返さない。
6. 復帰したらメモを読んで続ける（一時ファイルは消す）。

**(3) は別の手順**: 手順1の測り方と手順2の閾値を使い、WIP・チェックポイントのコミットは区切りでない。回数の上限は無い代わりに、
前回の compact から文脈が 100,000 以上増えていなければ見送る（この増分は (3) だけの条件）。復帰メモは実装途中用にする。
→ `self-compact.md`（手順の全文・根拠・復帰メモに書く値。compact の前に必ず読む）

## Phase 3: レビュワーの完了を待つ

**作業開始を待つ**: `herdr agent wait "$REVIEWER_PANE" --until working --timeout 30000`。完了待ちの前にこの `working` を必ず観測する
（`herdr agent wait` は対象がすでに `idle` / `done` なら即座に戻るため、送信前の `idle` のまま完了待ちに入ると空振りする）。
タイムアウトしたら `herdr pane get` と `herdr pane read "$REVIEWER_PANE" --source detection --lines 10` で確認する。**依頼を再送しない**。
本文が見えるのに動いていなければ、人間に報告する。

### Phase 3a: 完了を待つ（イベント駆動）

`herdr agent wait "$REVIEWER_PANE" --timeout 600000`（`--until` なし。`idle` / `done` / `blocked` のどれでも成立する。
`done` と `idle` は同じ「完了」状態を「見られたか」で呼び分けているだけ）。待ちが終わったら（成功でもタイムアウトでも）**毎回**状態を取り直して分岐する:

```bash
STATUS=$(python3 <スキルのディレクトリ>/scripts/reviewer_state.py status "$REVIEWER_PANE")
```

- `blocked` → 出力を読んで可能なら回答。人手が必要なら停止してユーザーに伝える。
- `working`（継続中、タイムアウト）→ レビューに時間がかかっている。ペイン出力を読む。
- `idle` / `done` → Phase 3bへ。
- それ以外（`unknown` など） → ペインを目視して確認する。

### Phase 3b: 結果の収集

`done`（または `idle`）に達したらレビュー完了。全内容は GitHub に投稿済みで、**GitHub 投稿だけが本物**（画面上の出力だけをレビュー結果として扱わない）。
`gh pr view "$PR" --json reviews,comments` と `gh api "repos/$OWNER/$REPO/pulls/$PR/comments"` で確認し、補助に `herdr pane read "$REVIEWER_PANE" --source recent-unwrapped --lines 120` を読む。
収集した未解決の修正要求の件数を `$FINDINGS_COUNT` として保持する（Phase 4 末尾の工程計測で使う）。→ `review-wait.md`

## Phase 4: レビュー状態の判定

`CONVENTION_DOCS` が設定されていればその規約を、なければ以下のデフォルト判定基準を使う。

デフォルト判定基準:
- レビュー本文に `{{APPROVED_MARKER}}` → 承認
- レビュー本文に `{{CHANGES_REQUESTED_MARKER}}` → 変更要求
- レビュー本文に「修正要求」→ 変更要求

**承認は何も要求していない場合のみ。** 承認マーカーがあっても修正要求（インラインの「直してください」「マージ前に1点だけ」等）が1件でも残っていれば変更要求扱いでPhase 5へ。

曖昧なレビューに当たったら、Phase 6の再依頼で「判定が曖昧でした。単一の曖昧でない状態にしてください」と伝える。

承認 → Phase 7（報告）。
変更要求 → Phase 5（修正）。


工程計測（判定の直後に1回、`ocw-meter event review.round`。`$VERDICT` は `approved` / `changes_requested` / `ambiguous` をリテラルに入れる）→ `review-wait.md`

## Phase 5: 修正

修正は**指摘を修正する前の必須チェック**（Step 0）→ 修正（Step 1）の順。毎ラウンド行う。→ `fix-phase.md`

### Step 0: 修正前の必須チェック（毎ラウンド実行）

全指摘を1件ずつ再読し、各指摘が何を要求しているかを一言で要約する（曖昧なら人間に確認）。`git status` と `git diff` で無関係な変更の混入を見る。
**修正前に full test suite を再実行しない。** rebase した・HEAD が外部で変わった・baseline が緑か分からない・指摘が既存の失敗と絡んでいる、のときだけ
`LINT_CMD` / `TEST_CMD` で baseline を取る。

### 大きい出力を文脈へ流し込まない

修正中も文脈は積もる。ファイルは丸ごと読まず `grep -n` / `wc -l` / `head` で当たりをつけて必要な行範囲だけ読む。約100行・5,000字を超えそうな出力は
`mktemp -d` の一時ファイルへ書き出し、`tail` / `grep` / 件数だけ見る。

### Step 1: 修正

1. GitHub から未対応の全指摘を収集する（スレッドの解決状態ではなく、前回レビュー以降の自分の返信と照らして未対応のものを拾う）。
2. 各指摘を、妥当なら修正・修正済みなら返信に記載・異議ありなら GitHub 上で技術的理由を述べて再考を依頼・人間の判断が必要なら停止してユーザーに尋ねる、で仕分ける。
3. コミット前に**毎件の指摘が本当に修正できているか自己検証**する（指摘と修正の突合・lint と test〔修正中は targeted、**full suite は1回だけ**。フックが流すリポは手動で重ねない〕・
   無関係変更の混入・対応漏れ）。**「たぶん大丈夫」でコミットしない。** full suite の結果は、コミット後の **HEAD SHA を明記して** Phase 6 のサマリーに記録する（SHA が無いと証拠として使えず、レビュワーが full suite を回し直す）。
4. テストや lint が失敗したら修正する。**通過させるためにテストを消す・無効化する・弱めない。**
5. 説明的なメッセージで `git add -A` → `git commit`（`Co-Authored-By` には**この修正を実際に書いているエージェント自身**を書く。他のエージェントの名前で騙らない）。
6. 通常プッシュ（**force push 禁止**）。**このラウンドの修正を全部コミットしてから1回で push する**（分けるなら先に Draft に戻す）。
   pre-push フックが full suite を流すリポでは「全件を流すフックと push の打ち方」の形で打つ。

## Phase 6: 返信と再依頼

1. 各指摘に GitHub 上で `{{REPLY_MARKER}}` で返信する（コミット SHA を含め、「GitHub への書き込み手順」の形で打ち、**スレッドは解決しない**）。
   「対応しました」だけの一行返信は禁止。どのファイルの何行目をどう直したか・検証コマンドとその結果を書く。
2. PR レベルのサマリーコメントで全指摘の対応状況を個別に列挙し、**テスト結果は「対象HEAD SHA + 実行コマンド + 結果」の形**で書く（フックが流した場合はその旨と SHA）。
   **`--no-verify` でフックを迂回した場合は必ず書く**（書かないと誰もテストしていない HEAD が承認される）。「docs のみ」は参考情報で、検証範囲を決めるのはレビュワー自身の分類。
3. 新しい HEAD SHA（`$NEW_HEAD_SHA`）を `git rev-parse HEAD` で取得する。
4. Draft でないことを確認する（Draft なら「Ready にしてよい Draft」の判定を通す。当たらなければ人間に確認して止まる）。そのうえで「レビュワーの会話を新しくする」を実行する。
   **送信は2経路のどちらか一方だけ**: 起動し直せた → 送信はその節の手順4で済んでいるので**ここでは送らない**。起動し直さなかった → 最小限の再レビュー依頼を1行で送る（修正内容を列挙しない）。
   **どちらでも次の3つは必ず渡す**: **レビュー指示ファイルの絶対パス**（送信前に `test -f` で存在を確認し、無ければ Phase 2 Step 1 で作り直す）、
   **前回レビュー対象 SHA**（このラウンドの `$HEAD_SHA`）、**何ラウンド目か**（`$NEXT_ROUND` = `$ROUND` + 1）。送信は Phase 2 Step 3 と同じ二段構えで、フォールバックの前にレビュワーの状態を確認する。
5. 配信確認（Phase 2 Step 4と同様。`timeout` / `stalled` でも再送しない）。
6. `$ROUND` を1つ進める（`$NEW_HEAD_SHA` が次の `$HEAD_SHA` になる）。**この繰り上げは、次の手順7で compact する場合も先に済ませる**（復帰メモには繰り上げ後の値を書く）。
7. 「区切りでの自己 compact（実装側のみ）」の判断をする（閾値以下・使えないなら飛ばす）。
8. レビュワーの作業開始を待ち、Phase 3に戻る。

→ `reply-rereview.md`（フォールバックの `herdr agent prompt` の文言・3つを渡す理由の全文）

### レビュワーの会話を新しくする

再レビューのたびに、レビュワーのエージェントを終了して起動し直し、新しい会話で再レビューさせる（既定。ラウンド2以降の頭だけで、初回のレビューには要らない。
理由・費用の見込み・却下案は ADR DOC-2610200218）。`idle` / `done` を確認し、`/exit` を送り、`reviewer_state.py wait-gone` で `gone` を確認し、
Phase 2 Step 2 の手順で起動し直し、**Step 3 と同じ文言で始めた**再レビュー依頼（前回SHA・ラウンド・読み方を足す）を送る。
**消えなかったら、作り直さず従来どおり同じ会話に再依頼する**（強制的に閉じない。`herdr pane close` はペインごと消え、`reviewer` ラベルが失われる）。
文言の頭を「再レビュー依頼」に変えない（使用量の集計が最初の発話の「PRレビューを実行してください」でレビュワーのセッションを見分けるため）。
→ `fresh-reviewer.md`（コマンドと依頼文）

### アンチパターン: 冗長な再レビュープロンプト

修正内容とテスト結果を列挙した再レビュープロンプトを送るな。プロンプトは厳密に1行。
**ただし「1行」を理由に、レビュー指示ファイルのパスと前回レビュー対象SHAを削ってはいけない（ラウンド数も同様）。**
この3つは修正内容の列挙ではなく、レビュワーが判定基準と検証範囲を決めるための入力である。

## Phase 7: 完了報告

承認に達したら:

1. 承認が現在のHEAD SHAを対象にしていることを確認。
2. ブロック中の未解決コメントがないことを確認。
3. **現HEADに対する full-suite 保証が存在することを確認。** 証拠は強い順に **CI green（独立した証拠）＞ 実装者がSHA付きで記録した結果 ＝ フックによる実行（自己申告）**。
   自己申告ならSHAの一致に加えて `--no-verify` の申告が無いことを確認する。確認できなければ完了報告に進まず、`TEST_CMD` を実行して現HEADのSHA付きで記録する。
   `CI_GATE=after` のときは「CI が現HEADで赤でないこと」の確認に置き換わる。
4. CIの状態を確認する（読み方は `umbrella-orchestrator/SKILL.md` §2.4「CI の確認」。Draft の PR や `skipping` だけの check は green ではない）。
   `CI_GATE=before` ならパスしていること。`after` なら赤でないことだけ確認し、待たずに5へ進む。赤なら承認が誤りだったので、承認したレビュワーに知らせて Phase 5 へ戻る。
5. **マージするのは、宣言のあるリポの既定ブランチ向きの PR だけ。それ以外の PR はマージしない。**
   承認はマージ許可ではなく、次の分岐で渡す相手（または自分でマージするか）を決める。
   まず、`gh repo view --json defaultBranchRef -q .defaultBranchRef.name` でこのリポジトリの
   既定ブランチ名を取得し、`gh pr view <PR番号> --json baseRefName` の base と突合する。
   **`main` / `master` に固定しない。** リポジトリによって既定ブランチ名は異なり、
   `main`/`master`のどちらでもない名前（例: `trunk`）を既定ブランチにしているリポジトリもある
   - **base が既定ブランチ名と一致する** → 上の「既定ブランチへのマージの宣言」で、**その PR のリポの base の版**から
     宣言を読む。
     - **宣言なし**（読めなかった場合を含む）→ 従来どおり、人間に「承認済み。マージしてください」と伝えて止まる
     - **宣言あり** → 下の「宣言のあるリポの既定ブランチ向きのマージ」の条件を `gh` で自分で確認し、
       すべて満たすときだけ、その手順でマージする。1つでも欠けたらマージせず、人間に
       「承認済み。マージしてください」（欠けた条件があればそれも）と伝えて止まる。
       傘の最終 PR も、他リポの孫の PR（そのリポの既定ブランチ向き）も同じ扱いで、どちらもこの会話がマージする
   - **一致しない**（傘ブランチ向きの孫の PR など）→ **従来どおりマージしない。** 起動時の指示（傘の司令官が孫へ渡す
     実装指示）で**司令官の Herdr ペインが渡されていれば**、完了報告（下記）を書き終えたあと、
     **最後の行動として**承認を司令官へ1回だけ報告して止まる。**渡されていなければ**、
     人間に「承認済み。司令官（または人間）がマージする」と伝えて止まる。
     この PR は宣言があっても読まない・マージしない
   - 報告の本文は「孫N `<孫ブランチ名>` の PR #<番号> が HEAD <短縮SHA> で承認されました。
     マージをお願いします。」だけにする（承認の根拠は司令官が `gh` で自分で確認する。
     本文に判定の詳細を書き足さない）。送り方は `umbrella-orchestrator/SKILL.md` §5
     「AI間送信手順（二段構え）」に従う。報告は1回だけで、送れなくても再送せず
     （司令官の巡回が拾う）、送れなかったことを人間に1行伝えて止まる
   - 承認後に PR へ変更を push しない（承認は無効になる）。司令官が「再レビューが要る」と
     返してきたら、その指示は新しいレビューサイクルの開始として扱う

→ `approval-and-report.md`（手順1〜4の全文）

### 宣言のあるリポの既定ブランチ向きのマージ

条件はすべて `gh` で自分で確認し（報告の本文や記憶を根拠にしない）、次を**すべて**満たすときだけマージする: 宣言がある（base の版から読む）・base が既定ブランチ・
**最後の**レビューが承認・その対象 HEAD が PR の最新コミットと前方一致・対象 HEAD の必須チェックが green（**CI の設定が無いリポは対象外**）・人間が「マージを待て」と言っていない・
PR の変更ファイルに `.claude/pr-review.yml` が含まれない・PR が Draft でない。1つでも欠けたらマージせず、人間に「承認済み。マージしてください」（欠けた条件も）と伝えて止まる。
マージは `gh pr merge <PR番号> --squash --delete-branch --match-head-commit <確認済みの完全な40桁のSHA>` だけ。**`--admin`・`--auto`・保護の回避は使わず、`gh` が失敗したら別の方法へ切り替えず人間に報告して止まる。**
CI が実行中・赤ならマージしない。→ `merge-declared-default-branch.md`（8条件の全文・マージ直前の再確認・失敗時・`--delete-branch` の注意。**マージする前に必ず読む**）

### 完了報告の内容

どの分岐でも書く: PR番号とURL・承認されたHEAD SHA・レビューサイクル数・修正した主な指摘・テスト結果・CI状態・未解決の非ブロッキング項目・
承認条件をどう満たしたか・**マージの実施状況**（(a) 宣言のあるリポの既定ブランチ向きでこのスキルがマージした〔方法と `state` / `mergedAt` の確認結果〕、
(b) マージしていない〔欠けた条件や失敗の内容と、人間へ依頼した旨〕、(c) 傘ブランチ向きなどでマージしていない〔承認を渡す予定の相手〕）。
司令官への送信はこの報告を書き終えたあとなので、成否はここに書かない。→ `approval-and-report.md`

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase done --outcome success --source pr-review-loop --round "$ROUND" || true
```

## 安全制約

**禁止事項:**
- **承認されても、このスキルがマージ（`git merge` / `gh pr merge`）してよいのは、宣言のあるリポ（`.claude/pr-review.yml` の `default_branch_merge: auto`。リモートの base の版から読む）の既定ブランチ向きの PR で、Phase 7 手順5の条件をすべて満たすときだけである。** それ以外は、承認＝マージ許可ではない。宣言の無いリポの既定ブランチ（多くの場合 `main` / `master`。判定方法は Phase 7 手順5）へのマージは従来どおり人間だけが行い（ADR DOC-2609121719、ルート `AGENTS.md`「最重要ルール」）、宣言のあるリポでの例外は ADR DOC-2611261545_default-branch-merge-opt-in が定める。**傘ブランチ向きの孫の PR は宣言の有無によらずマージしない。** 孫が勝手にマージして人間のフィードバックの機会を奪わないよう、司令官（`umbrella-orchestrator` §2.4 の条件を満たしたとき）か人間がマージする（ADR DOC-2610130212_commander-merges-grandchildren）。dotfiles 自身は宣言しない。
- コミット履歴を破壊するマージ。GitHub Web UIのsquash mergeは全個別コミットメッセージをsquashコミット本文に連結する。よって各コミットに説明的なメッセージが必要。
- Force push (`git push --force`, `git reset --hard`)
- 破壊的削除（untracked files含む）
- テストをパスさせるための削除・無効化
- 無関係な変更の混入
- レビュワーに代わって承認マーカーを投稿
- 修正要求が残るレビューを承認扱い（マーカーに関わらず）
- 再レビュー不要とレビュワーが言ったからとスキップ（免除権限はない）
- 画面上だけのレビューを承認扱い（GitHub投稿が必須）
- 分類器や許可に止められた GitHub への投稿を、形を変えて試し直す（「GitHub への書き込み手順」の止まり方に従う）
- 現HEADに対する full-suite 保証を確認しないままの完了報告（重複実行の削減は「誰が回すか」の話であって、「保証が要らない」ではない）
- ユーザー指示なしのlint/test設定の変更・抑制

**最重要: 承認後の変更は再レビュー必須。**
レビュワー承認後にPRに変更がプッシュされた場合、承認は無効。
新しいレビューサイクルを開始: 修正 → プッシュ → 返信 → 再レビュー依頼 → 再承認待ち。
最新HEADを対象とした新たな承認なしにマージしない。

**停止してユーザーに報告する条件:**
- 同じ実質的指摘が2回以上繰り返され進展がない
- 規約が相互に矛盾
- レビュー状態が判定不能
- レビュワーの要求がPR範囲を大幅に超える
- 破壊的操作・force push・秘密情報・権限変更が必要
- 外部サービス・環境障害でテスト不能
- レビュワーペインが一意に特定できない
- GitHubへの投稿・取得が不能
- 6サイクルを超えても承認されない
- HERDR_ENVが設定されていない

上記いずれかに該当して停止する場合、ユーザーへの報告と合わせて以下を実行する
（`--reason` には該当条件を表す短い識別子を入れる。理由の説明文そのものは記録しない）:

```bash
command -v ocw-meter >/dev/null && ocw-meter event human.intervention --reason "<該当条件の短い識別子>" --source pr-review-loop || true
```
