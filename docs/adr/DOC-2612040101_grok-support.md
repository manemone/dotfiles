# ADR: Grok CLI へは足りないものだけを配る

## ステータス

確定（2026-12-04）。§2.3 の「表示の設定は配らない」は
[ADR DOC-2612130308](DOC-2612130308_grok-muse-settings.md)（2026-12-13）で置き換えた。

## 1. 背景

Grok CLI を Claude Code / Codex と近い使い勝手で使えるようにする。Grok 2.0.9（Linux）で
確かめた事実は次のとおり。

- `~/.claude/CLAUDE.md`・`~/.claude/skills/`・`~/.claude/settings.json` の permissions と
  フックを、Claude 互換の読み込みとして初期状態で読む
- `@~/.claude/CLAUDE.machine.md` の取り込み行は展開しない
- `$GROK_HOME/rules/*.md` はフォルダの信頼によらず読み、symlink もたどる。この置き方で、
  会話の一人称・語尾が指定どおりになることを確認した
- シェル実行のフック入力は `tool_name` が `run_terminal_command`（`matcher: "Bash"` には
  別名として一致する）

## 2. 決定

### 2.1 配るのは `CLAUDE.machine.md` への symlink 1本

`grok/deploy.sh` は固定パスの `CLAUDE.machine.md` を `$GROK_HOME/rules/` へ symlink する。
`$GROK_HOME` が無いマシンでは何もしない（ADR DOC-2608272128 §2.3 と同じ判断）。

却下した案:

- **Codex のように `AGENTS.md` を連結生成する**: Grok は追加のルールファイルを読めるので、
  生成も再生成も要らない
- **`CLAUDE.md` やスキルを `~/.grok` にも配る**（`skill_agents()` に grok を足す）: Grok は
  `~/.claude` を読むので、同じ内容が二重になりうる

Claude 互換の読み込みを無効にしたマシンでは、指示もスキルも Grok に届かない。その設定は
想定しない。

### 2.2 `git-guard.sh` は `run_terminal_command` も判定する

Grok は `git-guard.sh` を実行するが、`tool_name` が `Bash` でないため素通しになっていた。
保護ブランチ向きの `gh pr merge` を Grok でも止めるため、判定対象に加える（判定の内容は
ADR DOC-2609121719 / DOC-2611261545 のまま）。

信頼していないフォルダの対話では Grok がフックを動かさないので、そこでは止まらない。

2026-12-14 追記: `permissions.ask` / `deny` は配らないことにし、残す保護はフックへ移した（ADR
[DOC-2612140118](DOC-2612140118_permission-rules-to-hooks.md)）。

### 2.3 フォルダの信頼と表示の設定は配らない

- 信頼: 元のリポの登録1つでワークツリーも信頼済みになるので、`bin/ocw` は変更しない
  （Codex はパスごとなので `ocw` が追記している）
- 状態行: （ADR DOC-2612130308 で置き換え。`managed_config.toml` で既定を配る）
  `~/.grok/config.toml` は Grok 自身も書くマシンごとのファイルなので、手順を
  `grok/README.md` に載せるだけにする

## 3. 対象外

`ocw-meter` での Grok の使用量記録は、この ADR では扱わない（後に記録することにした。ADR DOC-2612130314）。
