# 計画書: 権限の ask / deny ルールを無くし、残す保護をフックへ移す

傘ブランチ: `permission-rules-cleanup`
ターゲット: `master`

## 概要

Grok CLI は `~/.claude/settings.json` の `permissions` を読む。そのため Grok を always-approve にしていても、
dotfiles が配る `ask`（63件）と `deny`（24件）のせいで、権限の確認が頻繁に出る。ルールを配布物から無くし、
残す保護だけを PreToolUse フックへ移す。

1. **`main` / `master` への `git push` を `git-guard.sh` で見て、`permissions.ask` を全部消す（孫1）**
2. **秘密ファイルの保護を新しいフックへ移し、`permissions.deny` を全部消す。Grok で確認が出ないことを確かめる（孫2）**

> 本計画書は、相談の会話から渡された引き継ぎブリーフ（一時ファイル。転記後に削除済み）を material として司令官が
> 起草した。必要な内容は転記済みで、以降はこの計画書が正典である。

## 孫ブランチ進捗

| 孫 | ブランチ | 内容 | 状況 |
|---|---|---|---|
| 1 | `prc-01-push-guard` | `git-guard.sh` に `main` / `master` への `git push` の判定を足し、`permissions.ask` を消す。ADR | ✅ PR #274 マージ済 |
| 2 | `prc-02-secret-guard` | 秘密ファイルのフックを足し、`permissions.deny` を消す。Grok で切り分けを取り直す | ✅ PR #275 マージ済 |

依存: 孫2 は孫1 のマージ後に spawn する（どちらも `claude/settings.json`・`claude/README.md`・`AGENTS.md`・
`tests/deploy_smoke.sh`・同じ ADR を触り、孫2 は孫1 が触る `git-guard.sh` の字句解析を使う）。

分け方の理由: 1本でも収まる規模だが、孫1 は push の宛先の読み取り、孫2 は触るファイルの読み取りで、誤検知と
取りこぼしの例が別になる。どちらの孫も「フックを足す」と「対応するルールを消す」を同じ PR に入れるので、保護の無い
期間はできない。Grok の確認が消えるのは、両方そろってデプロイしたあとである。

## ワークスペースラベル

接頭辞は `ocw label-prefix`（dotfiles では `dotfiles`）。

- 傘: `dotfiles :: 権限確認の整理`
- 孫1: `dotfiles :: 権限確認の整理 孫1 pushの判定とask削除`
- 孫2: `dotfiles :: 権限確認の整理 孫2 秘密の保護とdeny削除`

## 背景1: 問題意識（要約）

持ち主は Grok を always-approve で使っているが、Claude 向けの `ask` ルールのせいで権限の確認が頻繁に出て、作業が進まない。
Claude の側でも、auto mode では分類器が判定するので、今の `ask` ルールに意味があるかどうかから見直したい。

## 背景2: 人間が確定させた決定事項（覆さないこと）

相談の AI が、弱くなる点と一緒に次の方針を示し、人間が承認した。

1. `claude/settings.json` の `permissions.ask` を全部消す
2. `main` / `master` への `git push` は `claude/hooks/git-guard.sh` で見る。Claude では確認（ask）、Grok では拒否（deny）
3. 秘密ファイルの `permissions.deny`（`Read` / `Edit`）をフックへ移す。ファイルツールとシェルの両方で、
   `~/.ssh`・`~/.aws`・`.env` などを拒否する
4. ADR・`AGENTS.md`・README・テストを更新する
5. 傘ブランチで進める

人間に示した、弱くなる点:

- Grok の always-approve では、`sudo` や `/mnt` 配下の `rm -rf` も確認なしで通る（Grok に分類器は無い）。怖いものだけ
  フックの拒否に足せることは伝えてあるが、どれを足すかは決まっておらず、足せという指示も無い
- フックが失敗したときや、Grok で信頼していないフォルダを開いたときは、秘密ファイルの保護が効かない。
  Claude でも `deny` ルールより確実さは落ちる
- 自前の `.claude/settings.json` で `Bash` の `deny` を持つリポでは、Grok の構文由来の確認が残る

## 背景3: 既存の仕組み（master `1150d58` 時点）

- Grok 付属の文書（`~/.grok/docs/user-guide/22-permissions-and-safety.md`）によれば、always-approve でもデーモン経路では
  シェルへの `ask` が効き、**ルールと照合できないコマンドも確認に回る**
  - `Bash` の制限があるとき: `$(...)`・バッククォート・サブシェル・`&`・制御構文
  - `Read` / `Edit` の `deny` / `ask` があるとき: 再帰検索など、触るファイルが分からないコマンド
- 同じ文書によれば、`[compat.claude]` の設定や `/import-claude` では `.claude` の `deny` / `ask` の読み込みは止まらない。
  止めるには `.claude` のファイルからルールを消すしかない。`allow` は `deny` / `ask` を上書きできない
- `claude/hooks/git-guard.sh` は、見ているのが `gh pr merge` の base だけ。Grok のシェルのツール名
  `run_terminal_command` は既に判定対象。`git push` は `permissions.ask` のグロブが受け持つ（ADR DOC-2609121719 §3.2）
- `git-guard.sh` は、base が保護ブランチでないと分かると `allow` を返す。**フックの `allow` はコマンド全体に効く。**
  今は連結された `rm -rf ~/x` や `git push origin master` を `permissions.ask` が止めているが、`ask` を消すとその層が無くなる
