# ADR: `permissions.ask` / `deny` を配らず、残す保護を PreToolUse フックへ移す

## ステータス

確定（2026-12-14）。ADR [DOC-2609121719](DOC-2609121719_git-operation-permission-policy.md) の §3.2
（`git push` はグロブが受け持つ）と「`ask` を返す経路はフックに存在しない」を置き換える。ADR
[DOC-2610310315](DOC-2610310315_review-post-write-procedure.md) の、`permissions.ask` で `gh api` の書き換えと
`gh pr comment --edit-last` を確認に落とす決定も置き換える（§4）。

§1〜§4 は `ask` の削除と `git push` の判定、§5 は秘密ファイルの `deny` をフックへ移す決定を扱う。

## 1. 背景と実測

Grok CLI は `~/.claude/settings.json` の `permissions` を読む。Grok を always-approve にしていても、`ask` /
`deny` があるとシェルへの確認が出る。Grok の文書（`22-permissions-and-safety.md`）によれば、ルールがあるときは
**ルールと照合できないコマンドも確認に回る**（`$(...)`・制御構文など。`Read` / `Edit` の `deny` / `ask` が
あれば再帰検索も）。`.claude` のルールの読み込みは Grok の設定では止められない。

2026-12-14 の実測（WSL2、Grok 2.0.21・Claude Code 2.1.346）:

- **Grok のログ**: シェル実行 645 件のうち 241 件で確認が要求された。理由をコマンドの文字列から推定すると、
  構文 106、再帰的な `grep` / `rg` 89、その他 43、`ask` への一致 3。大半はルールに一致したからではなく、
  ルールがあるために出ている
- **設定の切り分け**（`grok --always-approve -p`。`-p` は確認が要るコマンドを拒否する）: `ask` があると
  `$(...)`・`for`・変数渡し・`chmod` が拒否され、`deny` があると再帰 `grep` と変数渡しが拒否された。
  ルールを全部無くすと、PreToolUse フックを足しても全部通った
- **フックの `ask`**: `grok -p` では、フックが `ask` を返したコマンドは実行された
- **Claude の会話記録**（直近30日、Bash 約17万件、ほぼ auto mode）: `ask` への一致は200件強（多い順に
  `chmod * /*`・`rmdir`・`rm -rf /mnt*`・`chmod * ~*`・`sudo`）。人間が断ったのは重複を除いて4件

公式文書によれば、auto mode の分類器は force push・`git reset --hard`・`git clean -fd`・元からあるファイルの
取り返しのつかない削除を標準で止める。一方、作業中のリポへの push は、どのブランチでも原則として確認なしで
通る。`main` / `master` への push の判定だけを残すのはこのため。

## 2. 決定

### 2.1 `permissions.ask` は配らない

`claude/settings.json` から `ask` をキーごと消す。`claude/deploy.sh` が既存の生成物から引き継ぐのは
`permissions.allow` だけなので、デプロイすれば実物からも消える（machine 設定に `ask` を書けば残り、Grok の確認も
戻る）。`defaultMode` は `acceptEdits` のまま。

### 2.2 `main` / `master` への `git push` は `git-guard.sh` が見る

宛先が `main` / `master` と**確定できる** push だけを止める。Claude（`tool_name` が `Bash`）には `ask`、Grok
（`run_terminal_command`）には `deny` を返す。

| 形 | 判定 |
|---|---|
| refspec の宛先（`+` と `refs/heads/` を外したもの）が `main` / `master`。削除（`--delete` / `:master`）を含む | 止める |
| refspec が `HEAD` / `@`、または refspec 無しで、今のブランチの push 先が `main` / `master` | 止める |
| 宛先がそれ以外 | 何も言わない |
| 宛先が変数などで読めない、`--all` / `--mirror`、`--dry-run`、`git` への問い合わせに失敗 | 何も言わない |

今のブランチは、`HEAD` なら現在のブランチ名、refspec 無しなら `@{push}` をローカルに問い合わせて調べる。
同じコマンドの手前に `cd`・`git checkout`・`git switch`・`gh pr checkout` があれば、実行時の場所やブランチが
分からないので何も言わない。

### 2.3 `allow` は傘のマージの手順の形に限る

フックの `allow` はコマンド全体に効く。`ask` が無くなると、`gh pr merge 5 && rm -rf ~/x` を止める層が無い。

**実測（2026-12-14、Claude Code 2.1.346）**: 一時ディレクトリの bare リポと、固定の判定を返すフックで確かめた。

