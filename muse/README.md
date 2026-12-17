# Muse Code (muse)

## Overview

Muse Code（`muse`）の設定を配る。Muse の `settings.json` は Muse 自身も書くファイル（既読・同意・
`mcpServers`）なので、symlink せず、`deploy.sh` が既定とマシン固有の値を重ねて実ファイルを書き直す。

優先順位は **マシン固有 > 既定 > 既存の内容**。どちらにも無い項目は既存の値のまま残る。辞書は項目ごとに
重ね、配列は丸ごと置き換える。

| 層 | 置き場 |
|---|---|
| 既定 | [`muse/settings.json`](settings.json)（`tui.theme`） |
| マシン固有 | `${XDG_DATA_HOME:-~/.local/share}/dotfiles/muse-settings.machine.json`（git の管理外。手で作る） |
| 書き先 | `${XDG_CONFIG_HOME:-~/.config}/muse/settings.json` |

- 書き先の親ディレクトリが無いマシンでは何もしない
- `settings.json` かマシン固有のファイルが JSON として読めないときは、何も書かずに失敗する
- 中身が変わらなければ書かない
- `uninstall.sh` は `settings.json` を消さない
- 個人指示は `AGENTS.md` として別に配る（§4）
- 書き直しには `python3` が要る

## 1. Requirements

| Tool | Why | Install |
|---|---|---|
| **Muse Code** | 設定の読み取り元 | 各自インストールして `muse login` |
| **python3** | `settings.json` の重ね合わせ | OS のパッケージ |

## 2. Quick Start

```bash
./deploy-all.sh --only muse
```

## 3. マシンごとの設定

例えばこのマシンだけテーマを変える:

```json
{ "tui": { "theme": "<テーマ名>" } }
```

を `muse-settings.machine.json` に書いて配り直す。既定にある項目を Muse の画面で変えても、次の配布で
既定かマシン固有の値に戻る。マシン固有のファイルから項目を消しても、書き込み済みの値は `settings.json`
に残るので、要らなければそちらも消す。`mcpServers` は認証情報を含みうるので、既定には入れない。

## 4. 個人指示（`AGENTS.md`）

Muse Code 1.5.0 を一時ディレクトリの `HOME` と `--provider echo` で確かめた結果（1.4.28 から変わらない）:

- `~/.claude/CLAUDE.md` は user の指示として読まれる
- `@~/.claude/CLAUDE.machine.md` の行は展開されないので、そのままでは**マシンごとの人格のパーソナライズは届かない**
- `~/.config/muse/AGENTS.md` か `CLAUDE.md` を置くと、`~/.claude/CLAUDE.md` の**代わりに**読まれる
  （追加ではない）。symlink でも読まれる
- `~/.config/muse/rules/` のようなユーザー単位の追加の置き場は無い
- `~/.claude/skills/` のスキルは Muse が自分で読む

そこで（ADR DOC-2612171738）`deploy.sh` は、`claude/CLAUDE.md` の `@` の行を `CLAUDE.machine.md` の中身に置き換えた生成物
（`${XDG_DATA_HOME:-~/.local/share}/dotfiles/muse/AGENTS.md`。世代の外の固定パス）を作り、
`~/.config/muse/AGENTS.md` からその生成物へ symlink を張る。Codex と同じ仕組みで、生成の処理も共有する
（[codex/README.md](../codex/README.md)）。

- `CLAUDE.machine.md` を編集したら `persona`（編集して再生成）か `persona --regen`（再生成だけ）を実行する。
  再配布は要らない
- 既存の `~/.config/muse/AGENTS.md` が実ファイルなら `.backup` へ退避してから symlink を張る
- `uninstall.sh` は symlink と生成物を消す（`settings.json` は消さない）