- 過去30日の Claude の会話記録では、`gh pr merge` を含む Bash 約740件のうち、単独に近い形はわずかで、ほとんどが
  `cd`・`tail`・`gh pr list` / `view`・`git fetch`・`git merge`・`git log` などとの連結だった（傘のマージの手順そのもの）
- `claude/deploy.sh` は、既存の `~/.claude/settings.json` から `permissions.allow` だけを引き継ぐ。`ask` / `deny` は
  配布物と machine 設定だけから作るので、配布物から消せばデプロイ後の実物からも消える
- `permissions` の `ask` / `deny` に触れている文書とテスト: `AGENTS.md`（最重要ルールの `git-guard.sh` の説明）・
  `claude/README.md`（§3 の表・§3.5・保全の説明）・`grok/README.md` §3.1・ADR DOC-2609121719 / DOC-2612040101 /
  DOC-2612130308・`tests/deploy_smoke.sh` のシナリオ10b・`tests/git_guard_test.sh`・`git-guard.sh` の先頭コメント

## 背景4: 実測（2026-12-14、Linux〈WSL2〉、Grok 2.0.21・Claude Code 2.1.346）

### 4.1 Grok のログ

シェル実行 645 件のうち 241 件で確認が要求された（ログ上の要求は 274 件。33 件はコマンドと突き合わせられず）。理由は
コマンドの文字列に正規表現を当てた推定で、`$(...)`・制御構文などの構文 106、再帰的な `grep` / `rg` 89、その他（変数で
パスを渡すなど）43、`ask` に一致 3。**確認のほとんどは、ルールに一致したからではなく、ルールがあるせいで照合できない
コマンドまで確認に回るために出ている。**

### 4.2 設定の切り分け

`HOME` を仮のディレクトリ、`GROK_HOME` を実物にした `grok --always-approve -p`。`-p` は確認が要るコマンドを拒否するので、
× は拒否されたもの。

| 設定 | `echo "$(date)"` | `grep -rn x .` | `for` ループ | `P=a.txt; cat "$P"` | `chmod +x /tmp/…` |
|---|---|---|---|---|---|
| ask + deny（今のまま） | × | × | × | × | × |
| deny だけ | ○ | × | ○ | × | ○ |
| deny の `Edit` だけ | ○ | × | ○ | × | ○ |
| ask だけ | × | ○ | × | × | × |
| ルールなし | ○ | ○ | ○ | ○ | ○ |
| ルールなし + 試作の PreToolUse フック | ○ | ○ | ○ | ○ | ○ |

- 試作のフック（matcher `Bash|Read|Edit|Write`。`tool_input` にダミーの秘密パスを含めば `deny`）は、`cat` も Grok の
  読み取りツールも拒否できた。Grok の入力は、シェルが `tool_name: run_terminal_command` / `tool_input.command`、
  読み取りが `read_file` / `tool_input.target_file`
- フックが `ask` を返したコマンドは、`grok -p` では**実行された**（対話の Grok では試していない）。
  Grok で push を `deny` にするのはこのため

### 4.3 Claude の会話記録（直近30日、Bash 約17万件、ほぼ全部 auto mode）

- `ask` に一致したのは200件強（引用符とヒアドキュメントを除いて区切った推定）。多い順に `chmod * /*` 76、`rmdir *` 60、
  `rm -rf /mnt*` 35、`chmod * ~*` 13、`sudo *` 11、`dd *` 10、`rm -r ~*` 10
- 人間が断ったのは重複を除いて4件。理由は記録から分からない。待ち時間は中央値で約23秒（114件。実行時間を含む）
- 公式文書（`https://code.claude.com/docs/en/permission-modes.md` / `permissions.md`）によれば、auto mode でも内容を指定した
  `ask` は必ず確認になる。分類器は force push・`git reset --hard`・`git clean -fd`・元からあるファイルの取り返しのつかない
  削除を標準で止める。一方、作業中のリポへの push は、どのブランチでも原則として確認なしで通る。
  `main` / `master` への push の判定だけを残すのはこのため

### 4.4 未確認のまま残っていること

- フックが `ask` を返したときの、Claude の auto mode と `acceptEdits` での動き（孫1 が確かめる）
- フックの `allow` が分類器も省くか（ADR DOC-2609121719 §3.5 でも未検証。孫1 が確かめる）
- Grok の編集ツール・検索ツールの `tool_name` と入力の形（孫2 が確かめる）
- 実際の `settings.json` のフック一式と `permissions.allow` を付けた状態の Grok（孫2 が確かめる）。4.2 の「ルールなし」に
  `allow` が入っていたかは分からない。`allow` が残るだけでも確認が出るなら、人間の判断が要る
- 対話の TUI、信頼していないフォルダの対話、起動中の Grok が設定をいつ読み直すか（デプロイ後に人間が見る。できる範囲で孫2）

## 関係するリポ

傘のリポ（dotfiles、既定ブランチ `master`）のみ。

## 決定的な制約（孫は全部守ること）

- dotfiles の `AGENTS.md` の最重要ルール。`master` への反映は人間だけ。孫は承認されてもマージしない
- deploy スクリプトを実 `$HOME` に対して実行しない（`--dry-run` は可）。実 `$HOME` の `~/.claude`・`~/.grok` の設定を
  書き換えない。効果が出るのは人間が指示してデプロイしたあとになる
- **フックは、確定できたときだけ止める。判定できない入力には何も言わない。** 判定できない入力を `ask` に倒すフックは
  一度作って破棄している（無関係なコマンドまで止めた。ADR DOC-2609121719 §6）
