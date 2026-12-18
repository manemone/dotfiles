# CI の確認の細部（SKILL.md §2.4「CI の確認」）

マージの前に CI を読むとき、`ci_state.py` の返りを読み解くとき、CI が赤・実行中・全部 skipping のときに読む。

## 「CI の確認」の本文

承認済み・対象HEAD 一致・その他の条件が揃ったら、マージの前に PR の CI を確認する。**承認は CI の green の
代わりではない**（レビュワーが CI を見ずに承認していることがある）。

```bash
python3 <スキルのディレクトリ>/scripts/ci_state.py <PR番号> [-R <owner/name>]
```

返りの `state` は `red` / `draft` / `running` / `green` / `all-skipping` / `no-checks` / `unknown`（下の読み方どおり。
`all-skipping` と `draft` と `unknown` は green と読まない）。`failing` に赤のチェック名とリンクが入る。
Ready の時刻や head のワークフローを取得できなかったときは、`green` と読まず終了コード 2 と標準エラー出力で止まる
（取得失敗を「最初から Ready」と読むと、古い結果でマージしてしまう）。`ready_for_review` が1つも無いリポは待たない
（`ready_trigger` が `false`）。ワークフローを読めない・外部の CI のときは待つ側（`running`）に倒す。
実行ファイルは内部で次の2つを順に叩く（必須チェックがあれば1つ目、`no required checks` なら2つ目）:

```bash
gh pr checks <PR番号> [-R <owner/name>] --required --json name,bucket,link   # 必須チェックがあるとき
gh pr checks <PR番号> [-R <owner/name>] --json name,bucket,link              # 必須の設定が無いとき
```

- `--required` は、base ブランチに必須チェックの設定が無いと `no required checks reported` で**失敗と同じ
  終了コード（1）**を返す。傘ブランチ向きの孫 PR は、傘ブランチに保護が無く必須チェックが無いのがふつう。
  終了コードで赤と読まず、出力が `no required checks` なら必須ではなく**全チェック**（2行目のコマンド）で読む
- **PR が Draft なら、CI はまだ回っていないものとして扱う**（`gh pr view <PR番号> [-R <owner/name>] --json
  isDraft`）。check が何であっても green と読まない（`fail` / `cancel` があれば赤なのは変わらない）。
  PR は Draft で立てて、レビューを頼む直前に Ready にする（`pr-review-loop`「PR の Draft と Ready」）
- **Ready にした直後は、Ready の後に作られた実行が見えるまで「実行中」として待つ**（Draft の間の
  check が残っていて、先に読むと古い結果になる）。Ready の時刻は次で取り、check の `startedAt`
  （`--json name,bucket,startedAt`）と比べる:
  `gh api repos/<owner>/<name>/issues/<PR番号>/timeline --paginate --jq '.[] | select(.event=="ready_for_review") | .created_at'`
  （最後の行を使う）。何も出なければ最初から Ready の PR なので、この項は対象外。PR の head の
  ワークフローに `ready_for_review` が1つも無いリポは Ready で新しい実行が作られないので、待たずに
  現HEADの check を読む。外部の CI などで判断できないときは「実行中」として扱い、数分たっても
  現れなければ、マージせず人間に1行知らせる
- 読み方: `bucket` に `fail` / `cancel` が1つでもあれば**赤**。`pending` が1つでもあれば**実行中**。
  すべて `pass` / `skipping` で、**`pass` が1つ以上あれば green**。**全部 `skipping` で `pass` が1つも
  無ければ green と読まない**（Draft の間に飛ばされた実行は `skipping` で残る。まだ CI を通っていない）。
  Ready で、上の項の待ちも終わっているのに全部 `skipping` のままなら、マージせず人間に1行知らせる。
  PR のコミットから間もなくチェックが0件のときは**実行中**
  として待つ。0件が続き、リポに CI の設定（`.github/workflows/` や `.circleci/` など）が**無い**なら、
  CI の無いリポなのでこの条件は対象外にする（あるのに0件が続くなら、マージせず人間に1行知らせる）
