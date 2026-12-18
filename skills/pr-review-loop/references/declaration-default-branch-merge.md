# 既定ブランチへのマージの宣言（`DEFAULT_BRANCH_MERGE`）の読み方

Phase 7 手順5で base が既定ブランチと確定したときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

### 既定ブランチへのマージの宣言（`DEFAULT_BRANCH_MERGE`）

**宣言が無いリポでは、従来どおり既定ブランチ向きの PR を AI はマージしない**（承認後に人間へ依頼して止まる。
Phase 7 手順5）。dotfiles 自身は宣言しない。宣言は、そのリポの `.claude/pr-review.yml` の先頭の階層（インデント無し）に
`default_branch_merge: auto` と書かれたときだけ有効で、キーが無い・値が `auto` 以外・ファイルが無い・形が違うはすべて宣言なし。
この解決は、Phase 7 手順5で base が既定ブランチと確定した PR についてだけ行う（それ以外の PR では読まない）。

**読む版は、作業ツリーでも PR の head でもなく、PR の base ブランチのリモート上の版**（作業ツリーや head から読むと、
同じ PR の中で宣言を足して自分でマージできてしまうため）。次のコマンドで読む。`<owner>/<name>` と base は
**PR があるリポのもの**を `gh pr view <PR番号> --json baseRefName,url` から取る（他リポの PR で cwd のリポを読まない）。
**このコマンドの中（`grep` のパターンなどを含む）にキー名を書かない。** 承認ダイアログが出る条件にコマンド文字列の
`merge` が含まれるため（実行ファイルの名前が `pr_review_config.py` なのも同じ理由）。実行ファイルが
PR のあるリポ・base を `gh pr view` から取り、base の版を読んで JSON を返す:

```bash
python3 <スキルのディレクトリ>/scripts/pr_review_config.py declared <PR番号> [-R <owner/name>]
```

`default_branch_merge` が `true` のときだけ宣言あり。HTTP 404（ファイルが無い）は宣言なし（`fetched: false`）。
取得に失敗した（権限・ネットワーク・タイムアウト）ときも宣言なしとして
扱い、人間に依頼する従来の経路へ進む。出力が読めない・終了コードが0でないときも宣言なし。設計と理由は ADR DOC-2611261545_default-branch-merge-opt-in。