- **傘ブランチ・孫ブランチへの push（`--force-with-lease`・`--delete` を含む）を止めない。** 傘の無人運転が止まる
- `permissions.ask` / `deny` を配布物に1つも残さない。1つでも残ると Grok の確認が残る。確かめるのは配布物だけでなく、
  machine 設定とマージした後の `settings.json`（今の machine 設定は `ask` 無し、`deny` は空）
- `defaultMode` は `acceptEdits` のまま変えない。auto mode を使わないマシンでの動きも確かめる
- 実物の秘密ファイルを読まない・テストに使わない。`HOME` を一時ディレクトリに向け、ダミーのファイルで確かめる
- push の動作確認は、一時ディレクトリに作った bare リポを remote にして行う。実物の remote の `master` へは、
  止まるはずの確認でも push しない
- 一時リポで `git` を使うテストは、冒頭で `GIT_DIR` などの `GIT_*` を環境から落とす。`git commit` の pre-commit フックから
  動くと `GIT_DIR` を引き継ぎ、一時リポ向けの `git` が実物のリポを操作する（孫1 で起きた。進行記録）
- linter の抑制や設定の緩和をしない。`git stash` は使わない
- dotfiles は公開リポである。非公開のリポの名前・ホスト名・個人のパスを、計画書・PR・コミット・文書・テストに書かない
- 人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない
- 権限を弱める編集は auto mode の分類器に止められることがある。止められたら別の手段で回避せず、司令官に知らせる

## スコープ外

- 他のリポの `.claude/settings.json` の変更
- Grok の `ui.permission_mode = "always-approve"` の変更
- `autoMode` の規則と `permissions.allow` の見直し
- `sudo`・`rm -rf`・force push など、`main` / `master` への push 以外の操作をフックの拒否に足すこと（背景2）

## 必須の検証ステップ（AGENTS.md「コミット前の必須ステップ」と DOC-2610150520。省略しない）

- `pre-commit run --files <変更したファイル>`
- `tests/git_guard_test.sh`（孫2 は新しいフックの `tests/secret_guard_test.sh` も）
- `tests/deploy_smoke.sh` と `./deploy-all.sh --dry-run`
- `docs/` の新規ファイルは `DOC-DOCID_PLACEHOLDER_<名前>.md` で作り、`./tools/doc-id/doc-id assign <path>` で採番して
  `./tools/doc-id/doc-id verify` を通す

テストは DOC-2610150520-a に従い、現実的な regression を防ぐものだけを足す。

## 設計1: push の判定と ask の削除（孫1）

司令官の案。実測で前提が崩れたら、変える前に司令官に知らせる。

### 何を push 先とみなすか

`git-guard.sh` の既存の字句解析（行ごとのトークン化・ヒアドキュメント本文の除去・コマンド位置の判定）をそのまま使い、
コマンド位置の `git`（`-C <dir>`・`-c <k=v>` などの全体オプションは読み飛ばす）`push` を探す。値を取るオプション
（`-o`・`--push-option`・`--receive-pack`・`--exec`・`--repo`）を読み飛ばし、最初の位置引数を remote、残りを refspec とする。

| 形 | 判定 |
|---|---|
| refspec の宛先（先頭の `+` を外し、`:` があればその右、`refs/heads/` を外したもの）が `main` / `master` | 止める |
| `--delete` / `-d` / `:master` で `main` / `master` を消す | 止める |
| refspec が `HEAD` / `@`、または refspec 無しで、今のブランチの push 先が `main` / `master` と分かる | 止める |
| 宛先がそれ以外（`master:feature`、名前の一部に `main` を含むブランチも） | 何も言わない |
| 変数やコマンド置換で宛先が読めない、`--all` / `--mirror`、`--dry-run` / `-n`、`git` の問い合わせに失敗 | 何も言わない |

- refspec 無しの push 先は、payload の `cwd`（`-C` があればそちら）で `git rev-parse --abbrev-ref '@{push}'` などローカルの
  問い合わせだけで調べる。**同じコマンドの手前に `cd`・`git checkout`・`git switch` があるときは、実行時の場所や
  ブランチが分からないので何も言わない**
- 止めるときの返し方は、`tool_name` が `Bash`（Claude）なら `ask`、`run_terminal_command`（Grok）なら `deny`。
  理由の文に、push 先と「`main` / `master` への push は人間が行う」ことを書く
- 速い経路（対象の字面が無ければ python を起動せず抜ける）は残し、`git` と `push` の字面を足す

### 判定の合成

1つのコマンドに `gh pr merge` と `git push` の両方がありうる。最初に見つけたもので返さず、全部見て `deny` > `ask` > `allow` で
強いほうを返す（`gh pr merge 5 && git push origin master` が `allow` になってはいけない）。

### `allow` を返す範囲

`ask` が無くなると、`gh pr merge 5 && rm -rf ~/x` を止める層が無くなる（背景3）。`allow` を返すのは、`gh pr merge` が1つだけで、
ほかの区切りが傘のマージの手順で使うもの（`cd`、`gh pr view` / `list` / `checks`、`git fetch` / `merge --ff-only` / `log` /
`status` / `diff`、`tail`・`head`・`cat`・`grep`・`cut`・`echo` などの表示）だけのときに絞る。それ以外は何も言わない
（auto mode では分類器、ほかのモードでは通常の確認に任せる）。リダイレクトでファイルに書く形とコマンド置換を含む形も
`allow` にしない（`2>&1` と `/dev/null` は可）。保護ブランチ向きの `deny` は、連結の形によらず今のまま。
**先に 4.4 の「フックの `allow` が分類器も省くか」を確かめ、省かないなら絞る必要があるかを司令官に相談する。**

