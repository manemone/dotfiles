# ADR: Muse Code にも人格のパーソナライズを連結した生成物で届ける

## ステータス

確定（2026-12-17）。ADR DOC-2612130308 の §3.3「`CLAUDE.machine.md` は Muse に届けない」を置き換える。
それ以外（§3.2 の `settings.json` の重ね方など）は引き継ぐ。DOC-2612130308 は書き換えない。

## 1. 背景

ADR DOC-2612130308 §3.3 は、Muse へ人格のパーソナライズ（`CLAUDE.machine.md`）を届けるには
`CLAUDE.md` と連結した生成物が要るとして、今回は作らないと決めていた。Muse でも Claude Code と同じ口調を
効かせたいという要望が出たので、届ける方へ変える。

## 2. 確かめた事実

Muse Code 1.5.0 を、一時ディレクトリの `HOME` と `--provider echo` で確かめた（セッションの記録に、読み込まれた
指示ファイルの印が残る）。1.4.28 の結果と変わらない。

- `~/.claude/CLAUDE.md` は user の指示として読まれ、その中の `@~/.claude/CLAUDE.machine.md` の行は展開されない
- `~/.config/muse/AGENTS.md` か `CLAUDE.md` を置くと、`~/.claude/CLAUDE.md` の**代わりに**読まれる（追加ではない）。
  symlink でも読まれる
- `~/.config/muse/rules/` のような、ユーザー単位で指示を追加できる置き場は無い

## 3. 決定

Codex と同じ方式にする（ADR DOC-2609162327 §6）。`claude/CLAUDE.md` の `@` の行を `CLAUDE.machine.md` の
中身に置き換えた生成物を、世代の外の固定パス（`<prefix>/muse/AGENTS.md`）に作り、
`~/.config/muse/AGENTS.md` からそこへ symlink する（`muse/deploy.sh`）。

- 生成は `generate_codex_agents_md()` を共有する（処理は2ファイルの連結だけなので、改名しない）
- `persona` / `persona --regen` が Codex と同じく再生成する。再配布は要らない
- `uninstall.sh` は symlink と生成物を消す。`settings.json` は従来どおり消さない
- `--rollback` / `--dev` は `current` を付け替えるだけで生成物を作り直さないので、案内に Muse を足し、
  `--status` に Muse の生成物の行を足す

却下した案: `CLAUDE.machine.md` だけを指す symlink。置き換えなので、`claude/CLAUDE.md` の内容が Muse から消える。
