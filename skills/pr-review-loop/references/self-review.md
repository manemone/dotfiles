# Phase 1.5: PR提出前の自己レビューの手順

Phase 1.5 で自己レビューをするときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase self_review --source pr-review-loop --round "$ROUND" || true
```

### なぜ必要か

レビュワーと同じ AI なのに、実装者が実装していたときの見方のままだとエッジケースに気づけない。
レビュワーは「どこが壊れるか」を探して読むから気づける。実装者も提出前に、壊れる箇所を探す見方に切り替えれば、
レビュワーが見つけるはずの問題の大半は事前に修正できる。

### 手順

1. **コードを客観的に読む**: 自分が書いたコードを、**他人が書いたものとして**読む。
   すべての行に「これはなぜ必要なのか」「これが失敗したらどうなるか」を問いかける。

2. **レビュワーと同じ7次元でチェックする**（レビュー指示と同じ基準）:
   - **正当性**: 計画書・プロンプトの指示を全部実装したか
   - **エッジケース**: 空/nil/異常入力/並行実行/権限不足で壊れないか。
     壊れるなら修正する。**壊れないことの確認と、そこに専用テストを足すかは別の判断**
     （「テストの判断基準（risk-based testing）」の edge case の扱いに従う）
   - **テスト**: 意味のある behavior と現実的な regression risk が守られているか。
     **新規動作すべてに専用 spec を足すことではない**
     （「テストの判断基準（risk-based testing）」に従う）
   - **無関係変更**: diff に紛れ込んだゴミがないか
   - **後方互換性**: 既存の挙動を壊してないか
   - **保守性**: 命名・責務・エラー処理は適切か
   - **スタイル**: lintが通っているか。**lint / formatter が問題にしない表面的なスタイルは
     finding ではない**（「finding の判定基準（general finding qualification gate）」に従う）

   自分のコードに対しても同じ gate を使う。pure nit は修正が安ければ修正してよいが、
   PR説明の「レビュワーに特に見てほしい点」に挙げて往復の材料にしない。

3. **コードを実行して確認する**（コマンドが設定されている場合のみ）:
   ```bash
   command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase lint_test --source pr-review-loop --round "$ROUND" || true
   # LINT_CMD が設定されていれば実行
   # TEST_CMD が設定されていれば実行（pre-push フックが full suite を流すリポは対象を絞った実行だけ。全件は push で流れる）
   command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase lint_test --source pr-review-loop --round "$ROUND" || true
   ```

4. **自分で見つけた問題は、レビュー前に自分で修正する。**
   レビュワーに指摘させるな。指摘される前に潰せ。

5. **PR説明文に自己レビュー結果を明記する**:
   ```
   ## 自己レビュー
   - 正当性: 計画書の全項目を実装済み
   - エッジケース: nil/空入力/再実行を確認
   - テスト: XX examples, 0 failures
   - 無関係変更: なし
   ```

6. **PR の本文・コミットメッセージに、人間の発言の逐語と非公開の名前が入っていないか点検する**:
   PR を作る前、本文を直す前に、本文とコミットメッセージを自分で読み、意味で判断する（語の照合では、
   違う書き方をされるとすり抜けるので頼らない）。見つけたら要点を自分の言葉で書き直し、名前は出さない言い方にする。
   人間の発言はリポジトリと PR の履歴に残り続け、公開のリポジトリなら外から読め、あとから消せない。


工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase self_review --source pr-review-loop --round "$ROUND" || true
```