### どこまで読むか（2026-12-14 追加。孫2 にも当てはまる）

このフックが防ぐのは AI のうっかりで、わざと隠した操作ではない。シェルの構文を正確に読むことは目標にしない
（初版のフックはその方向に膨らんで729行になり、破棄した。ADR DOC-2609121719 §6）。

- **`allow` は読み違えの余地がある入力に返さない。** コマンドの文字列に `$(`・バッククォート・`${`・`$'`・`<(`・`>(`・`<<`・`((`・
  `#` のどれかがあれば、引用符の内外を問わず、構文を読む前に `allow` の候補から外す
- **止める側で読めるようにするのは、AI が日常的に書く形まで。** 改行・`&&`・`;`・パイプでの連結、引用符、リダイレクト、
  ヒアドキュメント、`git commit -m "$(cat <<'EOF' … EOF` 改行 `)" && git push …`、`V=$(…)` や `V="$(…)"` の次の行のコマンド
- それ以外の珍しい形（`${…}` のパターンの中の引用符、`EOF)"`、`$(…)#…`、引用符の中の `case` や `$((…) …)`、`$'…\'…'` など）で
  見落とすのは、受け入れる残余リスクとして ADR に書く。読めるようにするためのコードを足さない
- 旧版の `git-guard.sh` が `deny` にしていた日常的な形を、見落とすようにはしない
- `allow` の条件を上のように簡単にしたことで要らなくなった解析のコードは消す

### ルールと文書

- `claude/settings.json` の `permissions.ask` を、キーごと消す
- 新しい ADR を1本足す（`ask` / `deny` を配らない理由、4.1〜4.3 の実測、push の判定、`allow` の範囲、弱くなる点）。
  秘密ファイルの節は孫2 が足す。ADR DOC-2609121719 は §3.2 と「`ask` を返す経路は存在しない」を新しい ADR に
  置き換えたと書き、ステータスを直す。本文は書き換えない（当時の判断の記録として残す）
- `AGENTS.md` の最重要ルールの `git-guard.sh` の説明、`claude/README.md`、`git-guard.sh` の先頭コメントを新しい仕組みに
  合わせる。`AGENTS.md` は芯だけにして太らせない（DOC-2610150522）。`git reset --hard`・`git clean`・裸の
  `git push --force` に人間の承認が要るという規則そのものは変えない（機械的な歯止めが無くなる点だけを書く）
- `tests/deploy_smoke.sh` シナリオ10b の、配布物の `ask` が残ることを見ている箇所を直す。手で足された `ask` が
  デプロイで消えることの確認は残す

## 設計2: 秘密ファイルの保護と deny の削除（孫2）

司令官の案。実測で前提が崩れたら、変える前に司令官に知らせる。

### 守る対象

今の `permissions.deny` 24件と同じ範囲にする（広げない・狭めない）。

- 作業ディレクトリからの相対: `.env`・`.env.*`・`secrets/` 配下・`config/master.key`・`config/credentials*.yml.enc`
- ホーム: `~/.ssh/`・`~/.aws/`・`~/.config/deepseek/`・`~/.config/opencode/`・`~/.config/gh/` の配下、`~/.git-credentials`・`~/.netrc`

パスは `~`・`$HOME`・`${HOME}` を展開し、payload の `cwd` を基準に絶対パスへ直して比べる。`..` をたたんだものと、symlink を
解決したものの両方で見る。

### どの操作を止めるか

新しいフック `claude/hooks/secret-guard.sh` を `PreToolUse` に足す。Claude でも Grok でも `deny` を返す。

- **ファイルツール**: Claude の `Read`・`Edit`・`Write`・`MultiEdit`・`NotebookEdit`・`Grep`、Grok の `read_file` と編集・検索の
  ツール（名前と入力の形は先に実測する）。渡されたパスが守る対象なら止める
- **シェル**: ファイルの中身を読み書きするコマンド（`cat`・`head`・`tail`・`less`・`grep`・`rg`・`sed`・`awk`・`jq`・`diff`・
  `base64`・`cp`・`mv`・`tee` など）の引数のファイルと、リダイレクト（`<`・`>`・`>>`）の相手が、守る対象なら止める

止めない形（誤検知の代表）:

- パスが文字列として出るだけの形: `echo .env >> .gitignore`、`git commit -m "~/.ssh の扱い"`、`grep -n '.env' .gitignore` の
  検索語、ヒアドキュメントの本文
- 中身を出さない操作: `ls ~/.ssh`、`ssh -i ~/.ssh/<鍵> <ホスト>`、`git check-ignore .env`、`test -f .env`、`source .env`
- 触るファイルが分からない形: 変数で渡したパス、`grep -r x .`、`python -c …`、`cd ~/.ssh && cat <名前>`

### 字句解析の共有

孫1 が `git-guard.sh` の字句解析を作り直した（ADR DOC-2612140118 §2.4）。コマンドの文字列を区切りごとの語とリダイレクトに
分けるまでの部分（`scan`・`scan_span`・`heredoc_at`・`lex`・`split_redirects`・`parse_command`・`program_words` など）を
`claude/hooks/` の python ファイルに出し、両方のフックから使う。解析そのものは作り込まない。読める書き方の範囲は設計1
「どこまで読むか」と同じで、珍しい形で見落とすのは受け入れて ADR に書く。`$HOME` へは `.sh` だけを symlink し、python 側はフックの実体のパス（`os.path.realpath`）から隣のファイルを
読む。作業ツリーと世代ディレクトリに `__pycache__` を作らない（`sys.dont_write_bytecode`）。読み込めないときは何も言わずに
抜ける。`tests/git_guard_test.sh` がそのまま通ることを、切り出しで動きが変わっていないことの証拠にする。

