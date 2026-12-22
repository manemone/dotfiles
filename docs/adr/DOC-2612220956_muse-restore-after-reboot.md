# ADR: 再起動のあとの Muse の会話の復帰は Herdr 0.9.2 以降に任せ、dotfiles では作らない

## ステータス

確定（2026-12-22）。ADR DOC-2611151247 / DOC-2611151248 の復帰の流れは変えない。

## 1. 背景

Windows / WSL の再起動のあと、Herdr は Claude・Codex・Grok・OpenCode の会話を元のペインで開き直すが、Muse の会話だけは
シェルのままで、手で `muse resume` する必要があった。Herdr は、エージェントから知らされた会話を `session.json` に残し、
再起動のあとに開き直す。`herdr integration install` の一覧に Muse は無い。

## 2. 確かめた事実（2026-12-22、Muse Code 1.5.1）

**Muse は自分で知らせている。** 組み込みのプラグイン `herdr` が、`UserPromptSubmit`・`Stop`・`PostToolUse` などのフックから
`pane.report_agent` を呼び、`resume_argv = ["muse", "resume", <会話の ID>]` を付ける。`SessionStart` のフックは無い。

**受け取れるのは Herdr 0.9.2 以降。** 0.9.2 のリリースノートに、エージェントが自分の復帰コマンドを知らせる機能が載っている。
0.9.0 では、発言のあとも `session.json` に残らなかった。

**試験。** `HOME` を一時ディレクトリに分けた Herdr で、Muse は `--provider echo`、Claude は偽の実行ファイルにして確かめた。

| 試したこと | 結果 |
|---|---|
| 0.9.5 で Muse に1回発言し、サーバを `kill -9` して起動し直す | 同じペインで同じ会話が開く |
| そのまま発言せずに、もう一度 `kill -9` | 同じ会話が開く |
| `herdr server stop` で止めて起動し直す | 同じ会話が開く |
| 0.9.0 の Muse 2本を控え、`herdr update` → `kill -9` → `rebootctl boot` | Muse は2本とも戻らない。`muse-panes.py restore --send` で2本とも開く |
| 控えから開き直しただけで、発言せずに再起動 | 戻らない |
| 開き直して発言し、約6秒後に `session.json` に載ってから再起動 | 戻る（載る前の約4秒で落とすと戻らない） |
| 0.9.5 での `rebootctl boot`・`herdr-resume recover` | サーバの起動・ワークスペース待ち・偽の Claude への再開の送信・管制の起動まで動く |
| 0.9.5 の `session.json` を 0.9.0 で開く | ペインと Claude は戻る。Muse は戻らない |

確かめていないこと: Windows の再起動そのもの、`--provider echo` 以外の Muse、本物の Claude への 0.9.5 での再開の送信
（偽の Claude では文は届いたが、`herdr-resume` の結果は `unconfirmed`〈届いたか未確認〉だった）。

## 3. 決定

- 復帰は Herdr 0.9.2 以降と Muse の組み込みの仕組みに任せる。dotfiles にフック・記録・送信の処理は足さない
- `rebootctl status` は動いているサーバの版を出し、0.9.2 より前なら Muse が戻らないことを警告する。古いサーバのままだと、
  次に再起動するまで気づけないため
- 更新のときの1回だけ使う控えと開き直しは、`docs/adr/probes/muse-restore/muse-panes.py` と手順書 DOC-2612220955 に置く。
  1回きりなので `~/bin` へは配らない
- `herdr-resume` は変えない。Muse には再開の指示を送らず、従来どおり「Claude 以外」として報告に載せる

`muse-panes.py` は、ペインで前面にある Muse の pid と、会話のフォルダの `.session.lock` にある pid を突き合わせて会話の ID を決める。
強制終了で残ったロックを数えないよう、その pid のプロセスがロックのファイルを開いているものだけを使う。
1つに決まらないペインは控えず、開き直すときも、作業フォルダが同じでシェルの入力待ちのペインにだけ送る。

## 4. 却下した案

- **dotfiles の Muse のフックで会話の ID を Herdr へ知らせる**: Muse 自身が知らせているので、同じ処理が二重になる
- **ペインと会話の対応を dotfiles で常に記録し、`rebootctl boot` で `muse resume` を送る**: 0.9.0 のままでも動くが、Herdr の更新で
  要らなくなる仕組みを保守し続けることになる。更新後は Herdr の復帰と重なり、会話が二重に開くおそれもある
- **`herdr update --handoff` でペインを残したまま更新する**: 0.9.0 は64枚を超えるペインを引き継げず（0.9.1 のリリースノート）、
  Herdr も試験的な機能としている

## 5. 受け入れる制約

- 開いてから一度もやり取りしていない会話と、最後の発言から数秒以内に落ちた新しい会話は戻らない
- Muse 側の知らせる処理が無くなったり変わったりすると、復帰も止まる。`session.json` に `muse resume` が載っているかで分かる
  （手順書 DOC-2612220955 §1）
