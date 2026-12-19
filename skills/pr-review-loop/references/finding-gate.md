# finding の判定基準（general finding qualification gate）

finding を書く・判定する前、レビュー指示ファイルの `{{FINDING_GATE}}` に貼るときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

## finding の判定基準（general finding qualification gate）

実装者（Phase 1.5 の自己レビュー）とレビュワー（Phase 2 のレビュー依頼）が**同じ基準**で使う。

レビューで気づいたことは、まず**「そもそもこれは finding か」**を判定する。finding と認定した
ものの扱いは従来どおり厳格（全件 blocking、全件修正要求）である。変わるのは**入口だけ**であり、
finding 認定後の厳格さではない。

### blocking finding にしてよいもの

次のいずれかを**具体的に説明できる**もの。

- correctness の不具合
- user-visible behavior / CLI contract / API contract の誤り
- safety / security / permission / data integrity / 破壊的操作の危険
- 後方互換性の破壊
- 実際に誤操作を誘発するドキュメント不整合
- 将来の現実的な不具合につながる maintainability problem
- scope violation / 責務の誤配置（無関係変更の混入を含む）
- テスト不足のうち、risk-based testing の入口判定（テスト不足の判定基準）を通過したもの

maintainability を理由にする場合は、**「この状態だと、どんな将来変更で、どう壊れるのか」**を
具体的に説明できること。説明できるなら blocking finding でよい。

例（いずれも blocking finding にしてよい）:

- カテゴリ定数を3箇所目に複製しており、カテゴリ追加時にこの機能だけ silent miss する
- 同じ表示フォーマットが2箇所に複製され、片方だけ変更される現実的な divergence がある

### blocking finding にしないもの（pure nit）

具体的な correctness / safety / 意味のある maintainability risk を説明できない、純粋な nit。

- コメントの折り返し幅が不揃い
- コメントの1行だけ短い
- 動作・理解・保守性に実害のない表面的な表現差
- formatter / linter も問題にしない単なる好み
- どちらでも意味が変わらない軽微な命名の好み
- 「こっちの方がきれい」「統一感のため」「自分ならこう書く」

これらは finding に昇格させない。**原則として GitHub へ修正要求として投稿もしない。**
ユーザーが明示的に「nit も全部出して」と依頼した場合だけ別扱いとしてよい。

### 「伏せる」と「finding ではない」は別

- substantive な問題を、ラウンドが増えるのを嫌って伏せることは**禁止**。
- この gate を通らない nit は、伏せているのではなく、そもそも finding ではない。
- actual bug / safety / data loss / security / 後方互換性の問題は、**後続ラウンドで気づいた
  としても必ず出す。**

**「nit を blocking にしない」を「小さいバグなら無視してよい」に変形してはいけない。**
バグは1行でも finding である。

### 後続ラウンド（ラウンド2以降）の新規 finding 閾値

再レビューでは、まず前回レビュー対象SHAと現HEADの差分を確認する。新規 finding は次の
どちらかに限る。

1. 今回の修正差分によって**新しく導入された** substantive problem
2. 前回見落としたが、この gate を**明確に通る** substantive problem

コメントの折り返し・空白・cosmetic formatting・表面的な言い回し・実害を説明できない軽微な
style を、後続ラウンドで新規 blocking finding として出してはいけない。**pure nit 1件のために
レビューラウンドを1回増やすことは、レビュー品質ではなく浪費である。**

ただし「前回見落としたからもう言えない」というルールにはしない。actual defect は後からでも出す。

### finding として書くときの作法（全 finding 共通）

blocking finding には、**failure scenario**（どの入力・状態で → 何が起き → 利用者
（ユーザー・呼び出し側・将来の変更者）から何がどう見えるか、の具体的な連鎖）を書く。
**failure scenario を書けない指摘は、そもそも finding ではない。**

maintainability を理由にする finding では、「どんな将来変更で → どう壊れ → 何が
見えるか」という連鎖になる（「blocking finding にしてよいもの」で要求している
maintainability の説明を、記載様式として具体化したもの）。

例:

- 空文字列を設定 → 「値が空でなければ」というチェックは空文字列を真として通過 →
  デフォルト値の解決処理に空文字列がそのまま渡る → 存在チェックはカレント
  ディレクトリを指すため通過してしまう → 呼び出し先が誤った値を受け取り、
  意味の分からないエラーで失敗する → 利用者は根本原因を辿れない
- 将来のリファクタで、正規表現マッチとその結果を参照する処理の間に別の処理が
  挟まる → 参照している結果が別のマッチにすり替わる → 対象範囲の境界がずれる →
  誤った範囲が処理対象になる → 出力全体が無効な結果になる

テスト不足の finding における「逃す regression（何が、どういう変更で壊れるか）」
（「テスト不足の finding として書くときの作法」参照）は、この failure scenario を
テスト不足の場合に具体化したものであり、両者は矛盾しない。