### ルール・配線・文書

- `claude/settings.json` の `permissions.deny` を、キーごと消す。`hooks.PreToolUse` に新しいフックを足す。フックは全部の
  対象ツールで走るので、`git-guard.sh` と同じく対象の字面が無ければ python を起動せずに抜ける
- `claude/deploy.sh`・`shared/helpers.sh` の `links_for_tool()`・`tests/deploy_smoke.sh`・`.pre-commit-config.yaml`（新しいテストを
  `git-guard-test` と同じ形で足す）を合わせる
- 孫1 の ADR に秘密ファイルの節を足す。`claude/README.md`・`grok/README.md` §3.1・`AGENTS.md`、ADR DOC-2612040101 と
  DOC-2612130308 の permissions に触れている箇所を合わせる。README に「`ask` / `deny` を machine 設定に1つでも足すと Grok の
  確認が戻る」と書く

### Grok での確かめ方

背景4.2 と同じ方法で、変更後の `settings.json`（`allow` とフック一式を含む、machine 設定とマージした形）を仮の `HOME` に置き、
4.2 の5つのコマンドが全部通ること、ダミーの秘密ファイルを読み取りツールとシェルの両方で読めないこと、bare リポの `master` への
push が拒否されることを確かめる。Grok の使用量を少し使うので、回数は必要な分だけにする。

## 進行記録

- 2026-12-14: 計画書を起草。司令官がブリーフに加えて決めたのは、孫を2本にすること、refspec 無しの push も今のブランチから
  判定すること、`gh pr merge` の `allow` の範囲を絞ること、秘密ファイルの範囲を今の24件から変えないこと
- 2026-12-14: 孫1 を spawn。孫2 は孫1 のマージ待ち
- 2026-12-14: 孫1 が PR #274 をレビューに出した。フックの `allow` は auto mode の分類器も省くと分かり、設計1 のとおり
  `allow` の範囲を絞って実装した
- 2026-12-14: 孫1 のテストが pre-commit フックから動いたときに `GIT_DIR` を引き継ぎ、手元の共有の git config が数分
  `core.bare=true` になり、孫1 のワークツリーのブランチも切り替わった。孫1 が戻し、テストの冒頭で `GIT_*` を落とすように修正した。
  `core.bare`・各ワークツリーのブランチ・GitHub の `master` と傘ブランチに影響が残っていないことを司令官が確かめた
- 2026-12-14: PR #274 のレビュー2回で、シェルの珍しい構文の読み違えが続けて見つかり、フックが384行から721行に増えた。どこまで
  読むかを設計1 で決めていなかったためなので、司令官が線引きを足した（設計1「どこまで読むか」）
- 2026-12-14: ラウンド3・4 で、コメントではない `#` の読み違えが続けて見つかった。見分けるのをやめ、`#` を含むコマンドには一律で
  `allow` を返さないことにした。過去30日の `gh pr merge` を含むコマンドのうち、ほかの条件で外れない574件で `#` を含むのは13件
- 2026-12-14: 孫1（PR #274）をマージし、`tests/git_guard_test.sh`・`tests/deploy_smoke.sh`・`bin/tests` の全件と lint・
  `./deploy-all.sh --dry-run` を傘ブランチで確認。設計2 の「字句解析の共有」を、孫1 の実装に合わせて書き直した。孫2 を spawn
- 2026-12-14: 孫2（PR #275）をマージし、`tests/git_guard_test.sh`・`tests/secret_guard_test.sh`・`tests/compact_reminder_test.sh`・
  `tests/deploy_smoke.sh`・`bin/tests` の全件と lint・`./deploy-all.sh --dry-run`・`doc-id verify` を傘ブランチで確認。配布物の
  `permissions` は `allow` と `defaultMode` だけになった。レビューの指摘で、秘密ファイルの基準に会話を始めたディレクトリ
  （`CLAUDE_PROJECT_DIR`）を足し、前からあるフック3本も含めて python を `-I` 付きで起動するようにした（開いているリポの
  `json.py` などを実行しないため）。Grok では、4.2 の5つの形が全部実行され、ダミーの秘密ファイルの読み取りと bare リポの
  `master` への push が拒否された（孫2 の確認。`CLAUDE_PROJECT_DIR` が Grok で渡ることは付属の文書で見ただけで、実測していない）

## 最終 PR で人間に確認すること

- デプロイしたあと、対話の Grok で確認が出なくなったか
- `gh pr merge` を含むコマンドの `allow` を、傘のマージの手順で使う形だけに絞ってよいか（設計1）
- `source .env` のように、中身を表示せずに読み込む操作を止めないままでよいか（設計2）
- Grok で確認なしに通るようになる操作（`sudo`・`rm -rf`・force push など）のうち、フックの拒否に足したいものがあるか

## 孫1用プロンプト:

````markdown
# 傘ブランチ: permission-rules-cleanup
# 孫ブランチ: prc-01-push-guard
# ターゲット: master（傘経由）
# 内容: main / master への push の判定と permissions.ask の削除

計画書: `/home/manemone/projects/dotfiles/permission-rules-cleanup/docs/planning/DOC-2612140110_permission-rules-cleanup_計画.md`

