# Grok CLI (grok)

## Overview

Grok CLI（`grok`）を Claude Code / Codex と近い使い勝手にする。Grok は Claude 互換の読み込み
（初期状態で有効）を持ち、次を `~/.claude` から自分で読むので、このツールは同じものを
`~/.grok` へ配らない（配ると二重に読み込まれる）。

- `~/.claude/CLAUDE.md`（個人指示）
- `~/.claude/skills/`（`skills/` が配るスキル）
- `~/.claude/settings.json` の permissions とフック

指示の側で足りないのは1つだけで、Grok は `CLAUDE.md` の `@~/.claude/CLAUDE.machine.md` を展開しない。
そこで `deploy.sh` は、マシンごとの人格のパーソナライズ（[claude/README.md](../claude/README.md)）
を Grok のホームのルールとして symlink する。あわせて、既定の設定を `managed_config.toml` として書き出す
（§3）。設計の理由は [ADR DOC-2612040101](../docs/adr/DOC-2612040101_grok-support.md) と
[ADR DOC-2612130308](../docs/adr/DOC-2612130308_grok-muse-settings.md)。

| 配布先 | 内容 |
|---|---|
| `${GROK_HOME:-~/.grok}/rules/CLAUDE.machine.md` | 固定パスの `CLAUDE.machine.md` への symlink（世代を経由しない） |
| `${GROK_HOME:-~/.grok}/managed_config.toml` | [`grok/managed_config.toml`](managed_config.toml) を写した実ファイル |

## 1. Requirements

| Tool | Why | Install |
|---|---|---|
| **Grok CLI** | 設定の読み取り元 | 各自インストールして `grok login` |

`${GROK_HOME:-~/.grok}` が存在しないマシンでは何もしない（ディレクトリを新規作成しない）。

## 2. Quick Start

```bash
./deploy-all.sh --only claude,grok
```

`claude` を一度もデプロイしていないマシンでは固定パスの実体がまだ無く、リンクは宙に浮く
（Grok はエラーを出さずに無視する）。パーソナライズの編集は `persona`。次に始めた会話から
反映される。

## 3. 設定

### 3.1 配る既定（`managed_config.toml`）

Grok は `managed_config.toml` を `config.toml` より下の層として読む。dotfiles は次を配る。

| 項目 | 値 |
|---|---|
| `ui.permission_mode` | `always-approve` |
| `ui.status_line` | 組み込みの状態行（`cwd`・`model`・`context`・`cost`） |
| `models.default` | `default`（画面で Auto と出るモデル） |

> **`always-approve` は、操作の承認の確認を省く設定。** `deny` ルール・フック・一部の `ask` ルールは
> 引き続き効く（ただし信頼していないフォルダの対話ではフックが動かない。§3.3）。確認を出したい
> マシンでは §3.2 のように上書きする。

dotfiles が配る `~/.claude/settings.json` に `permissions.ask` / `deny` は無い。Grok はこのルールを読むと、
ルールと照合できないコマンド（`$(...)`・制御構文・再帰検索など）まで確認に回すため。`main` / `master` への
push と秘密ファイルは、フックが拒否する（[claude/README.md](../claude/README.md) §3.5・§3.7）。
**`settings.machine.json` に `ask` / `deny` を1件でも足すと、Grok の確認が戻る。** 自前の
`.claude/settings.json` に持つリポでも同じ。

状態行に利用枠の残りは出せない。会話中の `/usage`、またはシェルの `grok usage` で見る。

先頭行は dotfiles が書いた印。印の無い `managed_config.toml`（組織の設定が同期されたもの、手で作った
もの、symlink）があるマシンでは、配布も `uninstall.sh` も警告して触らない。

Grok はこのパスを組織の管理画面とも同期するため、消されたり書き換えられたりすると既定が効かなくなる。
次で確かめ、`./deploy-all.sh --only grok` で配り直す（組織の設定に置き換わっていた場合は印が無いので
上書きしない）。

```bash
grok inspect --json | jq .configSources   # managed_config.toml の層があるか
./deploy-all.sh --status                  # 無い・配布元と違うを表示する
```

### 3.2 マシンごとに変える（`config.toml`）

`~/.grok/config.toml` に書いた値が既定に勝つ。deploy はこのファイルを書き換えない。例えば承認の確認を
出すようにする:

```toml
[ui]
permission_mode = "ask"
```

### 3.3 フォルダの信頼

deploy は `trusted_folders.toml` を書き換えない。信頼していないフォルダでは、Grok はリポの `AGENTS.md` を
読まず、**対話では自分のフック（`~/.claude/settings.json` の `git-guard.sh` を含む）も動かさない**。使う
リポで一度 `grok --trust` で起動する（または会話中に `/hooks-trust`）。元のリポを信頼すれば、その
ワークツリーも信頼済みになる。

### 3.4 Herdr の連携

```bash
herdr integration install grok
```

## 4. 対象外

- `ocw-meter` は Grok の使用量と利用枠を `ingest` で記録する（ADR DOC-2612130314）。このディレクトリの設定は要らない
- `claude/settings.json` の `statusLine`（`ocw-meter snapshot-quota`）を Grok は読まない
- `session-state.sh` は Grok の会話の状態も記録するが、`herdr-resume` は Claude のペインの
  会話しか読まないので、再起動後に Grok の会話は再開されない
