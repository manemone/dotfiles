# Phase 2 Step 2: レビュワーの状態確認と起動

依頼を送る前・レビュワーを起動し直す前に読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

### Step 2: レビュワーの状態確認と起動

**依頼を送る前（およびレビュワーを起動し直す前）にこの手順を実行すること。`agent_status` が `unknown` なのは「エージェントがいない」場合だけではない（下表）。**

```bash
STATUS=$(python3 <スキルのディレクトリ>/scripts/reviewer_state.py status "$REVIEWER_PANE")
```

`agent_status` は Herdr がエージェント種別によらず同じ語彙で返す値であり、レビュワーが
どのエージェントでもこの表がそのまま使える。

| status | 意味 | 取るべき行動 |
|--------|------|-------------|
| `idle` | エージェント起動中、待機状態 | Step 3へ |
| `done` | 前ラウンドの完了結果が未読のまま。待機状態であることは `idle` と同じ | Step 3へ |
| `working` | エージェントが処理中 | Phase 3a と同じ `herdr agent wait "$REVIEWER_PANE" --timeout 600000`（`--until` なし）で待ち、**抜けたら `agent_status` を取り直してこの表を引き直す**（`blocked` でも待ちは成立するため、権限確認のダイアログに依頼文を送らないよう、`idle` / `done` を確認してからStep 3へ）。無人の背面ペインは完了しても `done` で止まり自動では `idle` にならないため、`--until idle` だけを待つと10分空転する |
| `blocked` | 判断待ちで停止 | ペイン出力を読んで可能なら回答。人手が必要ならユーザーに伝える |
| `unknown` または空 | エージェントのいないペイン（シェルだけのペインなど）は `unknown` を返す。**エージェントがいるが herdr が状態を分類できない場合にも `unknown` が返る**ので、`unknown` だけでは終了とは決められない | 以下の「unknown 時の確認手順」を実行 |

**unknown 時の確認手順:**

`unknown` でもエージェントは動いていることがある。必ず目視で確認する（検出ルールと根拠を見たいときは `herdr agent explain "$REVIEWER_PANE"` も使える。ただし target は「エージェントがいるペイン」に限られ、終了済みのペインには使えない）:

```bash
herdr pane read "$REVIEWER_PANE" --source detection --lines 3
```

判定は**エージェント固有の飾りではなく、次の3つのどれに当たるか**で行う。
**入力欄（`❯` の行）に文が見えるだけでは「本文を抱えている」と判定しない。** Claude Code は
次に打ちそうな文を自動で推測し、入力欄に薄い字の候補として出す。`herdr pane read` では普通の
文字と同じに見えるが、人が打った本文ではない（入力モードやペースト確認の表示が無ければ候補である）。
人間の操作の根拠にもしない:

- **エージェントが入力欄に本文を抱えたまま確定待ち**（入力モードやペースト確認の表示が出ている）
  → 起動済み。`herdr pane send-keys "$REVIEWER_PANE" Enter` で確定させ、`idle` または `done`
  になってから Step 3 へ。
- **シェルプロンプト**（`$` や `❯` で終わる行だけがあり、エージェントの応答が無い）
  → エージェントはいない（終了したのか、`ocw -H` が作ったまま一度も起動していないのかは
  区別しなくてよい。どちらも「シェルだけのペイン」で、起動してよいという結論が同じ）。
  下記「`ocw agent` での起動」を先に試し、使えなければ「起動コマンドの決定」に従って
  起動し直す（主経路の `herdr agent start` は入力可能になってから戻る。`pane run` に
  落ちたときは同じ節の起動待ちが要る）。
- **エージェントの応答が表示されている**（直近の行がエージェントの出力）→ 実は起動中。
  `herdr pane get` を再実行して状態を再確認。

エージェント別の見え方の例（参考。この一覧に無い表示でも上の3分類で判断する）:

| エージェント | 確定待ちの表示例 | 応答中の表示例 |
|---|---|---|
| Claude Code | `-- INSERT --`, `accept edits on`, `← for agents` | `●` や `✻` で始まる行 |