**まず計画書の「概要」から「必須の検証ステップ」までと「設計1」を読むこと。** 続けて dotfiles の `AGENTS.md` の作業別の索引から、シェルを書く（DOC-2608020715-a）・テストを足す（DOC-2610150520-a）・デプロイ（DOC-2610150520-b）・実装時の注意（DOC-2610150520-c）・コミット前（DOC-2610150520）・実 `$HOME` を汚さない検証（DOC-2608020715-b）と、ADR DOC-2609121719 を読む。
**deploy スクリプトを実 `$HOME` に対して実行しない。実物の秘密ファイルを読まない。実物の remote の `master` へ push しない。**

## 実装開始前の必須手順

`ocw` がすでに `prc-01-push-guard` ブランチのワークツリーを用意しているので、`git fetch origin` と `git log --oneline -3` で、
そのブランチが `origin/permission-rules-cleanup` の先端から切られていることを確かめる（`git pull` は使わない）。

## やること

1. 一時ディレクトリの bare リポと仮の設定で、フックが `ask` を返したときの Claude の動き（auto mode と `acceptEdits`）と、フックの
   `allow` が分類器も省くかを確かめる（背景4.4）。前提が崩れたら司令官に知らせる。対話でしか確かめられない分は、試した範囲を
   ADR と PR に書く
2. `git-guard.sh` に push の判定・判定の合成・`allow` を返す範囲を入れる（設計1）
3. `claude/settings.json` の `permissions.ask` をキーごと消す
4. ADR を足し、ADR DOC-2609121719・`AGENTS.md`・`claude/README.md`・`git-guard.sh` の先頭コメントを合わせる
5. `tests/git_guard_test.sh` と `tests/deploy_smoke.sh` を合わせる。`permissions.deny` と秘密ファイルは孫2 の範囲なので触らない

## 検証方針

以下の重要な behavior / regression risk が、自動テストまたは既存テストによって保護されていること。

- **`main` / `master` への push を、refspec の書き方（裸の名前・`HEAD:master`・`+master`・`refs/heads/master`・削除）によらず止め、
  Claude では `ask`、Grok では `deny` になる。この regression は必ず自動テストで固定する**
- **傘ブランチ・孫ブランチへの push（`-u`・`--force-with-lease`・`--delete`）と、コミットメッセージやヒアドキュメントに
  `git push origin master` と書いただけのコマンドには何も言わない。この regression は必ず自動テストで固定する**
- `gh pr merge` と `master` への push を連結しても `allow` にならない。傘のマージの手順で使う連結は今までどおり `allow` になる
- refspec 無しの push は、今のブランチの push 先が `master` と分かるときだけ止め、手前に `cd` や `checkout` があれば何も言わない
- 配布物の `settings.json` に `permissions.ask` が無く、手で足された `ask` がデプロイで消える

各項目と test example を1対1対応させる必要はない。複数の条件を1つの scenario で検証してよい。
既存テストで同じ regression を検出できる場合、新規テストは追加しない。

## 実行すべき検証コマンド（省略しない）

```bash
pre-commit run --all-files
tests/git_guard_test.sh
tests/deploy_smoke.sh
./deploy-all.sh --dry-run
./tools/doc-id/doc-id verify
```

## 実装完了後の流れ（必須）

実装が完了したら、以下を**自律的に**実行してください:

1. PRを `gh pr create --draft` で Draft として作成する。**PRの向き先は必ず `permission-rules-cleanup` にすること。master には絶対に出さない。**
   作る前の push は `/pr-review-loop` の「全件を流すフックと push の打ち方」に従う（このスキルの本文を先に読む）
2. `/pr-review-loop` を起動する（PRがない場合は Draft で作成し、そのままレビューを開始する）。
   レビューを頼む直前に `gh pr ready` で Ready にする
3. レビュー指摘があれば修正し、承認されるまで繰り返す。修正は1ラウンド分をまとめて1回で push する
   （分けるなら先に `gh pr ready --undo` で Draft に戻し、push し終えてから `gh pr ready`。
   詳細は pr-review-loop「PR の Draft と Ready」）
4. **承認されてもマージしない。** `/pr-review-loop` の手順にマージへ進む記述があっても実行しない
   （孫が人間のフィードバック前に勝手にマージするのを防ぐため。マージは傘の司令官が行う）
5. 最終報告を書き終えたら、最後の行動として、司令官が spawn の送信文で渡した司令官の Herdr ペインへ
   承認を報告する（渡されていなければ報告せず、人間に「承認済み。マージは司令官（または人間）が行う」と伝えて止まる）。
   送り方は umbrella-orchestrator スキル §5「AI間送信手順（二段構え）」に従う。本文は
   「孫1 `prc-01-push-guard` の PR #<番号> が HEAD <短縮SHA> で承認されました。マージをお願いします。」
   だけにする。報告は1回だけ。送れなくても再送せず、送れなかったことを人間に1行伝えて止まる

なお `/pr-review-loop` は、レビューを依頼した直後の区切りで文脈が大きければ `ocw self-compact` で
自分を compact する（その手順は pr-review-loop 側。使えなければ何もしない）。compact の後は、
復帰メモに従ってレビュー待ちに戻り、この「実装完了後の流れ」を最後まで続けること。
実装の途中でも、検証が通ってコミットした直後の区切りで、文脈が
150,000 トークン（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を超えていれば
`ocw self-compact` で自分を compact してよい（WIP のコミットは区切りでない。指摘対応の修正の途中は対象外。回数の上限は無いが、
前回の compact から文脈が 100,000 以上増えていなければ見送る。ADR DOC-2610142337・DOC-2611032102）。
測り方は `/pr-review-loop` の「区切りでの自己 compact（実装側のみ）」の手順1のコマンドと同じ（その節の (3) の項だけを読めばよい。
手順の「Phase 3 へ進む」は実装途中には当てはまらない）。復帰メモ（リポの外の一時ファイル）には、計画書のパスと孫の節・
済んだこと（コミットの一覧）・作業中に下した判断とその理由・残り・次の一手・検証コマンドを書き（増分の起点は復帰後に測るので
メモには書かない）、先頭に「計画書の続きから実装を再開する。レビュー待ちではない」と書く。コマンドを実行したらそのターンを終える。
使えない・拒否・失敗なら何もせず実装を続ける（人間に提案もしない）。
実装が終わったタイミングで止まらず、必ずここまでやりきってください。
reviewerはdone状態で完了し完了通知は来ないので、待機して停止せず gh pr view をポーリングして
レビューの有無を確認してください。

