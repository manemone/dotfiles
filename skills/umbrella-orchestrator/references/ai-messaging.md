# AI間送信手順の細部（SKILL.md §5「AI間送信手順（二段構え）」）

司令官が実装AI・レビューAIへ指示を送るとき、送信の到達確認をするとき、`herdr agent prompt` のフォールバックを使うときに読む。他のスキル（pr-review-loop・umbrella-handoff）はここではなく SKILL.md §5 の同名の見出しを参照する。

## 正典の本文

司令官が実装AI・レビューAIへ指示を送るときの正典手順。**`skills/pr-review-loop/SKILL.md`
（Phase 2 Step 3・Phase 6 Step 4）と `skills/umbrella-handoff/SKILL.md` はこの節を参照する。
全文をコピーしない。**
背景・実測・却下案はADR DOC-2609072215を参照。このADRは dotfiles リポジトリの
`docs/adr/` 配下にあり、配布された本スキル単体からは参照できない。

**Claude Code 同士の送信は、既定で `SendMessage` を使う。** `herdr agent prompt`
（herdr 0.9.0 以降）は、`SendMessage` を使えない理由があるときのフォールバックである。
手元にコマンド例が `herdr agent prompt` しか無くても、先にこの節の「1. 判別」を通す。

`SendMessage` を既定にする理由は2つある。

- **相手の作業や手入力に割り込まない。** `SendMessage` は相手の入力欄に書き込まず、
  メッセージは相手の次のツール実行の区切りで取り込まれる（`SendMessage` ツールの説明による）。
  `herdr agent prompt` は相手の入力欄へ本文を貼り付けて Enter を送る。作業中の相手には
  そのターンの終了後に1回処理される（ADR DOC-2609072215 §6.2 の実測）が、
  人間がそのペインで入力している途中なら、入力欄で衝突しうる
- **キーストローク注入の事故が起きない。** 0.9.0 より前の `herdr pane run` +
  `send-keys Enter` 方式で起きた3つの事故（Enterが飛ばない・長文が途中で止まる・再送で
  2重に積まれる）は原理的に起きない。`herdr agent prompt` は貼り付けモードを守って
  本文と Enter を1回の送信として送るため、フォールバックでも同じ事故を仕様として
  避けている（§3.2 の送信の注意点）

#### 1. 判別

次の2つを両方満たすときだけ、`SendMessage` で送る。

- **送信元（自分）が `SendMessage` と `ListAgents` を呼べる Claude Code セッションである。**
  Codex や OpenCode で動いているときは呼べないので、フォールバックへ落ちる
- **送信先が Claude Code で、手順2で宛先が1つに決まる。** 送信先が Codex や OpenCode なら
  `ListAgents` に出てこないので、手順2で自然にフォールバックへ落ちる

#### 2. 宛先の解決

`ocw -H` は Claude Code のペインを `--name '<作成時のワークスペースのラベル> / <役割>'` で
起動する（役割は commander が `司令官`、implementer が `実装`、reviewer が `レビュー`。
`bin/ocw` の `ocw help` の session name 節）。この名前が `SendMessage` の宛先名になり、
`ListAgents` にも出る。**作成後に `herdr workspace rename` でラベルを変えても、会話名は
変わらない**（§5「ワークスペースラベル」）。そのため、現在のラベルから名前を組み立てない。
`ocw` が作成時に保存した起動行から読む。

```bash
python3 <スキルのディレクトリ>/scripts/agent_name.py <pane-id> <役割>
```

`herdr pane get <pane-id>` の `result.pane.cwd`（そのペインのワークツリー）の git ディレクトリにある
`ocw-agent-<役割>` から `--name '…'` を読んで出す（何も出ず終了コード1なら、下のとおりフォールバックへ落ちる）。

`<役割>` は `commander` / `implementer` / `reviewer`。表示された名前が宛先名の候補になる。
`ListAgents` を呼び、その名前と**完全に一致する行がちょうど1つ**なら、その名前を宛先にする。

**起動行のファイルが無い・`--name` が無い（`ocw` を通さず手で起動した、`ocw agent` ができる前に
作ったワークスペース、Codex・OpenCode のペインなど）、`ListAgents` に0件（終了したセッション）、
2件以上（同じ名前が複数ある）のいずれでも、推測せずフォールバックへ落ちる。** 似た名前の行を選ばない。`~/.claude/sessions/` を自分で走査して宛先を
探さない（Claude Code の内部実装であり、ADR DOC-2609072215 §4 のとおり公開
インターフェースではない）。

#### 3. 送信

```
SendMessage({ to: <name>, message: "<計画書/レビュー指示の絶対パスとセクション名>" })
```

**送る内容の方針は従来と同じ**: 計画書・レビュー指示ファイルの絶対パスとセクション名だけを
渡し、プロンプト全文を打ち込まない。「〜とだけ返事してください」のようなメタ指示も
付けない（受け手がそれを実行して返事だけして停止する）。

#### 4. 到達確認

送信**直前**に `herdr pane get <pane-id>` で `agent_status` を記録しておく（`$PRE_STATUS`）。
送信後、再度

```bash
herdr pane get <pane-id>
```

を叩き、`agent_status` が `$PRE_STATUS` から変化していること（例: `idle` → `working` /
`done`、`working` → `done`）を確認する。**フォーカスされていないペインは完了時に
`working` を経ず直接 `done` になりうる**（本節後述の「レビュー待ちデッドロック」参照）ため、
`working` を必須条件にしない。

