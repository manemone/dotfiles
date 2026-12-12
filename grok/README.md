# Grok CLI (grok)

## Overview

Grok CLI（`grok`）を Claude Code / Codex と近い使い勝手にする。Grok は Claude 互換の読み込み
（初期状態で有効）を持ち、次を `~/.claude` から自分で読むので、このツールは同じものを
`~/.grok` へ配らない（配ると二重に読み込まれる）。

- `~/.claude/CLAUDE.md`（個人指示）
- `~/.claude/skills/`（`skills/` が配るスキル）
- `~/.claude/settings.json` の permissions とフック

足りないのは1つだけで、Grok は `CLAUDE.md` の `@~/.claude/CLAUDE.machine.md` を展開しない。
そこで `deploy.sh` は、マシンごとの人格のパーソナライズ（[claude/README.md](../claude/README.md)）
を Grok のホームのルールとして symlink する。設計の理由は
[ADR DOC-2612040101](../docs/adr/DOC-2612040101_grok-support.md)。

| リンク先 | 指す実体 |
|---|---|
| `${GROK_HOME:-~/.grok}/rules/CLAUDE.machine.md` | 固定パスの `CLAUDE.machine.md`（世代を経由しない） |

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

## 3. マシンごとに手でする設定

deploy は `~/.grok/config.toml` と `trusted_folders.toml` を書き換えない。必要なら次を行う。

### 3.1 フォルダの信頼

信頼していないフォルダでは、Grok はリポの `AGENTS.md` を読まず、**対話では自分のフック
（`~/.claude/settings.json` の `git-guard.sh` を含む）も動かさない**。使うリポで一度
`grok --trust` で起動する（または会話中に `/hooks-trust`）。元のリポを信頼すれば、その
ワークツリーも信頼済みになる。

### 3.2 モデル名と文脈の使用率の表示

初期状態では非表示。`~/.grok/config.toml` に足す。

```toml
[ui.status_line]
type = "builtin"
items = ["cwd", "model", "context", "cost"]
```

利用枠の残りはこの行に出せない。会話中の `/usage`、またはシェルの `grok usage` で見る。

### 3.3 Herdr の連携

```bash
herdr integration install grok
```

## 4. 対象外

- `ocw-meter` は Grok の使用量と利用枠を `ingest` で記録する（ADR DOC-2612130314）。このディレクトリの設定は要らない
- `claude/settings.json` の `statusLine`（`ocw-meter snapshot-quota`）を Grok は読まない
- `session-state.sh` は Grok の会話の状態も記録するが、`herdr-resume` は Claude のペインの
  会話しか読まないので、再起動後に Grok の会話は再開されない