## 大きい出力を文脈へ流し込まない（実装中ずっと）

文脈の膨張は、1k〜20k字級の出力の積み重ねと、自分で書く長い出力で起きる。次を守ること:
- ファイルを `cat` / `sed -n` で丸ごと読まず、`grep -n` / `wc -l` / `head` で当たりをつけて必要な行範囲だけ読む
- 約100行・5,000字を超えそうな出力（テスト・分析・ログ・`git diff`・JSON）は `mktemp -d` の一時ファイルへ書き出し、`tail` / `grep` / 件数だけ見る
- 既存の長いファイルや、繰り返し修正して実行するスクリプトを Write / heredoc で丸ごと書き直さない。一度ファイルに置き、変更は Edit の差分で行う（新規ファイルを最初に1回書くのは構わない）

## リポジトリに書かないもの

人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない
（計画書や送信文にあっても写さない）。何への対応かを自分の言葉で書く。
非公開のリポジトリの名前・ホスト名・個人のパスも書かない（dotfiles は公開リポ）。
書き直すときは、人間が挙げた例を要件として言い切らない・誰の判断や提案かを落とさない・意味に要らない固有名詞を残さない。

## ブランチ作成時の注意（最重要）

作業ブランチは**必ず `permission-rules-cleanup` から切ること**。master から切ると PR の diff に傘ブランチ全体が
混入してレビュー不能になる。`ocw` が `origin/permission-rules-cleanup` から切ったワークツリーを用意済みなので、
上の「実装開始前の必須手順」で確かめるだけでよい（`git pull` は使わない）。

## PR作成時の注意

PR を作る前に `docs/design/DOC-2608020715_プルリクエストの作法.md` を読むこと。
````

## 孫2用プロンプト:

````markdown
# 傘ブランチ: permission-rules-cleanup
# 孫ブランチ: prc-02-secret-guard
# ターゲット: master（傘経由）
# 内容: 秘密ファイルのフックと permissions.deny の削除、Grok での確認

計画書: `/home/manemone/projects/dotfiles/permission-rules-cleanup/docs/planning/DOC-2612140110_permission-rules-cleanup_計画.md`

**まず計画書の「概要」から「必須の検証ステップ」までと「設計2」「進行記録」を読むこと。** 続けて dotfiles の `AGENTS.md` の作業別の索引から、シェルを書く（DOC-2608020715-a）・テストを足す（DOC-2610150520-a）・デプロイ（DOC-2610150520-b）・実装時の注意（DOC-2610150520-c）・コミット前（DOC-2610150520）・実 `$HOME` を汚さない検証（DOC-2608020715-b）と、ADR DOC-2609121719 を読む。 孫1 が足した ADR と、ADR DOC-2612040101・DOC-2612130308 も読む。
**deploy スクリプトを実 `$HOME` に対して実行しない。実物の秘密ファイルを読まない。実物の remote の `master` へ push しない。**

## 実装開始前の必須手順

`ocw` がすでに `prc-02-secret-guard` ブランチのワークツリーを用意しているので、`git fetch origin` と `git log --oneline -3` で、
そのブランチが `origin/permission-rules-cleanup` の先端から切られていることを確かめる（`git pull` は使わない）。

## やること

1. Grok の編集・検索ツールの `tool_name` と入力の形を、仮の `HOME` に置いた記録用のフックで確かめる（背景4.4）。付属の文書
   `~/.grok/docs/user-guide/10-hooks.md` も見る
2. 字句解析を共有の python ファイルに出し、`git-guard.sh` の動きが変わらないことを既存テストで確かめる（設計2）
3. `claude/hooks/secret-guard.sh` を足し、`claude/settings.json` に配線して `permissions.deny` をキーごと消す
4. `claude/deploy.sh`・`shared/helpers.sh`・`.pre-commit-config.yaml`・テストを合わせる
5. 変更後の設定とフック一式を Grok で確かめる（設計2「Grok での確かめ方」）。確認が残ったら、原因を添えて司令官に知らせる
6. 孫1 の ADR に秘密ファイルの節と Grok の実測を足し、`claude/README.md`・`grok/README.md`・`AGENTS.md` と関係する ADR を合わせる

## 検証方針

以下の重要な behavior / regression risk が、自動テストまたは既存テストによって保護されていること。

- **今の `permissions.deny` と同じ範囲のファイルを、ファイルツール（読み取りと編集）とシェルの両方で、Claude と Grok の入力の形の
  どちらでも拒否する。この regression は必ず自動テストで固定する**
- **パスが文字列として出るだけのコマンドと、中身を出さない操作には何も言わない（設計2 の「止めない形」）。
  この regression は必ず自動テストで固定する**
- 字句解析を切り出したあとも `git-guard.sh` の判定が変わらない。`$HOME` の symlink 経由で起動しても共有ファイルを読める
- 新しいフックが配布され、`uninstall.sh` と `--status` の対象に入る
- 配布物の `settings.json` に `permissions.ask` も `permissions.deny` も無い

