# ADR: Grok と Muse の既定の設定とマシン固有の設定を配る

## ステータス

確定（2026-12-13）。ADR DOC-2612040101 の §2.3 のうち「表示の設定は配らない」を置き換える
（フォルダの信頼を配らない判断はそのまま）。

## 1. 背景

Grok CLI と Muse Code の設定は各マシンで手で作っていた。どちらの設定ファイルも本体が自分で書き込むので、
symlink で丸ごと配ることはできない。

## 2. 確かめた事実

Grok 2.0.15:

- `$GROK_HOME/managed_config.toml` は `config.toml` より下の層として読まれる。一時ディレクトリで、
  `grok inspect` は symlink の場合もこの層を読み、ファイルを書き換えなかった
- 付属文書によると、このパスは組織の管理画面と同期する先でもある。実行ファイルには、サーバーが
  配らなくなったファイルを削除する処理の文言がある
- 署名の無い応答を返す偽のサーバーに `grok setup` を向けると、ファイルは変化しなかった。署名つきの
  同期の動きは確かめられていない
- **未確認: 個人のアカウントの通常の起動で、このファイルが残り続けるか**

Muse Code 1.4.28:

- `settings.json` に `schema_version` が無いと起動に失敗する
- `~/.claude/CLAUDE.md` は読むが `@` の行は展開しない。`~/.config/muse/AGENTS.md`・`CLAUDE.md` は
  追加ではなく置き換えになる

## 3. 決定

### 3.1 Grok は `managed_config.toml` を実ファイルで書き出す

マシン固有の値は、もともと優先順位が上の `config.toml` に書けば済むので、TOML のマージは要らない。
symlink にすると、同期の書き込みが世代の中へ届きうるため、写しを置く。配布元の先頭行を印にし、印の無い
既存のファイル（symlink を含む）は配布でも `uninstall.sh` でも触らない。同期で消されると既定が黙って
効かなくなるので、`deploy-all.sh --status` が「無い」「配布元と違う」を表示する。

却下した案:

- **symlink**: 上記のとおり世代が書き換わりうる
- **`config.toml` へのマージ**: Grok 自身も書くファイルで、TOML を書き直す仕組みも要る

既定に入れるのは `ui.permission_mode = "always-approve"`・`ui.status_line`・`models.default = "default"`。
`permission_mode` は承認の確認を省くので、README に明記し、マシンごとに `config.toml` で戻せるようにする。
`models.default_reasoning_effort` は入れない。

### 3.2 Muse は `settings.json` に重ねる

優先順位はマシン固有 > 既定 > 既存の内容。どちらにも無い項目（既読・同意・`mcpServers`）は残し、読めない
ファイルは上書きしない。`schema_version` は本体の値なので上書きせず、無いときだけ `1` を補う。
`mcpServers` は認証情報を含みうるので既定に入れない。

### 3.3 `CLAUDE.machine.md` は連結した生成物で Muse に届ける

当初は届けず、「届けるには `CLAUDE.md` と連結した生成物を `~/.config/muse/` に置く必要がある。今回は
作らない」としていた。マシンごとの人格のパーソナライズ（口調）を Muse にも効かせたいという要望が出たため、
作る方へ変える（2026-12-17）。

Muse 1.5.0 で確かめ直した結果は 1.4.28 と同じで、`~/.config/muse/AGENTS.md`・`CLAUDE.md` は
`~/.claude/CLAUDE.md` の置き換えになり（symlink でも読まれる）、`@` の行は展開されず、ユーザー単位で
追加の指示を置く場所も無かった。このため方式は Codex と同じにする（ADR DOC-2609162327 §6）。
`claude/CLAUDE.md` の `@~/.claude/CLAUDE.machine.md` の行を `CLAUDE.machine.md` の中身に置き換えた生成物を
世代の外の固定パス（`<prefix>/muse/AGENTS.md`）に作り、`~/.config/muse/AGENTS.md` から symlink する。
生成は `generate_codex_agents_md()` を共有する。`persona` が Codex と同じく再生成し、`uninstall.sh` は
symlink と生成物を消す。

却下した案: `CLAUDE.machine.md` だけを指す symlink。置き換えなので `claude/CLAUDE.md` の内容が Muse から
消える。
