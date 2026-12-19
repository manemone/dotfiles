# Phase 1: コンテキスト収集の手順とコマンド

Phase 1（サイクル開始時）に読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

サイクル開始時に1回だけ実行:

**工程計測についての注記（このPhase以降で共通）**: `$ROUND` はシェル変数ではない。本スキルの各コードブロックは独立したBashツール呼び出しとして実行され、シェル変数は呼び出しをまたいで保持されない。`$ROUND` は「エージェントが追跡している現在のレビューサイクル数（1始まり。Phase 7の報告項目にある『レビューサイクル数』と同じ値、安全制約の『6サイクル』のカウントと同じ値）」を指す記法であり、`--round` を実行する際は、この時点のサイクル数をリテラルな整数値として埋めること。`$PR` / `$HEAD_SHA` / `$FINDINGS_COUNT` / `$URL` / `$OCW_RUN_ID` / `$REVIEW_REQUEST`（Phase 2 Step 1 で決めるレビュー指示ファイルの絶対パス）/ `$REVIEWER_PANE` / `$REVIEWER_AGENT` / `$REVIEWER_CMD` も同様に、直前に取得・保持した実際の値をその場でリテラルに埋め込む記法であり、新しいシェル変数を宣言する意味ではない。**特に `$REVIEW_REQUEST` は `herdr agent prompt` などでレビュワーへ渡す文字列の中に入る。** レビュワーのペインは別プロセスでこちらのシェル変数を参照できないため、必ずリテラルな絶対パスとして埋めること。

工程計測（サイクル1周目の開始）:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase pr_create --source pr-review-loop --round "$ROUND" || true
```

1. PR番号、タイトル、URL、base/head ref、stateを取得:

```bash
gh pr view $PR --json number,title,url,baseRefName,headRefName,state
```

取得した `url` は `$URL` として以降で参照する。

PR番号が確定したら、`run_id` を後付けbindする（`OCW_RUN_ID` が環境にある場合のみ。無ければ発行しない。`bind-pr` は `--source` を受け付けないため、同じ情報を汎用の `event pr.bind` で発行し `--source` を明示する）:

```bash
[ -n "${OCW_RUN_ID:-}" ] && command -v ocw-meter >/dev/null && ocw-meter event pr.bind --run-id "$OCW_RUN_ID" --pr-number "$PR" --pr-url "$URL" --source pr-review-loop --idempotency-key "bind:$OCW_RUN_ID:$PR" || true
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase pr_create --source pr-review-loop --round "$ROUND" || true
```

2. 現在のHEAD SHAを取得:

```bash
git rev-parse HEAD
```

この値は `$HEAD_SHA` として、以降このサイクルでレビュー対象とするHEADの参照に使う。

3. 規約docを読む（`CONVENTION_DOCS` が設定されている場合のみ）:

```bash
ls docs/ 2>/dev/null || echo "NO_DOCS_DIR"
```

`CONVENTION_DOCS` にパスが列挙されていればそれらを読む。設定がなく `docs/` が存在する場合は、PR・コードレビュー・レビューコメント・再レビュー・承認・テスト・lintに言及しているdocを探して読む。`docs/` が存在しないか該当docがなければ、このスキルの内蔵規約だけを使う。

**重要**: プロジェクト固有のdocがあればその規約を優先するが、docがないからといって停止しない。スキル内蔵の規約で進行する。