各項目と test example を1対1対応させる必要はない。複数の条件を1つの scenario で検証してよい。
既存テストで同じ regression を検出できる場合、新規テストは追加しない。

## 実行すべき検証コマンド（省略しない）

```bash
pre-commit run --all-files
tests/git_guard_test.sh
tests/secret_guard_test.sh
tests/deploy_smoke.sh
./deploy-all.sh --dry-run
./tools/doc-id/doc-id verify
```

## 実装完了後の流れ（必須）

実装が完了したら、以下を**自律的に**実行してください:

1. PRを `gh pr create --draft` で Draft として作成する。**PRの向き先は必ず `permission-rules-cleanup` にすること。master には絶対に出さない。**
   作る前の push は `/pr-review-loop` の「全件を流すフックと push の打ち方」に従う（このスキルの本文を先に読む）
2. `/pr-review-loop` を起動する（PRがない場合は Draft で作成し、そのままレビューを開始する）。
   レビューを頼む直前に `gh pr ready` で Ready にする
3. レビュー指摘があれば修正し、承認されるまで繰り返す。修正は1ラウンド分をまとめて1回で push する
   （分けるなら先に `gh pr ready --undo` で Draft に戻し、push し終えてから `gh pr ready`。
   詳細は pr-review-loop「PR の Draft と Ready」）
4. **承認されてもマージしない。** `/pr-review-loop` の手順にマージへ進む記述があっても実行しない
   （孫が人間のフィードバック前に勝手にマージするのを防ぐため。マージは傘の司令官が行う）
5. 最終報告を書き終えたら、最後の行動として、司令官が spawn の送信文で渡した司令官の Herdr ペインへ
   承認を報告する（渡されていなければ報告せず、人間に「承認済み。マージは司令官（または人間）が行う」と伝えて止まる）。
   送り方は umbrella-orchestrator スキル §5「AI間送信手順（二段構え）」に従う。本文は
   「孫2 `prc-02-secret-guard` の PR #<番号> が HEAD <短縮SHA> で承認されました。マージをお願いします。」
   だけにする。報告は1回だけ。送れなくても再送せず、送れなかったことを人間に1行伝えて止まる

なお `/pr-review-loop` は、レビューを依頼した直後の区切りで文脈が大きければ `ocw self-compact` で
自分を compact する（その手順は pr-review-loop 側。使えなければ何もしない）。compact の後は、
復帰メモに従ってレビュー待ちに戻り、この「実装完了後の流れ」を最後まで続けること。
実装の途中でも、検証が通ってコミットした直後の区切りで、文脈が
150,000 トークン（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を超えていれば
`ocw self-compact` で自分を compact してよい（WIP のコミットは区切りでない。指摘対応の修正の途中は対象外。回数の上限は無いが、
前回の compact から文脈が 100,000 以上増えていなければ見送る。ADR DOC-2610142337・DOC-2611032102）。
測り方は `/pr-review-loop` の「区切りでの自己 compact（実装側のみ）」の手順1のコマンドと同じ（その節の (3) の項だけを読めばよい。
手順の「Phase 3 へ進む」は実装途中には当てはまらない）。復帰メモ（リポの外の一時ファイル）には、計画書のパスと孫の節・
済んだこと（コミットの一覧）・作業中に下した判断とその理由・残り・次の一手・検証コマンドを書き（増分の起点は復帰後に測るので
メモには書かない）、先頭に「計画書の続きから実装を再開する。レビュー待ちではない」と書く。コマンドを実行したらそのターンを終える。
使えない・拒否・失敗なら何もせず実装を続ける（人間に提案もしない）。
実装が終わったタイミングで止まらず、必ずここまでやりきってください。
reviewerはdone状態で完了し完了通知は来ないので、待機して停止せず gh pr view をポーリングして
レビューの有無を確認してください。

## 大きい出力を文脈へ流し込まない（実装中ずっと）

文脈の膨張は、1k〜20k字級の出力の積み重ねと、自分で書く長い出力で起きる。次を守ること:
- ファイルを `cat` / `sed -n` で丸ごと読まず、`grep -n` / `wc -l` / `head` で当たりをつけて必要な行範囲だけ読む
- 約100行・5,000字を超えそうな出力（テスト・分析・ログ・`git diff`・JSON）は `mktemp -d` の一時ファイルへ書き出し、`tail` / `grep` / 件数だけ見る
- 既存の長いファイルや、繰り返し修正して実行するスクリプトを Write / heredoc で丸ごと書き直さない。一度ファイルに置き、変更は Edit の差分で行う（新規ファイルを最初に1回書くのは構わない）

## リポジトリに書かないもの

人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない
（計画書や送信文にあっても写さない）。何への対応かを自分の言葉で書く。
非公開のリポジトリの名前・ホスト名・個人のパスも書かない（dotfiles は公開リポ）。
書き直すときは、人間が挙げた例を要件として言い切らない・誰の判断や提案かを落とさない・意味に要らない固有名詞を残さない。

## ブランチ作成時の注意（最重要）

作業ブランチは**必ず `permission-rules-cleanup` から切ること**。master から切ると PR の diff に傘ブランチ全体が
混入してレビュー不能になる。`ocw` が `origin/permission-rules-cleanup` から切ったワークツリーを用意済みなので、
上の「実装開始前の必須手順」で確かめるだけでよい（`git pull` は使わない）。

## PR作成時の注意

PR を作る前に `docs/design/DOC-2608020715_プルリクエストの作法.md` を読むこと。
````
