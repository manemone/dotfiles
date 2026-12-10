# ADR: machine 設定の `hooks` を配布物の `hooks` にイベントごとに連結する

## ステータス

決定（2026-12-10）。issue #117 への対処。ADR [DOC-2609121719](DOC-2609121719_git-operation-permission-policy.md)
§3.6 が「落とし穴」として書いた状態（machine 側の `hooks.PreToolUse` が配布物の `git-guard.sh` の登録を消す）を、
本決定で無くす。

## 1. 背景

`claude/deploy.sh` の `merge_claude_settings` は、配布物の `claude/settings.json` と machine 設定
（`settings.machine.json`）をマージして `~/.claude/settings.json` を生成する。連結していたのは `permissions` と
`autoMode` のリストだけで、`hooks` は他の辞書型のキーと同じく `dict.update()` で1段だけマージしていた。
そのため machine 設定に `hooks.PreToolUse` を1件でも書くと、配布物の `PreToolUse` が丸ごと置き換わり、
`gh pr merge` の base を判定する `git-guard.sh`（ADR DOC-2609121719）の登録が黙って消えた。
dry-run・本番・`--status` のどれも警告を出さず、実際にこれを踏んだマシンでは machine 設定へ `git-guard.sh` の
エントリを書き写して凌いでいた。

## 2. 決定

- machine 設定の `hooks` は、**イベント名ごとに**配布物の配列の後ろへ連結する。JSON として等しいエントリ
  （キーの順を無視して比べる）は重複させない。`permissions` のリストと同じ扱いである
- 配布物に無いイベント（`SessionStart` など）は machine 側の値をそのまま入れる
- 配布物が配列で持つイベントに配列でない値（`null` など）が来たとき、および machine 側の `hooks` 自体が
  辞書でない（`null`・`[]` など）ときは、machine 側の値を無視して配布物を残す。置き換えると、`null` を1つ書くだけで
  `git-guard.sh` を外せてしまい、連結にした意味が無くなるため。警告は出さない
- **machine 設定から配布物のフックを外す手段は作らない。** 外したい用途が今のところ無いため。
  必要になったら、無効化するエントリの一覧のような別の仕組みで扱う
- `hooks` 以外の辞書型のキーの扱いは変えない

回帰は `tests/deploy_smoke.sh` のシナリオ10が見る（machine 側に `PreToolUse` を書いても `git-guard.sh` が
1件残る・machine 側のエントリが足される・同じエントリは畳まれる・machine 側が触れないイベントは配布物のまま）。

## 3. 帰結

- これまで `claude/README.md` に書いていた「machine 設定で `"PreToolUse": []`（`PostToolUse` も同様）を書けば
  配布物のフックを無効化できる」は使えなくなった。無効化は配布物 `claude/settings.json` 側を変えて行う
- 配布物と同じフックを machine 設定へ書き写していると、値が完全に等しければ1件に畳まれるが、`timeout` などが
  1つでも違えば2件とも登録され、同じスクリプトが2回走る。書き写しは消してよい
- 生成物 `~/.claude/settings.json` へ Herdr が実行時に書き足すフックが、machine 設定に無ければ deploy で
  消える件（`claude/README.md` の注意の節）は、本決定の前後で変わらない（deploy は生成物の `hooks` を読まない）

## 4. 却下案

### 4.1 警告だけを出す

machine 側が `PreToolUse` を持つときに deploy が警告する案。警告を見落とせば `git-guard.sh` が外れたままになり、
唯一の機械的な歯止めが黙って外れる経路そのものは残る。無人で deploy されることもあるので採らなかった。

### 4.2 連結と同時に無効化の一覧を用意する

machine 側に「外す配布物のエントリ」を書けるようにする案。使う予定が無い仕組みを足すことになり、しかも
`git-guard.sh` を machine 設定1行で外せる経路を新たに作る。必要になってから決める。