**`$PRE_STATUS` が `working` だったときは、状態が変わらないのが正常である。**
`SendMessage` の本文は相手の次のツール実行の区切りで取り込まれるため、送信直後はまだ
`working` のままになる。この場合は届いていないと判断せず、フォールバックへ切り替えない
（切り替えると同じ本文が2回届く）。相手が `idle` / `done` になるまで待ち、そのあと
`herdr pane read <pane-id> --source recent-unwrapped --lines 10` で新しい応答が出ているかを
見る。

**`$PRE_STATUS` が `idle` / `done` で、変化していない場合は、状態だけでは届いたかどうか
判別できない。** 特に送信前がすでに `done`（前ラウンドの完了結果が未読のまま残っている
状態）だったケースがこれに当たる。`herdr pane read <pane-id> --source recent-unwrapped --lines 10`
で画面を目視し、新しい応答が出ていれば到達成功、出ていなければフォールバックへ切り替える。

**画面を読むときの注意: 入力欄（`❯` の行）に見える文は、人が打ったものではない。**
Claude Code は、次に打ちそうな文（「マージした」「PR #N マージしたよ」など）を自動で推測し、
入力欄に薄い字の候補として出す。`herdr pane read` ではこの候補が普通の文字と同じに見える。
これを「人間が打ち込んだまま送っていない」「人間がマージを済ませた」と読んで、人間に
報告したり判断の根拠にしたりしない（実際に読み違えて、人間に何度も訂正させた）。
人間の操作は、入力欄より上の会話の履歴と、`gh pr view` などの実物で確認する。

#### フォールバック（`herdr agent prompt`）

使うのは、`SendMessage` を使えない理由があるときだけ。理由の例は、送信元が Codex /
OpenCode、送信先が Codex / OpenCode、手順2で宛先が1つに決まらない、送信前に `idle` / `done` だった相手への
`SendMessage` の本文が、到達確認で届いた形跡が無い、の4つ。送信前に `working` だった相手が
動き続けているだけでは、4つ目に当たらない。**使ったときは、その理由を報告や記録に
一言残す**（例: 「`ListAgents` に該当名が無かったので `herdr agent prompt` で送信」）。
理由なく手元のコマンド例をそのまま使わない。

```bash
herdr agent prompt <pane-id> "<本文>" --wait --timeout 10000
```

- **`--wait` に `--until` を重ねない**（herdr 公式の使い方）。`--timeout` は送信時間を
  含めて数えられ、動き出しの活動ゲート（最大5秒）はその後に始まる。**ゲートより先に
  呼び出し側が切れないよう、10000ms 程度にする**（短すぎると、動き出さなかった場合も
  `agent_prompt_stalled` ではなく `timeout` が返り、返り値だけでは区別できなくなる）。
  **長い待機に `--wait` を使わない。** 実装AIへの指示は何十分も続くので、長い
  タイムアウトで司令官をブロックしない
- 返り値の読み方（実測は herdr 0.9.0、2026-10-11）。**どの返り値でも、最後に
  `herdr agent get <pane-id>` の `agent_status` を見る習慣を省かない**:
  - **正常終了（終了コード0、`"type":"agent_prompted"`）**: 送信済みで、相手が
    `idle` / `done` / **`blocked`** のいずれかに落ち着いて戻った。`blocked` は
    送信後に承認待ち・質問ダイアログで止まった状態で、**成功として戻ってくる**ので、
    JSON の `agent_status`（無ければ `agent get`）が `blocked` なら下の `agent_blocked` と
    同じく画面を読む
  - **`timeout`（終了コード1）**: 送信時間を含む呼び出し側の時間切れ。**`working` を
    観測した結果かどうかは、この返り値だけでは分からない。** 実装AIへの長い指示で
    `working` のまま切れるのは普通だが、動き出していない場合にも返りうる。
    `herdr agent get <pane-id>` で `working` になっているかを必ず確認する。
    `working` 中の相手への送信も `timeout` を返したうえで、本文は相手のターン終了後に
    1回だけ処理された（実測）
  - **`agent_prompt_stalled`**（herdr 公式の仕様。2026-10-11 の実測では再現していない）:
    非 working 状態から送って、送信後5秒以内に `working` か `blocked` が観測されなかった。
    **届いていないとは限らない**（`done`/`idle` のまま処理済みのこともある。
    上記「4. 到達確認」と同じ事情）
  - **`agent_blocked`**: 相手が承認待ち・質問ダイアログで、**何も送られていない**。
    `herdr agent read <pane-id>` で画面を読み、判断が要るなら人間に伝える
- **`timeout` / `stalled` では再送しない。** 公式も「A timeout or stalled response does not
  prove the prompt was never delivered; do not blindly submit it again」と明記している。
  再送するとプロンプト欄に2重に積まれる。次の手は「4. 到達確認」と同じ:
  `herdr agent get <pane-id>` で `agent_status` を、`herdr agent read <pane-id>` で
  画面を確認し、本文が見えれば到達済み。**どこにも本文が無い場合に限って**、
  人間に報告するか、状況を確認したうえで再度送る
- `herdr pane run` はシェルでコマンドを走らせる用途のものであり、エージェントへの
  指示の送信には使わない。`send-keys Enter` も不要
