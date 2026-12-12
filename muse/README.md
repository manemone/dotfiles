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

## 4. 個人指示（`CLAUDE.md`）

Muse 1.4.28 を一時ディレクトリの `HOME` と `--provider echo` で確かめた結果:

- `~/.claude/CLAUDE.md` は user の指示として読まれる
- `@~/.claude/CLAUDE.machine.md` の行は展開されないので、**マシンごとの人格のパーソナライズは届かない**
- `~/.config/muse/AGENTS.md` か `~/.config/muse/CLAUDE.md` を置くと、`~/.claude/CLAUDE.md` の**代わりに**
  読まれる。追加で読ませる置き場ではないので、dotfiles はここへ何も置かない
- `~/.claude/skills/` のスキルは Muse が自分で読む