- フックの `ask` は、`acceptEdits` でも auto mode でも確認になる（`claude -p` では拒否され、remote は変わらない）
- フックの `allow` は確認を飛ばし、**auto mode の分類器も呼ばれない**（デバッグログに
  `Hook approved tool use for Bash, bypassing permission prompt`、判定時間はフック無しの約2秒に対して 3ms）

対話の画面での表示は確かめていない。

この結果から、`allow` を返すのは次を全部満たすときだけにする。それ以外は何も言わず、分類器（ほかのモードでは
通常の確認）に任せる。

- `gh pr merge` が1つだけで、判定が「保護ブランチでない」か「宣言あり」
- ほかのコマンドが `cd`、`gh pr view` / `list` / `checks`、`git fetch` / `merge --ff-only` / `log` / `status` /
  `diff`、表示だけのコマンドに収まる（`git -c` などの全体オプション、`--output`、`--upload-pack` は除く）
- コマンドの文字列に `$(`・バッククォート・`${`・`$'`・`<(`・`>(`・`<<`・`((`・`#` のどれも
  無い（引用符の内外を問わず、構文を読む前に外す。読み違えの余地がある入力に `allow` を返さないため）
- ファイルへのリダイレクトが無く（`2>&1` と `/dev/null` は可）、全体を字句解析できた

過去30日の記録では、`gh pr merge` を含むコマンドはほとんどがこの種の連結だった。保護ブランチ向きの `deny` は、
連結の形によらず返す。1つのコマンドに複数の対象があるときは、全部見て `deny` > `ask` > `allow` の強いほうを返す。

### 2.4 字句解析は、引用符をまたぐ行を1つにまとめる

物理行ごとに字句解析すると、複数行のコミットメッセージや `"$(cat <<'EOF' … )"` の本文が素のコマンドに化け、
本文に `git push origin master` と書いただけで止まる。引用符の中の改行では切らず、ヒアドキュメントの本文・
行コメント・行末の `\` を落としてから `shlex` に渡す。

`shlex` に渡すと引用符が外れ、コマンド置換は解釈されない。引用符の内外が分かる段階で次の2つを済ませる。

- リダイレクトは引用符の外にあるものだけを扱う（`--body 'A <a@example.com>'` の `<` は引数）。fd 番号は記号に
  密着した数字だけ（`gh pr merge 5 >log` の `5` は PR 番号）
- `$(…)` とバッククォートの中身は、二重引用符の中でも別の行として同じ判定にかける。置換はサブシェルで動くので、
  中の `cd` はその置換の中の判定だけに効かせる（`git checkout` / `switch` はリポのブランチが変わるので全体に効く）

このフックが防ぐのは AI のうっかりで、わざと隠した操作ではない。読めるようにするのは日常的に書く形（改行・`&&`・
`;`・パイプの連結、引用符、リダイレクト、ヒアドキュメント、コミットメッセージの `"$(cat <<'EOF' … )"`、`V=$(…)` の
次の行のコマンド）までで、珍しい形を読むためのコードは足さない。

## 3. 却下案

- **`ask` を残して数を減らす**: 1件でも残ると、Grok では照合できないコマンドの確認が残る
- **`sudo`・`rm -rf`・force push もフックで止める**: どれを止めるかの決定が無い。Claude では分類器が見る
- **判定できない入力を `ask` に倒す**: 無関係なコマンドまで止まる（DOC-2609121719 §6）

## 4. 弱くなる点

- Grok の always-approve では、`sudo`・`/mnt` 配下の `rm -rf`・force push なども確認なしで通る（分類器が無い）
- Claude でも `git reset --hard`・`git clean`・裸の `git push --force` を名指しで止める層は無くなり、分類器
  （auto mode 以外では通常の確認）に任せる。`acceptEdits` で `allow` 済みの形は確認なしで通る。これらに人間の
  承認が要るという `AGENTS.md` の規則は変わらない
- `gh api` 経由のマージ・ref の更新や削除（`*merge*`・`-X PUT` / `PATCH` / `DELETE`・`--method`）と、
  `gh pr comment --edit-last` を確認に落としていた `ask` 6件（ADR DOC-2610310315）も無くなる。`git-guard.sh` は
  `gh api` を見ないので、`gh api` で `master` を書き換える操作にはフックの歯止めが無い。`allow` に当たらない形は
  分類器（auto mode 以外では通常の確認）に任せるが、`allow` の前置に当たる形は後ろに何を連ねても確認も分類器も
  通らない（`gh api -X POST repos/manemone/…/reviews --input … -X PUT …` や、`gh pr comment … --body-file …
  --edit-last`）。手順の形を守ることだけが歯止めになる
- フックが失敗したとき、python3 が無いとき、Grok で信頼していないフォルダを開いたときは、push の歯止めも無い
- `sh -c` の中、引用符の無いヒアドキュメント本文の中のコマンド置換、変数で組み立てた宛先、`--all` / `--mirror`、git の別名、`cd` のあとの refspec 無しの push は
  素通りする
- 珍しいシェルの形では、後ろの push やマージを見落とす。二重引用符の中の `${x%'"'}` のような引用、`$(…)` 内の
  ヒアドキュメントを `EOF)` で閉じる形、`$(…)#…`、引用符の中の `case` や `$((…) …)`、`$'…\'…'`、
  引用符でなく `\ #` や `\(#` のように `#` を書いた引数より後ろ
