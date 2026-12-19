# CI の扱いの解決（`CI_GATE` / `CI_SCOPE`）

Phase 0.5 の終わり（PR ごとに `CI_GATE` / `CI_SCOPE` を決めるとき）に読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

### CI の扱いの解決（`CI_GATE` / `CI_SCOPE`）

**宣言が無いリポでは、従来どおり `CI_GATE=before`・`CI_SCOPE=full`**（CI が現HEADで green であることを、
承認の前に full suite の一番強い証拠として使う。黙って弱くならない）。次の2つは**リポ側が `.claude/pr-review.yml`
で宣言したときだけ**効く（値は手元の設定ファイルから
`python3 <スキルのディレクトリ>/scripts/pr_review_config.py declared --file .claude/pr-review.yml` の
`ci_gate` / `child_pr_ci` で読める）。どちらも、PR の base を `gh pr view <PR> --json baseRefName` で取り、
`gh repo view --json defaultBranchRef -q .defaultBranchRef.name` の既定ブランチ名と突合してから決める
（`main` / `master` に固定しない）。**base が既定ブランチなら、宣言があっても `before` / `full` のまま**
（その PR のマージは人間か、宣言のあるリポでは実装側の `pr-review-loop` で、CI を確認する関門が司令官側に無いため）。

- **`ci_gate: after_approval` → `CI_GATE=after`**（承認の前に CI の完了を待たない）。次を**すべて**満たすときだけ:
  1. base が既定ブランチでなく、**かつ起動時の指示で司令官の Herdr ペインが渡されている**
     （傘ブランチ向きの孫 PR など。司令官のペインが渡されていなければ `before` にする。
     マージ前に CI を確認する人がいないまま、人間が「司令官が確認する」と読んでマージするのを防ぐため）。マージは傘の司令官が行い、司令官が
     `umbrella-orchestrator` §2.4 の条件「対象HEAD の必須チェックが green」を確認してからマージするため、
     CI を待つ場所が承認の前から**マージの前**へ移るだけで、確認が消えるわけではない
  2. 現HEADの CI が**赤（failure）でない**。`gh pr checks <PR> --required`（必須の設定が無ければ
     `gh pr checks <PR>`）で failure があれば、宣言があっても承認しない（**CI が既に赤なら承認しない**は残る）。
     まだ走っている・未着手（pending）なら承認してよい
  3. コードのレビューと、手元の関係する検証（変更に直接関係する test / lint）は従来どおり行う
- **`child_pr_ci: narrowed` → `CI_SCOPE=narrowed`**（base が既定ブランチでない PR だけ）。このリポでは、
  そうした PR の CI は関係する範囲に絞って流し、全件は既定ブランチ向きの PR（傘→既定ブランチ）と既定ブランチの
  CI で流れる、という宣言。CI が現HEADで green（証拠1）は**絞った範囲の green で足りる**。ただし全件の
  証拠ではないので、承認文には「絞った CI の green。全件は傘→既定ブランチの CI で確認する」と書く。
  影響の広い変更（依存・共有設定・build 設定）で CI 側が全件の実行に切り替わるかどうかは、リポ側の仕組みが決める
  （このスキルは判定しない）。切り替わらずに広い影響が疑われるときは、従来どおり下の
  「レビュワー自身が full suite を実行する場合」に当たる
- 二つの宣言は独立。`after_approval` だけ、`narrowed` だけの宣言も有効
