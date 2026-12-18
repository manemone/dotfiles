# テストの判断基準（risk-based testing）

テスト不足を finding にする前、レビュー指示ファイルの `{{RISK_BASED_TESTING}}` に貼るときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

## テストの判断基準（risk-based testing）

実装者（Phase 1.5 の自己レビュー）とレビュワー（Phase 2 のレビュー依頼）が**同じ基準**で使う。

テストは「コード・分岐・受け入れ条件」の数ではなく、**外部から意味のある behavior と
現実的な regression risk** を守るために追加する。

### テスト不足を finding にする前に確認すること

以下を**すべて**説明できないものは finding ではない。

1. そのテストが無い場合に逃す、具体的かつ現実的な regression を説明できるか
2. 既存テストではその regression をすでに検出できないか
3. 下位レイヤーの authoritative なテストで保証済みの性質を、上位 caller で再検証していないか
4. implementation detail ではなく、意味のある behavior を検証しているか
5. 新しい example を増やす代わりに、既存 example への assertion 追加や scenario 統合で足りないか

**「テストがあったほうが安心」は finding の理由にならない。**

### 理由にしてはいけない要求

以下を根拠に新しいテストを要求しない。

- 新しい method なので専用 spec が必要
- 新しい branch なので各 branch にテストが必要
- 受け入れ条件が4項目なので4 example 必要
- edge case として思いついたので全部テストする
- private helper ごとにテストする
- 同じ性質を複数の caller から再確認する
- 「念のため」

**受け入れ条件と test example は1対1対応ではない。** 複数の受け入れ条件を1つの scenario で
検証してよい。

### リスク分類

| リスク | 対象 | 方針 |
|---|---|---|
| 高 | 実際に発生したバグの修正 / 削除・上書き・移動・archive・restore / resume・cache・state recovery / hardlink・inode・filesystem 整合性 / データ損失につながる処理 / concurrency / 認証・権限・security / 複雑なアルゴリズム / 外部公開API・CLI・永続化フォーマットの契約 / 後方互換性の重要な境界 | 厚くテストする。regression test を積極的に要求してよい |
| 中 | config 解釈 / validation / 複数component間のintegration | authoritative な unit test を中心にする。必要なら代表的な integration test を1本程度 |
| 低 | 単純な delegation / glue code / private helper / trivial formatter / 単なる値の受け渡し / 下位層で保証された性質を使っているだけの caller | 専用テストをデフォルトでは要求しない |

### edge case の扱い

思いついた edge case をすべてテストするのではなく、**発生可能性 × 影響度 × 既存coverage**
で追加要否を判断する。コード上で安全に処理されており、低リスクで、既存テストで足りるなら
専用 spec は不要。

**「壊れないことを確認する」と「専用テストを足す」は別の判断である。** 確認は必ずやる。
テストを足すかどうかだけをこの基準で決める。

### テスト不足の finding として書くときの作法

テスト不足を finding にする場合、レビューコメントに可能な限り以下を書く
（「finding の判定基準」の「finding として書くときの作法（全 finding 共通）」が
要求する failure scenario を、テスト不足の場合に具体化したもの）。

- 逃す regression（何が、どういう変更で壊れるか）
- なぜ既存 spec では捕まらないか

これが書けない指摘は、そもそも finding ではない。