- 自前の `.claude/settings.json` に `ask` / `deny` を持つリポでは、Grok の確認が残る

## 5. 秘密ファイルの `deny` をフックへ移す

### 5.1 決定

`claude/settings.json` から `permissions.deny` をキーごと消し、`claude/hooks/secret-guard.sh`（PreToolUse）を足す。
`deny` があるだけで、Grok では再帰検索や変数渡しのコマンドが確認に回るため（§1）。守る範囲は消した24件と同じで、
広げも狭めもしない。Claude でも Grok でも `deny` を返す。

- ファイルツール: 渡されたパス（Grok は `resolvedPath` も）が対象なら止める。名前しか返さない Glob / `list_dir` は見ない
- シェル: 中身を読み書きするコマンドの引数と、リダイレクトの相手だけを見る。文字列として出るだけの形、中身を
  出さない操作（`ls`・`ssh -i`・`source` など）、触るファイルが分からない形には何も言わない
- `cd` のあとの相対パスは、どこを指すか分からないので判定しない（`~` と絶対パスは判定する）
- パスは `..` をたたんだものと、symlink を解決したものの両方で比べる
- 作業ディレクトリ直下の対象は、`cwd` と会話を始めたディレクトリ（`CLAUDE_PROJECT_DIR`。Grok も全フックに渡すと
  ドキュメントにある）の両方を基準に比べる。`cwd` は会話の中の `cd` に付いて動くため

### 5.2 字句解析の共有

`git-guard.sh` の字句解析を `claude/hooks/shell_lex.py` に出し、2つのフックが使う。`$HOME` に symlink するのは
`.sh` だけで、フックは実体の隣から読む。読めなければ何も言わない。

シェルの呼び出しは、守る対象の字面（`.env`・`.ssh` など）が入力に無ければ python を起動しない。ファイルツールは、
名前に字面が出ない symlink も見るので常に起動する。

`claude/hooks/` のフックは python を `-I` で起動する。付けないと、開いているリポの `json.py` などを標準ライブラリの
代わりに実行する。`secret-guard.sh` は `Write` の本文を受けるので、入力を引数でなく stdin で渡す。

### 5.3 Grok の実測（2026-12-14、Grok 2.0.21）

記録用のフックで確かめたファイルツールの名前と入力は、`read_file`（`target_file`）、`search_replace` / `write` /
`Delete`（`file_path`）、`grep`（`path`）。`resolvedPath` も付く。

仮の `HOME` に `--only claude` でデプロイし（学習済みの `allow` と machine 設定の写しを含む。machine 設定の
`deny` は空のリスト）、`grok --always-approve -p` で確かめた。

- §1 で拒否された5つの形（`$(...)`・再帰 `grep`・`for`・変数渡し・`chmod`）は全部実行された
- ダミーの `.env` と `~/.ssh/` のファイルは、シェル・読み取り・編集・検索のどれでも `secret-guard` が拒否した
- bare リポの `master` への push は `git-guard` が拒否し、`echo .env >> .gitignore` は実行された

### 5.4 弱くなる点

- フックが失敗したとき、python3 が無いとき、Grok で信頼していないフォルダを開いたときは、秘密ファイルの保護が無い
- `python -c`・`sh -c`・`xargs`・`find -exec`・`git show` / `git diff`、一覧に無いコマンド、変数で渡したパス、
  `cd` のあとの相対パス、ワイルドカードやブレース展開（`.env*`・`.{env}`）は素通りする
- パスを指定しない検索（`grep -r x .`、`path` の無い Grep ツール）は、対象のファイルの中身も返しうる
- シェルでは、名前に守る対象の字面が無い symlink 経由の読み書きは素通りする
- 珍しいシェルの形の見落としは §4 と同じ
