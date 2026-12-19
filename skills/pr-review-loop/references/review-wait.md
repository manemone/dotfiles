# Phase 3: レビュワーの完了を待つ（待ち方と結果の収集）

Phase 3 で完了を待つとき・結果を収集するときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase review_wait --source pr-review-loop --round "$ROUND" || true
```

### 作業開始を待つ

```bash
herdr agent wait "$REVIEWER_PANE" --until working --timeout 30000
```

完了待ち（Phase 3a）の前にこの `working` を必ず観測する。`herdr agent wait` は対象がすでに
`idle` / `done` なら即座に戻るため、送信前の `idle` のまま完了待ちに入ると空振りする。

タイムアウトしたら `herdr pane get "$REVIEWER_PANE"` と `herdr pane read "$REVIEWER_PANE" --source detection --lines 10` で確認する。
**依頼を再送しない**（Step 4 と同じ。本文は届いている可能性がある）。本文が見えるのに
動いていなければ、人間に報告する。

### Phase 3a: 完了を待つ（イベント駆動）

`herdr agent wait` はイベント駆動で、状態が条件に合うまでブロックする。`--until` を省略すると
`idle` / `done` / `blocked` のどれかで成立する。

**`done` と `idle` は別の状態への遷移ではなく、同じ「完了」状態を「見られたか」で
呼び分けているだけ**（herdr 自身の公式ドキュメント、`herdr` skill）。ペインの
タブ／ワークスペースが背面（フォーカスされていない）のまま完了すると `done` になり、
**実際にそのタブをフォーカスするまで自動では `idle` に変わらない**。フォーカスされた
状態で完了すれば直接 `idle` になる。

`REVIEWER_PANE` は無人（誰もそのタブを見に行かない）で完了することが多いが、
**端末クライアントが繋がっていないヘッドレス実行（cron 等）では、globally active
tab にいるペインは完了時に直接 `idle` になる**（herdr 公式ドキュメントの記述。
`/autopilot` から回すときはこちらが標準的な条件）。したがって完了は `done` と `idle` の
両方で見る必要があるが、`--until` を省略した `herdr agent wait` は `idle` / `done` /
`blocked` のどれでも成立するので、ループは要らず1行で済む:

```bash
herdr agent wait "$REVIEWER_PANE" --timeout 600000
```

（タイムアウトは 600000ms＝10分。タイムアウトすると終了コード1で
`{"error":{"code":"timeout",...}}` が返る。対象がすでに `idle` / `done` なら即座に戻るので、
「作業開始を待つ」で `working` を観測してから呼ぶこと。target は「エージェントがいる
ペイン」でなければならず、エージェントが終了していると使えない）

待ちが終わったら（成功でもタイムアウトでも）、**毎回**状態を取り直して分岐する。`--until` なしの待ちは
`blocked` でも成立するため、成功で戻っても完了とは限らない:

```bash
STATUS=$(python3 <スキルのディレクトリ>/scripts/reviewer_state.py status "$REVIEWER_PANE")
```

- `blocked` → 出力を読んで可能なら回答。人手が必要なら停止してユーザーに伝える。
- `working`（継続中、タイムアウト）→ レビューに時間がかかっている。ペイン出力を読む。
- `idle` / `done` → Phase 3bへ。
- それ以外（`unknown` など） → ペインを目視して確認する。

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase review_wait --source pr-review-loop --round "$ROUND" || true
```

### Phase 3b: 結果の収集

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase review_collect --source pr-review-loop --round "$ROUND" || true
```

エージェントが `done`（または `idle`）に達したらレビュー完了。全内容（レビュー本文＋インラインコメント）はGitHubに投稿済み。以下両方で確認:

1. GitHub（真実の源）:

```bash
gh pr view "$PR" --json reviews,comments
gh api "repos/$OWNER/$REPO/pulls/$PR/comments"
```

2. レビュワーペイン出力（コンテキスト/サマリー用）:

```bash
herdr pane read "$REVIEWER_PANE" --source recent-unwrapped --lines 120
```

画面上の出力だけをレビュー結果として扱うな。GitHub投稿だけが本物。

収集したインラインコメント・レビュー本文中の修正要求のうち、未解決のものの件数を数え、`$FINDINGS_COUNT` として保持する（Phase 4 末尾の工程計測で使う）。

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase review_collect --source pr-review-loop --round "$ROUND" || true
```

工程計測（この判定の直後、Phase 5/6/7のいずれに進む場合も1回だけ実行する。`$VERDICT` には確定した判定を
`approved` / `changes_requested` / `ambiguous` のいずれかでリテラルに入れる（他の `$XXX` 表記と同じ記法。
`<...>` のような山括弧はbashの入力リダイレクト/パイプとして解釈されるため使わないこと）。`$FINDINGS_COUNT` は
Phase 3bで保持した未解決指摘の件数（承認なら0）、`$HEAD_SHA` はレビュー対象のHEAD）:

```bash
command -v ocw-meter >/dev/null && ocw-meter event review.round --round "$ROUND" --verdict "$VERDICT" --findings-count "$FINDINGS_COUNT" --reviewed-head-sha "$HEAD_SHA" --source pr-review-loop || true
```
