# Phase 6: 返信と再依頼の手順

Phase 6 で返信し、再レビューを頼むときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase reply --source pr-review-loop --round "$ROUND" || true
```

1. 各指摘にGitHub上で `{{REPLY_MARKER}}` で返信。各返信にコミットSHAを含める。
   投稿は「GitHub への書き込み手順」の形で打つ（インラインコメントへの返信は `…/comments/<コメント ID>/replies`）。
   **スレッドは解決しない。**
   - **返信は十分な詳細さで書く。** どのファイルの何行目をどう修正したか、検証コマンドとその結果を記載する。
   - 「対応しました」だけの一行返信は禁止。読んだ人がcommitを見に行かなくても理解できる内容にする。
   - レビュワーへの再依頼プロンプトは短くてよいが、**GitHubのPRコメントは丁寧に書く**。この2つを混同しない。
2. 全返信後、PRレベルのサマリーコメント（`gh pr comment`。同じ手順の形）で全指摘の対応状況を個別に列挙し、テスト結果も記載する。
   - **テスト結果は「対象HEAD SHA + 実行コマンド + 結果（examples / failures 数）」の形で書く。**
     full suite をフック（pre-commit / pre-push）が実行した場合は、その旨とSHAを書く。レビュワーはこれを
     現HEADの full-suite 証拠として再利用するため、SHA の明記を省略しない。
   - **commit か push で `--no-verify` を使ってフックを迂回した場合は、その事実を必ず書く。** 書かないと、レビュワーは
     フックが走ったものとして full suite の再実行を省き、誰もテストしていない HEAD が承認される。
   - 修正が**コメント・docs のみ**（runtime behavior に影響しない）だと考える場合は、その旨を
     書いてよい。ただしこれは参考情報であり、**検証範囲を決めるのはレビュワー自身の分類である。**
     「docs のみと書いたのだから full suite は不要」と実装者側が決めつけない。
3. 新しいHEAD SHAを取得:

```bash
git rev-parse HEAD
```

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase reply --source pr-review-loop --round "$ROUND" || true
command -v ocw-meter >/dev/null && ocw-meter event phase.start --phase rereview_request --source pr-review-loop --round "$ROUND" || true
```

4. PR が Draft でないことを確認する（Draft なら、push し終えていることを確認して Ready にする。
   「PR の Draft と Ready」の「Ready にしてよい Draft」に当たらなければ、人間に確認して止まる）。そのうえで、下の「レビュワーの会話を新しくする」を実行する。**送信は次の2経路のどちらか一方だけ**:
   - 起動し直せた → 送信はその節の手順4で済んでいる。**ここでの送信はしない**（二重送信になる）。
     手順5へ進む
   - 起動し直さなかった（`/exit` で消えなかった等）→ 以下の**最小限の**再レビュー依頼を送信する

   修正内容を列挙するな。レビュワーはGitHubのコメントを読む。
   どちらの経路でも、次の3つは必ず渡す（新しくした会話への依頼は節の手順4の文言に3つとも入っている。
   下のフォールバック文言を使うときは、`何ラウンド目か` を足す）:

   - **レビュー指示ファイルの絶対パス**（Phase 2 Step 1 で作った `$REVIEW_REQUEST`）。
     finding の判定基準・テスト不足の判定基準・ラウンド別のテスト実行方針は**このファイルにしか
     書かれていない**。レビュワーペインのエージェントは、ラウンドの合間に終了して Phase 2 Step 2 の
     手順で起動し直されることがあり、そのときの新しいレビュワーはこのファイルを一度も読んでいない。
     パスを渡さないと、基準を持たない素のエージェントとして nit を出し full suite を回すレビューに戻る。

     **送信前に存在を確認し、無ければ Phase 2 Step 1 の手順で作り直す。** `/tmp` は再起動で
     消え、環境によっては古いファイルが定期的に掃除される。レビューサイクルは複数ラウンドに
     わたり、`/autopilot` の無人運用では日をまたぐこともある。消えたまま送ると、レビュワーは
     読めないファイルを指されて基準を持たないまま進む:

     ```bash
     test -f "$REVIEW_REQUEST" && echo OK || echo "MISSING — Phase 2 Step 1 で再生成する"
     ```
   - **差分の起点となる前回レビュー対象SHA**（このラウンドの `$HEAD_SHA`）。レビュワーはこの
     区間の差分を分類してから検証範囲を決めるため、起点が無いと full suite を回し直すことになる
   - **何ラウンド目の再レビューか**（`$NEXT_ROUND` = `$ROUND` + 1。手順6で繰り上げる前の値に1を足す）。新しくしたレビュワーは
     過去のラウンドを知らず、「後続ラウンド（ラウンド2以降）の新規 finding 閾値」を効かせる根拠がこの数字だけになる

送信は Phase 2 Step 3 と同じく `umbrella-orchestrator/SKILL.md` §5「AI間送信手順
（二段構え）」に従う（既定は `SendMessage`。宛先は Step 3 と同じく、保存済みの起動行の会話名を
`ListAgents` で引く。`SendMessage` を使えない理由があるときだけ以下のフォールバック）:

```bash
herdr agent prompt "$REVIEWER_PANE" "PR #$PR 再レビュー依頼。レビュー指示: $REVIEW_REQUEST 全指摘に対応コメント書きました。前回レビュー対象: $HEAD_SHA → 現HEAD: $NEW_HEAD_SHA。ラウンド$NEXT_ROUND" --wait --timeout 10000
```

   フォールバック送信前に、Phase 2 Step 2 と同じ手順でレビュワーの状態を確認する。
   **ラウンドの合間にエージェントが終了していることがあり**（上の「レビュワーの会話を新しくする」で
   自分から終了させた場合に限らない）、そのまま送るとエージェントが
   いないペインへの送信になって依頼が届かない（`herdr agent prompt` は
   エージェントのいないペインには使えない）。`idle` / `done` を確認してから送ること。

5. 配信確認（Phase 2 Step 4と同様。`SendMessage` なら送信直前に記録した `agent_status`
   から変化したかを確認し、変化していなければ画面を目視。フォールバックなら
   返り値の読み方に従い、`timeout` / `stalled` でも再送しない）。

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase rereview_request --source pr-review-loop --round "$ROUND" || true
```

6. 次のサイクルに入るため、`$ROUND` が指すサイクル数を1つ進める（次にPhase 1.5以降で `--round` を発行するときは、この進めた後の値をリテラルに使う）。あわせて、次のサイクルでは `$NEW_HEAD_SHA` が `$HEAD_SHA`（レビュー対象HEAD）になる。**この繰り上げは、次の手順7で compact する場合も先に済ませる**（復帰メモには繰り上げ後の値を書く）。
7. 「区切りでの自己 compact（実装側のみ）」の判断をする（閾値以下・使えないなら飛ばす）。
8. レビュワーの作業開始を待ち、Phase 3に戻る。