- **green** → マージする（§3.6 手順3）
- **実行中** → マージしない。**バックグラウンドで見張る**。使える手段で:
  `gh pr checks <PR番号> --watch --required`（必須が無ければ `--required` を外す）を
  `run_in_background` で走らせて終了で呼び戻される、`Monitor`、または `/autopilot` の巡回に任せる、のどれでもよい
  （巡回は30分おき。待ちを縮めるには前の2つ）。`--watch` は新しい実行が現れる前には `skipping` だけを見て
  すぐ終わることがあるので、呼び戻されたら上の読み方で読み直す。**見張っているあいだ司令官は止まらず、次の孫を進める**（§3.5
  「依存の無い孫を先に進める」）。計画書の状況は `⏳ CI待ち (PR #XX)`。green になったら、承認の対象HEAD が
  まだ最新と前方一致していること、人間が「待て」と言っていないことを確認し直してからマージする
- **赤** → マージしない。孫の実装AI に戻す（下）。計画書の状況は `🔄 実装中`（備考に「CI赤で差し戻し」）に戻す

**赤を孫に戻す**: §5「AI間送信手順（二段構え）」で、孫の implementer に次の趣旨を1通送る。「PR #<番号> は
承認済みだが、HEAD <短縮SHA> の CI が赤い（チェック名: <name>、<link>）。原因を調べて修正し、
`/pr-review-loop` を新しいサイクルとして回してほしい。承認されたら司令官へ再び報告する」。本文に
ログを貼らない（孫が `gh` で見る）。孫の修正の push は `pr-review-loop`「PR の Draft と Ready」に従う
（まとめて1回で push する。分けるなら Draft に戻してから）。孫が修正して push すると承認の対象HEAD は古くなるので、再レビューの承認を
待つ（§3.6 手順3）。孫の implementer が既に終わって張り付いていれば、到達確認は「working になること」を
条件にしない（§5）。送れなければ `PushNotification` で人間に知らせる。同じ PR・同じ HEAD で再送しない

宣言のあるリポ（`pr-review-loop` の `child_pr_ci: narrowed`）では、孫 PR の CI の green は**絞った範囲の
green** で、全件の証拠ではない。司令官は、全件が傘→既定ブランチの PR の CI で流れることを最終 PR
（§3.4）で確認する。この節の「green」はあくまで孫 PR に付いたチェックの green である

**他リポの孫の PR は、この節の確認の対象外**（司令官はマージしない。マージするのは人間、そのリポが
既定ブランチへのマージを宣言していれば孫の `pr-review-loop`。孫が同じ「CI の確認」の読み方で確かめる）。
`⏳ 人間のマージ待ち` を人間へ通知するときは、その時点の CI の状態（green / 実行中 / 赤）を一言添える

**他リポの孫（§2.1）の PR は、base の条件（既定ブランチでない・計画書の傘ブランチと一致）で必ず弾かれる**（そのリポの既定ブランチへ
PR を出しているため）。承認済みでも司令官はマージせず、状況を `⏳ 人間のマージ待ち (PR
<owner/name>#XX)` にして人間に依頼する（そのリポが宣言していて孫がマージ済みなら、§3.3 のマージ検出で ✅ になる）。**既定ブランチの判定は、PR があるリポで行う。**
司令官の cwd（傘のリポ）で素の `gh repo view` を叩くと傘のリポの既定ブランチが返り、
別リポの PR の base と突合してしまうため、`-R` を必ず付ける:

```bash
gh repo view <owner/name> --json defaultBranchRef -q .defaultBranchRef.name
gh pr view <PR番号> -R <owner/name> --json baseRefName,reviews,commits
```

判定（承認・対象HEAD）の読み方は同じリポの孫と同じである。