**`ocw agent` での起動（`ocw -H` で作ったワークスペースの reviewer ペイン）:**

`ocw -H` は reviewer のエージェントを起動せずペインだけ作る（agents の欄を混雑させないため。
ADR DOC-2610112129）。作成時に reviewer の起動行（会話の名前 `--name '<ラベル> / レビュー'` と
`OCW_REVIEWER_COMMAND` の上書き込み）が git dir に残っているので、`ocw agent` を打てば
即時起動と同じエージェントが立つ。**ペインが上の判定でシェルだけと確認できたときに限る**
（エージェントが動いているペインに打つと、その文字列が依頼として届く）。使えるのは、`ocw` が
PATH にあり、かつ起動行が残っているときだけ:

```bash
command -v ocw >/dev/null && test -f "$(git rev-parse --absolute-git-dir)/ocw-agent-reviewer" && echo OK
```

`OK` のとき、次で起動し、下記「`pane run` での起動（フォールバック）」と同じ起動待ち
（`agent_status` が `idle` / `done` / `blocked` になるまで最大30秒）をする。
`OK` が出ない（`ocw` が無い環境・他人のリポ・Codex 等・`ocw agent` ができる前に作った
ワークスペース）ときは使わず、そのまま下の「起動コマンドの決定」へ進む。

```bash
herdr pane run "$REVIEWER_PANE" "ocw agent reviewer"
```

**起動コマンドの決定:**

KIND（`herdr agent start --kind` に渡す種別）と引数を、次の順で決める。KIND の一覧は
スキルに書き写さず、`herdr agent` の出力の `kinds:` 行を正典として参照する
（herdr のバージョンで増減する）。

1. `REVIEWER_CMD`（Phase 0.5 の `reviewer_cmd`）があるとき、その**先頭の語**を見る
   - 先頭の語が `herdr agent` の `kinds:` に載っている → それが KIND。残りの語は引数
     （`claude --model opus` なら KIND=`claude`、引数=`--model opus`）。**ただし残りに引用符・
     バックスラッシュ・`$`・`;` などシェルの解釈が要る文字が含まれるときは、引数に分けず**
     KIND が決まらない場合と同じく `pane run` で `REVIEWER_CMD` をそのまま起動する
     （引数の分割をシェル任せにすると、zsh では1語にまとまり、bash では引用符が壊れる）
   - 先頭が環境変数の代入（`FOO=bar claude`）やラッパー（`env ...` など）、または
     `kinds:` に無い語で KIND が決まらない → **推測せず**、下記「`pane run` での起動
     （フォールバック）」で `REVIEWER_CMD` をそのまま起動する
2. `REVIEWER_CMD` が無ければ、Phase 0 で読み取った `$REVIEWER_AGENT` を KIND に使う
   （引数なし）。この経路で `pane run` に落ちるときは `REVIEWER_CMD` の代わりに
   `$REVIEWER_AGENT` をそのままコマンド名として使う
3. どちらも空なら**推測して起動しない。** 停止してユーザーに
   「レビュワーペインのエージェントが終了しており、起動コマンドが特定できません。
   `.claude/pr-review.yml` に `reviewer_cmd` を設定するか、ペインで手動で起動してください」
   と伝える。誤ったコマンドを実行するとシェルに余計な文字列が流れ、以降の状態判定が壊れる。

**`herdr agent start` での起動（主経路）:**

`agent start` は、ペインにシェルが前面でプロンプト待ちのとき、エージェントが検出されて入力可能に
なってから戻る。起動待ちの手順は要らない。NAME は**サーバー全体で一意**
（`[a-z][a-z0-9_-]{0,31}`、生きているエージェントの間で一意）でなければならないため、
ペインIDから機械的に作る（`wEB:p3` → `rv-web-p3`。小文字化して `:` を `-` にする）。
役割の識別に NAME は使わない（ワークスペースごとに reviewer がいて衝突する。役割は
ペインの `label` で識別する）。

