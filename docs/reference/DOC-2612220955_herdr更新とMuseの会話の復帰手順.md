# Herdr の更新と Muse の会話の復帰手順

Herdr が 0.9.2 以降なら、再起動のあと Muse の会話は元のペインへ自動で戻る（理由と試験の結果は ADR DOC-2612220956）。
0.9.2 より前から更新するときの1回だけは自動で戻らないので、先にペインと会話の対応を控え、更新のあとに開き直す。

動いている版は `rebootctl status` の「Herdr サーバ」の行で分かる。0.9.2 より前なら警告も出る。

## 1. 更新する（0.9.2 より前から）

**サーバを止めると、Herdr の全ペインのプロセスが終わる。** 会話は手順4のあとに戻るが、作業中のターンや、ペインで直接走らせている
コマンド（学習・ビルド・開発サーバなど）は戻らない。区切りのよいときに、**Herdr の外の端末**（Windows Terminal で直接開いた WSL）で行う。

コマンドは、このリポジトリのルートで打つ。

1. **全部の会話が作業中でないことを確かめ、Muse の会話を控える。**

   ```bash
   herdr agent list | grep -o '"agent_status":"[a-z]*"' | sort | uniq -c   # working が無いこと
   python3 docs/adr/probes/muse-restore/muse-panes.py save ~/.local/state/reboot-recovery/muse-panes.json
   ```

   「要確認」と出たペインは控えに入らない。そのペインの Muse の会話名を自分で控える。控えのファイルが既にあると止まるので、
   前の控えが要らなければ別の名前で保存する。

2. **元に戻せるように、今の Herdr と保存データを控える。**

   ```bash
   cp ~/.local/bin/herdr ~/.local/bin/herdr-old
   cp ~/.config/herdr/session.json ~/.config/herdr/session.json.before-update
   ```

3. **更新する。** この時点では、動いているサーバは古い版のまま。

   ```bash
   herdr update
   ```

   `--handoff`（ペインを残したままサーバを入れ替える）は使わない。更新前の版は、64枚を超えるペインを引き継げない。
   Herdr 自身も試験的な機能としている。

4. **サーバを止めて、新しい版で開き直す。**

   ```bash
   herdr server stop
   herdr
   ```

   ペインと、Claude・Codex・Grok・OpenCode の会話は Herdr が戻す。`rebootctl boot` は使わない（起動時の差し込み口
   `boot.d` の処理も、もう一度走るため）。

5. **Muse の会話を開き直す。** 1行目は何をするかを出すだけ。内容を見てから2行目で送る。

   ```bash
   python3 docs/adr/probes/muse-restore/muse-panes.py restore ~/.local/state/reboot-recovery/muse-panes.json
   python3 docs/adr/probes/muse-restore/muse-panes.py restore ~/.local/state/reboot-recovery/muse-panes.json --send
   ```

   次のペインは飛ばして理由を出す: ペインが無い・会話がもう開いている・別のエージェントが動いている・作業フォルダが違う・
   シェルの入力待ちでない。

6. **integration を新しい版に入れ直す。** `herdr integration status` で `outdated` と出たものだけでよい。

   ```bash
   herdr integration status | grep outdated
   herdr integration install claude   # codex / grok / opencode も同じ
   ```

   `claude` は `~/.claude/settings.json` の `SessionStart` の登録（`matcher`）も書き換える。`settings.machine.json` に古い登録が
   あると、次の `deploy-all.sh` で古い `matcher`（`*`）に戻る。そろえるなら `settings.machine.json` の側も新しい登録にする。

7. **確かめる。** `rebootctl status` に新しい版が出て、警告が消えていること。

### 更新のあと、控えを消してよい時期

Muse は、発言を送ったときやターンが終わったときに復帰のコマンドを Herdr へ知らせる。**開き直しただけで発言していない会話は、
次の再起動でも自動では戻らない。** 全部の会話で1回ずつやり取りするまでは控えを残し、その前に再起動したら手順5をもう一度行う。
知らせ終わった会話の数は次で分かる（Herdr が保存するまで数秒かかる）。

```bash
tr -d ' \n' <~/.config/herdr/session.json | grep -o '"muse","resume"' | wc -l
```

## 2. 更新前の版に戻す

更新と同じく全ペインのプロセスが終わるので、会話が作業中でないことを確かめ、Herdr の外の端末で行う。

1. **今の Muse の会話を、更新前とは別の名前で控える。** 更新のあとに始めた会話も戻すため。

   ```bash
   python3 docs/adr/probes/muse-restore/muse-panes.py save ~/.local/state/reboot-recovery/muse-panes-rollback.json
   ```

2. **サーバを止め、今の保存データを別名で残してから、前の版で開く。**

   ```bash
   herdr server stop
   cp ~/.config/herdr/session.json ~/.config/herdr/session.json.before-rollback
   cp ~/.local/bin/herdr-old ~/.local/bin/herdr
   herdr
   ```

   0.9.5 の `session.json` は 0.9.0 でもそのまま開け、更新のあとに作ったペインも残る。

3. **Muse の会話を開き直す。** 「1. 更新する」の手順5を、`muse-panes-rollback.json` で行う。

前の版が今の `session.json` を開けなかったときだけ、更新前の控えに戻す。**更新のあとに作ったワークスペースとペインは、Herdr に出てこなくなる**
（`session.json.before-rollback` には残っている）。Muse の会話は更新前の控え `muse-panes.json` で開き直し、更新のあとに始めた会話は
「3. 控えが無いまま再起動したとき」のとおり手で開く。

```bash
herdr server stop
cp ~/.config/herdr/session.json.before-update ~/.config/herdr/session.json
herdr
```

入れ直した integration も、戻した版で `herdr integration install` をやり直す
（新しい integration と古い版の組み合わせは試していない）。

## 3. 控えが無いまま再起動したとき

Herdr のペイン（作業フォルダは残っている）で `muse resume` と打つと、その作業フォルダの会話の一覧が出るので、選んで開く。
同じ作業フォルダに会話がいくつもあるときは、タブ名と会話名を見比べて選ぶ。会話の ID が分かっていれば `muse resume <ID>`。

## 4. ふだんの再起動

0.9.2 以降で、一度でもやり取りした Muse の会話なら、何もしなくてよい。Muse の作業が途中だった場合も、会話が開くところまでで、
続きの指示は送らない（`herdr-resume` が再開を送るのは Claude だけ）。