```bash
NAME=$(python3 <スキルのディレクトリ>/scripts/reviewer_state.py name "$REVIEWER_PANE")
# 引数なし
herdr agent start "$NAME" --kind "$KIND" --pane "$REVIEWER_PANE"
# 引数あり（例: REVIEWER_CMD が "claude --model opus" のとき。-- の後ろに、
# 先頭の語より後ろの単語をリテラルに並べる。シェル変数には入れない）
herdr agent start "$NAME" --kind "$KIND" --pane "$REVIEWER_PANE" -- --model opus
```

`$NAME` / `$KIND` と `--` の後ろの引数は、Phase 1 の注記と同じく実際の値をその場で
リテラルに埋める記法である。

実測（2026-10-11、herdr 0.9.0、`--kind claude`）: 空のシェルペインで約4秒で戻り、返りの
`result.agent` に `agent_status: "idle"`・`interactive_ready: true`・`name` が入る
（`result.argv` は起動された実際のコマンド列）。`-- --model haiku` は
`argv: ["claude","--model","haiku"]` として渡った。既定のタイムアウト（30秒）で足りたので
`--timeout` は通常指定しない。戻ったら `agent_status` が `idle` であることだけ確認して
Step 3 へ進む。

失敗したときは**同じ呼び出しを繰り返さず**、エラーコードで分ける:

- `agent_name_taken`（名前の衝突）→ NAME の末尾に `-2` などを付けて**一度だけ**作り直す
  （実測: 同じ名前を別ペインに使うと、衝突している側のペインを `candidates` に付けて
  このコードで即座に失敗する）。それでも失敗したらフォールバックへ
- `unsupported interactive agent kind: ...`（`kinds:` に無い種別）→ フォールバックへ
- `agent_not_ready`（起動時に `blocked`。ログイン・承認待ちなど）→ フォールバックには落とさず、
  `herdr pane read "$REVIEWER_PANE" --source detection --lines 10` で画面を確認して、可能なら
  回答し、人手が必要ならユーザーに伝える
- タイムアウト → エージェントは起動中かもしれない。`herdr pane get "$REVIEWER_PANE"` の
  `agent` / `agent_status` を確認し、検出されていれば成功として扱う。検出されていなければ
  `herdr pane read "$REVIEWER_PANE" --source detection --lines 10` で画面を見て、
  **シェルプロンプトに戻っているときだけ**フォールバックへ進む。それ以外（起動途中の画面）は
  何も送らず、少し待って `pane get` で確認し直すか、ユーザーに伝える（起動途中の入力欄に
  `pane run` の文字列が入ると、レビュワーへの最初の指示になってしまう）

**`pane run` での起動（フォールバック）:**

KIND が決まらない `REVIEWER_CMD`、および上記で `agent start` が使えなかった場合にだけ使う。
コマンドは `REVIEWER_CMD`、無ければ `$REVIEWER_AGENT`（「起動コマンドの決定」の手順2）。

```bash
herdr pane run "$REVIEWER_PANE" "$REVIEWER_CMD"
```

`pane run` で起動した場合、エージェントが検出されるまで `herdr agent wait` の target に
ならない（`agent_not_found` で即失敗する）ので、`agent_status` を短い間隔で見て最大30秒待つ:

```bash
STATUS=$(python3 <スキルのディレクトリ>/scripts/reviewer_state.py wait-ready "$REVIEWER_PANE")
```

抜けたあとの `STATUS` が `idle` / `done` でなければ（`unknown` のまま、または `blocked`）、
Step 3 へ進まず `herdr pane read "$REVIEWER_PANE" --source detection --lines 10` で画面を確認する。

**起動直後は `ListAgents` にレビュワーの名前がまだ出ないことがある。** Step 3 の宛先の解決は
送信のたびに `ListAgents` を引き直すので、ここで何かを保存し直す必要はない。名前が出ていないまま
送る場合は、数秒おいて引き直し、それでも出なければ Step 3 のフォールバックへ落ちる。
