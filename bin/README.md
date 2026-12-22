# CLI Tools (bin)

## Overview

自作 CLI ツール集。`~/bin/` に symlink して使う。

| Tool | Purpose |
|---|---|
| `ocw` | Git worktree 作成・管理。Herdr 連携で commander/implementer/reviewer の三面体制を自動セットアップ（`--no-commander` で commander を省いた2面体制にできる） |
| `claude-ds` | Claude Code を DeepSeek API 経由で実行するラッパー |
| `ocw-meter` | LLM費用・Claude利用枠の観測基盤。既存ログを事後に集計する。`event` / `bind-pr` / `snapshot-quota` はfail-open、`report` / `ingest` / `validate` / `prune-diagnostics` はfail-loud（`report` は自動でingestを実行し、`prune-diagnostics --apply` は診断ファイルを削除する） |
| `persona` | このマシンでの人格のパーソナライズ（口調など。`CLAUDE.machine.md`）を編集し、Codex 向け生成物（`AGENTS.md`）を再生成する単一の入口 |
| `dfup` | ローカルマシン → 共有サーバのファイルアップロード。`~/dfxfer/<宛先>/out/` に置いたものを、引数なし1コマンドでリモートの `~/dfxfer/inbox/` へ送る |
| `dfdown` | 共有サーバ → ローカルマシンのファイルダウンロード。リモートの `~/dfxfer/outbox/` の中身を、引数なし1コマンドで `~/dfxfer/<宛先>/in/` へ落とす |
| `rebootctl` | Windows の勝手な再起動からの復帰の入口。`pause` / `resume` で起動タスクを一時的に止める・戻す。`status` で再起動ポリシー・最終起動時刻・Herdr の生死を読み、`setup` で管理者 PowerShell に貼るコマンドを表示し、`boot` で WSL 起動後に Herdr を起こして会話の再開を呼び、`watch`（cron から1時間おき）で再起動待ちのときだけ管制の会話へ予告を頼む |

## 1. Requirements

| Tool | Why | Install |
|---|---|---|
| **Git** | worktree 操作 (`ocw`) | Built-in on most systems |
| **Python 3** | JSON パース (`ocw` Herdr モード) | `mise use python@latest` |
| **claude** (CLI) | `claude-ds` の実体 | `npm install -g @anthropic-ai/claude-code` |
| **DeepSeek API key** | `claude-ds` の認証 | `~/.config/deepseek/api_key` に保存 |
| **VS Code** `code` CLI (optional) | `ocw` のデフォルトモードで worktree を開く | `code` コマンドを PATH に通す（macOS: Cmd+Shift+P → "Shell Command: Install 'code' command in PATH"） |
| **Herdr** (optional) | `ocw --herdr` のマルチペイン管理 | Herdr プロジェクトのインストール手順に従う（スタティックリンクされたバイナリとして配布） |
| **`$EDITOR`** | `persona`（編集モード。`--regen` のみなら不要） | 通常のシェル環境変数として設定。引数付きでもよい（例: `export EDITOR=vim`、`export EDITOR="code --wait"`） |
| **rsync** | `dfup` / `dfdown` のファイル転送 | macOS: 同梱（2.6.9 / openrsync）。Linux: `apt install rsync` |
| **ssh** | `dfup` / `dfdown` の転送経路。宛先は `~/.ssh/config` の `Host` エイリアスで指定する | Built-in on most systems |
| **rsync 3.x** (日本語ファイル名を扱うなら必須) | `--iconv` によるファイル名の正規化 | macOS: `brew install rsync`（Homebrew が無ければ `sudo port install rsync`。MacPorts） |

> **日本語（非 ASCII）のファイル名を送受信するなら、macOS では `brew install rsync`（Homebrew が無ければ `sudo port install rsync`）を強く推奨します。**
> macOS が同梱する rsync は 2.6.9、新しめの macOS では openrsync で、どちらも **3.0 で入った
> `--iconv` を持ちません**。`--iconv` 無しで転送すると、macOS 側の NFD（濁点・半濁点が
> 別の符号位置に分かれた形）がそのまま Linux 側へ渡り、**見た目は同じなのに別名のファイル**
> として保存されます。`dfup` / `dfdown` はこれを検出しても**エラーにはせず**、警告を1行出して
> 素の転送を続けます（ASCII のファイル名しか扱わないなら、そのままで実害はありません）。

## 2. Quick Start

新規マシンでは単体の `bin/deploy.sh` ではなく、リポジトリルートの `deploy-all.sh` を実行してください。
`$HOME` 側のリンクは `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/` 配下の配布実体を経由しており、
これを作るのは `deploy-all.sh` だけです。`current` がまだ無い状態で `bin/deploy.sh` を単体実行すると、
エラーで終了し `./deploy-all.sh` の実行を案内されます。

```bash
# 1. リポジトリルートから実行
cd ~/.dotfiles
./deploy-all.sh --only bin

# 2. Restart your shell (or source ~/.zshrc) so ~/bin is on PATH
exec $SHELL -l

# 3. Verify
which ocw
which claude-ds
which dfup
which dfdown
```

すでに一度 `deploy-all.sh` を実行済みで配布実体（`current`）が存在するなら、
`bin/` ディレクトリから単体の `./deploy.sh` を実行しても構いません。

> **Note**: `~/bin` の PATH 追加は `zsh/.zshrc` が担っています。bash 等他のシェルを使う場合は、各自で `~/bin` を PATH に通してください。

The deploy script:
- Creates `~/bin/` directory if missing
- Symlinks `ocw`, `claude-ds`, `ocw-meter`, `persona`, `dfup`, `dfdown`, `herdr-resume`, and `rebootctl` into `~/bin/`
  （`dfxfer-lib.sh` は `dfup` / `dfdown` が実体のパスから source する共有ライブラリなので、`~/bin` へは symlink しません）

## 3. What's Included

### 3.1 ocw — Opinionated Claude Worktree

Git worktree を作成し、オプションで Herdr マルチペイン環境をセットアップする。

```bash
# 基本的な worktree 作成（VS Code で開く）
ocw my-feature

# スラッシュ入りの名前（ブランチ名の名前空間をそのまま使える）
ocw feature/foo

# Herdr 連携（commander/implementer/reviewer の3ペイン。エージェントは commander だけ起動）
ocw --herdr my-feature

# Herdr 連携（commander を省いた implementer/reviewer の2ペイン。エージェントは implementer だけ起動）
ocw --herdr --no-commander my-feature

# 起動していないペインのエージェントを後から起動する（そのペインのシェルで）
ocw agent reviewer

# 司令官・実装の孫が自分のペインへ /compact を送り、compact の完了後に続きの1通も送る（Herdr のペイン内でのみ。他のペインへは送れない）
ocw self-compact "復帰メモ <パス> を最初に読む。正典は計画書 <パス>"
# 使い方だけ見たいときは -h / --help（何も送らない）。"-" で始まる引数は指示として送らず、エラーにする
ocw self-compact --help

# UI 確認を、サブエージェントではなく別のペインの確認役に頼む（実装役のペインで。使い方は「UI 確認役に頼む」節）
ocw checker /tmp/ui-check-001 --wait 540   # Bash ツールのタイムアウトは 600000 ms にして打つ

# Herdr のワークスペースラベルを指定（ペインの claude の会話名にも使われる）
ocw --herdr --label "myrepo :: タイトル" my-feature

# ベースブランチを指定
ocw new --herdr my-feature origin/main

# worktree 削除
ocw rm my-feature
ocw rm -f my-feature  # 強制削除（マージ済み判定による拒否・未コミット変更のチェックを迂回する）
ocw docker-orphans     # 作業ツリーが無いのに残っている compose プロジェクトを一覧（--rm で削除）

# worktree 一覧
ocw ls

# ラベルの接頭辞（git config ocw.labelPrefix。未設定ならリポ名）を1行で出力
ocw label-prefix
```

**コマンド構文・オプション一覧、および挙動の事実（`git config ocw.*` の5キー・プレースホルダ・
命名規則・`ocw rm` の解決規則とマージ済み判定・Herdr ペイン構成・環境変数・`ocw-meter`
連携）は、すべて `ocw help` に一次情報源がある。** ここには再掲しない。

```bash
ocw help         # コマンド構文（synopsis）+ topic 一覧
ocw help config  # ワークツリーの作成先、git config ocw.* の5キー
ocw help naming  # 名前 → ブランチ名・ディレクトリ名の変換規則
ocw help rm      # ocw rm の解決規則・マージ済み判定
ocw help herdr   # -H / --no-commander / --label のペイン構成・グループ・会話名・ocw agent・ocw self-compact
ocw help checker # ocw checker（UI 確認役）のリクエストの形・ペインの扱い・--wait
ocw help meter   # ocw-meter 連携（run_id）
ocw help env     # 環境変数
ocw help all     # 全 topic を連結
```

**Codex の信頼設定。** `ocw` はワークツリーを作るとき、`~/.codex/config.toml`（`CODEX_HOME` があればそちら）へ
そのワークツリーのパスだけの `trust_level = "trusted"` を追記し、`ocw rm` で自分が足した分だけ消す
（目印の注釈行で見分ける）。Codex は信頼をパスごとに覚えるため、これが無いとワークツリーごとに
「Trust this folder?」が出て止まる。`~/.codex` が無ければ何もしない。既に同じパスの項目、またはリポジトリ根の項目（`untrusted` を含む）があれば足さない。
`codex/deploy.sh` と `deploy-all.sh` は `config.toml` を書かないので、足した項目は消えない。

### UI 確認役に頼む（`ocw checker`）

実装役が UI の見た目を確認したいとき、サブエージェントに頼む代わりに、同じ Herdr ワークスペースに
確認役のペインを足して頼む。確認役は普通の会話なので、人間が横から見られ、`ocw self-compact` もできる。
既定は Claude の Sonnet（`OCW_CHECKER_COMMAND` で上書き。既定値 `claude --model sonnet`）。Sonnet の消費は
サブスクの週の上限に効く。なぜ Claude か・なぜこの形かは ADR
[DOC-2611032105](../docs/adr/DOC-2611032105_ui-checker-pane.md) を参照。

**実装役から頼む手順（実装役のペインで）:**

1. リクエスト用のディレクトリを作る（`mktemp -d`。パスに引用符・`$`・バッククォート・改行を入れない）
2. 次の2ファイルを置く
   - `shoot.sh` — 撮影スクリプト。確認役はこれを `sh` でそのまま流す（書き換えず、撮影方法を探し直さない）。
     撮った画像などの出力先はこのディレクトリの下（例 `out/`）にする。起動するサーバや前提は、スクリプトの中で
     立てる（確認役は環境を組み立てない）
   - `checklist.md` — 確認項目。1項目1行で、判定の基準（何が見えれば OK か）と、見る画像のパスを書く
3. `ocw checker <リクエストのディレクトリ> --wait 540` を、Bash ツールのタイムアウトを 600000 ms（上限）にして打つ（既定の 120 秒だと途中で打ち切られる）。初回は確認役のペインが実装役の下に分割されて起動し、
   2回目以降は生きている確認役へそのまま送る（文脈を引き継ぐ。膨らんだら確認役が自分で `ocw self-compact` する。依頼文でそう頼んでいる）。
   `--wait` を付けなければ送ってすぐ戻る

**返ってくるもの:** `<リクエストのディレクトリ>/result.md`（項目ごとの OK/NG と、見たものの根拠）。
確認役は `result.md.tmp` に書いてから移すので、`result.md` があれば書き終わっている。`ocw` は送る前に古い
`result.md` を消す。`--wait` の終了コードは、現れたら 0、時間切れなら 3（依頼は生きている。`result.md` が
できるのを自分で見に行く。`ocw checker` を打ち直すと依頼を二重に送る。ツールに打ち切られたときも同じで、打ち直さない）。

宛先は `ocw` が作って `.git` 内の `ocw-checker-pane` に記録した確認役のペインだけで、実装役自身のペインへは
送らない。確認役のセッションの権限は確認役自身の設定に従う（自動承認はしない）。


**なぜこの設計か**（`ai/` 接頭辞の廃止・ネスト方針・レイアウトをフルパス雛形1本で表現する
判断・マージ済み判定の再定義・却下した案とその理由）は ADR
[DOC-2608062258](../docs/adr/DOC-2608062258_ocw-worktree-naming-and-layout.md) を参照。
`-H` のワークスペースを Herdr のワークツリーグループ（リポ単位。サイドバーで
リポのメインのチェックアウトの子として並ぶ。傘単位のグループは Herdr の仕様上できない）に
乗せた方式と実測は ADR
[DOC-2610111932](../docs/adr/DOC-2610111932_herdr-worktree-group.md)、`--label` と
ペインの claude の会話名（`<ラベル> / <役割>`）の設計は ADR
[DOC-2610111939](../docs/adr/DOC-2610111939_ocw-session-name.md)、エージェントを
要るペインだけ起動して残りを `ocw agent` で後から起動する方式は ADR
[DOC-2610112129](../docs/adr/DOC-2610112129_ocw-lazy-agents.md) を参照。
`--no-commander` の設計判断は計画書
[DOC-2609031400](../docs/planning/DOC-2609031400_ocw-pane-roles-and-workspace-labels_計画.md)、
`ocw help` のtopic階層化とこの整理そのものの設計判断は計画書
[DOC-2609072210](../docs/planning/DOC-2609072210_ocw-usage-discovery_計画.md) を参照。

**`{name}` の直前に `/` が無い雛形も使える**（例: `git config ocw.worktreeDir '{repo_parent}/{repo}-{name}'` で、通常の clone の隣に `<repo>-<name>` という接頭辞付きディレクトリを作る）。詳細は `ocw help config` を参照。

**「リポジトリ内に隠す」レイアウト（`ocw.worktreeDir` を `{repo_root}/.worktrees/{name}` に
設定する場合）の注意**: worktree をメインワークツリーの内側に作ると、git はそのディレクトリを
自動では無視しない。メインワークツリーの `git status` が常に汚れ、`git clean -fdx` が他の
ワークツリーごと削除してしまう。このレイアウトを使う場合は、メインワークツリーの
`.gitignore` か `.git/info/exclude` に `.worktrees/` を追加すること。

### 3.2 claude-ds — Claude Code via DeepSeek API

Claude Code CLI を DeepSeek API に繋ぎ替えて実行する。`exec env` で以下の環境変数を**すべて上書き固定**する。`claude "$@"` で CLI 引数は素通しされるため `--model` 等のオプションは通常通り指定可能だが、デフォルトモデルは以下の値に固定される:

```bash
claude-ds
# 実体:
#   ANTHROPIC_BASE_URL="https://api.deepseek.com/anthropic"
#   ANTHROPIC_AUTH_TOKEN="<キーファイルの中身>"
#   ANTHROPIC_MODEL="deepseek-flash[1m]"
#   ANTHROPIC_DEFAULT_OPUS_MODEL="deepseek-flash[1m]"
#   ANTHROPIC_DEFAULT_SONNET_MODEL="deepseek-flash[1m]"
#   ANTHROPIC_DEFAULT_HAIKU_MODEL="deepseek-flash"
#   CLAUDE_CODE_SUBAGENT_MODEL="deepseek-flash"
#   CLAUDE_CODE_EFFORT_LEVEL="max"
#   CLAUDE_CODE_AUTO_COMPACT_WINDOW="233000"
#   claude "$@"
```

| モデル種別 | 固定値 |
|---|---|
| メイン / Opus / Sonnet | `deepseek-flash[1m]` |
| Haiku / subagent | `deepseek-flash` |

モデルは DeepSeek 公式の Claude Code 連携ページの設定例（全部 Flash。`deepseek-flash` は 2026-10-17 から V4.1-Flash-1017）に合わせている。旧 `deepseek-v4-flash` は引退済みで互換転送されているだけなので使わない。`deepseek-v4-pro` は現役だが既定では使わない（使うなら `--model` で指定）。

- `CLAUDE_CODE_EFFORT_LEVEL=max`: 公式推奨。環境変数は `effortLevel` 設定より優先されるため、配布物の `effortLevel` には負けない
- `CLAUDE_CODE_AUTO_COMPACT_WINDOW=233000`: 自動 compact の窓の大きさ（安全網）。実際に compact が始まるのは「窓 − 出力の予約（最大 20000）− 13000」の位置で、233000 なら約 200,000 トークン。公式値の 786432 は DeepSeek では高すぎた。2026-11-03 の実測で費用の約8割が文脈 10万超の呼び出しから出ており（キャッシュ読み直しが 53%）、self-compact を取りこぼした会話は 30〜48万まで伸びた。`claude/hooks/compact-reminder.sh` の 150k（区切りで self-compact する目安。ADR DOC-2611032102）に、区切りを待つ幅（再掲間隔 50k）を足した位置で始まるようにし、self-compact の機会を奪わずに取りこぼしだけを拾う。この環境変数は `claude-ds` の `exec env` の中にしか無く、通常の `claude` の会話には効かない。理由と比較は ADR [DOC-2611032100](../docs/adr/DOC-2611032100_claude-ds-autocompact-window.md)
- **`settings.machine.json` の `env` は、ここで固定した環境変数より優先される**（Claude Code は `env` の各エントリをプロセス環境へ書き込み、シェルから継承した値を置き換える）。たとえば `env` に `CLAUDE_CODE_SUBAGENT_MODEL: "sonnet"` があると、subagent は `ANTHROPIC_DEFAULT_SONNET_MODEL`（`deepseek-flash[1m]`）に読み替えられる。Flash で動く点は変わらず、1M 文脈版になるだけ

API キーは `DEEPSEEK_API_KEY_FILE` 環境変数で指定可能（デフォルト: `~/.config/deepseek/api_key`）。

### 3.3 ocw-meter — LLM費用・Claude利用枠の観測基盤

`ocw` / `claude-ds` / `pr-review-loop` の**本番経路には一切割り込まない**、事後読み取り専用の観測ツール。
設計の経緯・意思決定の背景は `docs/planning/DOC-2608021229-a_ai-llm-cost-observability_計画.md`（計画書。
傘の完了とともに歴史的記録になる）を参照。**イベントスキーマ（全フィールド・全event_type・
idempotency_keyの生成規則・費用計算式・schema_versionの変更ルール）の一次情報源は計画書ではなく
[`docs/reference/DOC-2608021229-c_ocw-meterイベントスキーマ.md`](../docs/reference/DOC-2608021229-c_ocw-meterイベントスキーマ.md)。**
運用手順（ベースライン計測）は
[`docs/reference/DOC-2608021229-b_LLM費用観測ベースライン計測手順.md`](../docs/reference/DOC-2608021229-b_LLM費用観測ベースライン計測手順.md)を参照。

**観測は fail-open。`ocw-meter` が無くても、PATH から消えても、書き込みに失敗しても、
本スキル・`ocw` は完全に動作し続ける。** 呼び出し側は必ず次の形で呼ぶ:

```bash
command -v ocw-meter >/dev/null && ocw-meter event ... || true
```

```bash
# 任意のイベントを1行append（--key value で任意フィールドを上書き・追加可能）
ocw-meter event <event_type> [--key value ...]

# PRの後付けbind（run_id → PR番号）
ocw-meter bind-pr --run <run_id> --pr <n> [--url <url>]

# ~/.claude/projects/*/*.jsonl と、サブエージェントの記録 */*/subagents/agent-*.jsonl を走査し
# usage.message イベントを生成（冪等・増分）。サブエージェントの分は親の session_id に結びつく
# あわせて ~/.codex/sessions の Codex の rollout（OCW_METER_CODEX_SESSIONS_DIR で上書き）も走査し、
# 1応答 = 1件の usage.message（provider=openai・source=codex-rollout・cost_basis=subscription）と、
# 利用枠（5時間・週）の変化ごとの quota.sample（provider=openai）を書く。無ければ何もしない。
# Claude の利用枠の集計・表示（report --quota-progress / --window / --month / --pr / dash）は Codex の quota.sample を見ない。
# 設計の理由は ADR DOC-2611160723（codex-rollout-ingest）
# Grok（~/.grok/agent-host/sessions の usage.json）と Muse（~/.local/share/muse/sessions の session.jsonl）も同じ実行で
# 走査し、usage.message（provider=xai / meta・source=grok-cli / muse-cli・cost_basis=subscription）を書く。
# 置き場は OCW_METER_GROK_SESSIONS_DIR / OCW_METER_MUSE_SESSIONS_DIR で上書き。無ければ何もしない。
# Grok は <ID>/session.sqlite（元のファイルは開かず、一時ディレクトリへコピーして読む）から、実際に呼ばれたモデルごとの
# 呼び出し回数も usage.model_calls に書き、report --model の選んだモデル指定の行の下に1行出す（トークンは usage.json のまま。
# ADR DOC-2612171833）。
# 利用枠は `grok usage` / `muse usage` を切り離した子プロセス（refresh-cli-quota）が取り、quota.sample に書く。
# 起動するのは snapshot-quota と report / dash（--no-ingest を除く）で、間隔は OCW_METER_CLI_QUOTA_INTERVAL（既定 1800 秒）、
# 止めるのは OCW_METER_CLI_QUOTA=0、呼ぶコマンドは OCW_METER_GROK_BIN / OCW_METER_MUSE_BIN で変えられる。
# Claude と Codex の利用枠の集計・表示は Grok / Muse の quota.sample を見ない。ADR DOC-2612130314（grok-muse-ingest）
ocw-meter ingest [--since <rfc3339-ts>]

# 保存済みイベントのschema検証。壊れた行はquarantineへ隔離
ocw-meter validate [--file <path>]

# イベント件数・completeness・coverage・推定費用の要約
# --pr <n> を付けるとレビューラウンド一覧・人間介入回数・最終結果・
# 同一5時間窓完走可否・そのPRのcash cost内訳も併せて出す
# 実行のたびに ingest を自動実行してから集計する（--no-ingest で無効化可）。
# 最終ingest時刻・鮮度警告はどのビューでもフッターに出る
#
# 出力は3モード（どのビューも同じ）:
#   既定     人間向けの pretty 表示（表・桁区切り・K/M/B の丸め・棒。診断行は末尾の「注記」欄にまとめ、
#            警告〔ingest の鮮度・失敗、不正行、価格表のフォールバック〕は落とさず色付きで先頭に出す）
#   --plain  従来の key: value のテキスト（AI・スクリプト・ファイルへ残して後から読み比べる用途）
#   --json   JSON（変えていない）
# 方針と却下した案は ADR DOC-2610312031_ocw-meter-pretty-display。
# --plain と --json は併用不可。パイプ・ファイルへ出しても pretty のまま（色だけ落ちる）。
# 色は「標準出力が端末で、かつ環境変数 NO_COLOR が空でない値で立っていない」ときだけ。色を強制するフラグは無い。
# 端末幅は $COLUMNS（取れなければ 80）。入りきらない列は右端から省き、--plain で全部見られる旨を添える
ocw-meter report [--pr <n>] [--repo <owner>/<name>] [--no-ingest] [--json|--plain]

# 工程別（phase.start/endの時間ペアとusage.messageの時刻範囲による
# ベストエフォート対応）のトークン・費用・所要時間
ocw-meter report --phase [--pr <n>] [--repo <owner>/<name>] [--no-ingest] [--json|--plain]

# provider+model別のトークン・推定費用
ocw-meter report --model [--pr <n>] [--repo <owner>/<name>] [--no-ingest] [--json|--plain]

# role（commander/implementer/reviewer/unknown）別のイベント数・トークン・推定費用
ocw-meter report --role [--pr <n>] [--repo <owner>/<name>] [--no-ingest] [--json|--plain]

# 5時間窓（window_id）別のquota.sample集計。直接紐付き/時間範囲重複の
# PRを別フィールドで提示
ocw-meter report --window [--pr <n>] [--repo <owner>/<name>] [--no-ingest] [--json|--plain]

# 時間範囲の使用量: ts が [since, until) の usage.message を provider+model 別に集計
# （--since ちょうどは含み、--until ちょうどは含まない。--until 省略時は今）。
# 書式は ingest --since と同じ RFC3339。範囲は読み出しの絞り込みだけで、自動 ingest には渡さない。
# --role / --pr と併用できる（--model の表には推定 % が付く。下の --quota-per-pct 参照）。--phase / --window / --month / --reconcile とは併用不可
ocw-meter report --since <rfc3339-ts> [--until <rfc3339-ts>] [--model|--role] [--pr <n>] [--periods <n>] [--no-ingest] [--json|--plain]

# 週の上限の1%あたりのトークンの見積もり（モデル系統 opus/sonnet/haiku/fable ごと。claude-* のみ）。
# quota.sample の seven_day_used_pct の増えを、3・6・12 時間の区切りごとの重み付きトークン
# （input + 1.25×cache_creation + 0.1×cache_read + 5×output）に非負の最小二乗で当てる。
# データが足りない・区切りでぶれる系統は数字を出さず「測れない」と理由を出す。--periods は使う 7 日の期間の数（既定 2）。
# --since/--until のモデル別表には、推定できた系統だけ estimated_weekly_pct（週の上限に対する %）が付く（測れない系統は空欄）。
# 見積もりであり、止める・モデルを替える制御には使わない。--pr / --phase / --model / --role / --window / --month /
# --reconcile / --since / --until とは併用不可
ocw-meter report --quota-per-pct [--periods <n>] [--no-ingest] [--json|--plain]

# 今の週（最新の seven_day_resets_at の、リセットの7日前〜リセット）の seven_day_used_pct の推移を文字のグラフで描く
# （縦 0〜100%、横は日付の目盛り、▲ が今）。直近 24 時間の増える速さで延ばして 100% に届く見込みの時刻を出し
# （リセットまでに届かないなら「この週のうちには届かない見込み」。グラフには · の線で描く）、残りの % を
# --quota-per-pct の見積もりで系統ごとの重み付きトークンに換算する（測れない系統は — と理由）。
# Codex / Grok / Muse は、リセット時刻の差が 1 時間以内の記録を同じ週にまとめる（時刻が数秒ずれて記録されるため）。
# 今の週の quota.sample が無い・1件しか無いときは、描かずにその旨を出す（エラーにしない）。
# グラフには ○ の線で「直近 4 週（今の週より前で区切りの終わった週）の平均」も重ねる。各週を週の始まりからの経過時間で揃え、
# その経過時間までの最後の記録の値（補間しない）を、その位置で値のある週だけで平均する。--compare-weeks <n> で週の数を変え、
# 0 なら重ねない。区切りの終わった週が足りなければある分で平均して凡例に週数を書き、1週も無ければ線を描かずにその旨を出す。
# 「今の時点」の行には、平均の同じ時点の値との差と、平均の週末（リセット時点）の値を添える。--compare-weeks は --quota-progress とだけ併用できる。
# --json は % が変わった点の列・見込み・換算（--compare-weeks 0 でなければ weekly_average: 平均の点列・使った週・週数も）、
# --plain は同じ数値の key: value。--periods は換算に使う見積もりの期間数。
# --provider <anthropic|openai|xai|meta> で誰の週の利用枠を描くかを選ぶ（既定 anthropic = 今までと同じ出力）。openai は Codex の
# rollout から取り込んだ quota.sample、xai は Grok（`grok usage`）、meta は Muse（`muse usage`）の quota.sample だけで推移を描き、
# 値は互いに混ざらない。anthropic 以外には 1% あたりのトークン数の見積もりが無いので
# 残りの % のトークン換算の欄は出さず（理由を 1 行出す）、--periods も効かない。--json / --plain には provider が出る。
# 見積もりであり、止める・モデルを替える制御には使わない（ADR DOC-2610310237 §5）。
# --pr / --phase / --model / --role / --window / --month / --reconcile / --since / --until / --quota-per-pct とは併用不可
ocw-meter report --quota-progress [--provider <anthropic|openai|xai|meta>] [--periods <n>] [--compare-weeks <n>] [--no-ingest] [--json|--plain]

# 日ごとのモデル別使用量: 直近 N 日（既定 14、今日を含む）を、日付を横軸にした縦の積み上げ棒で描く（古い日が左、月曜に印と MM/DD）。
# 日の境目はローカル時刻（UTC ではない）。量は重み付きトークン（--quota-per-pct と同じ式）。
# 期間内で量の多い上位 5 モデルを別々に、残りは「その他」にまとめる。使用の無い日も空の列を出す。
# 端末幅に入らない日数は、棒を細くし、それでも入らなければ古い日から削って、削った日数を警告に出す。
# --rows は従来の横棒（1日1行、行末に日ごとの合計の数値）。--daily 以外とは併用不可。
# --json / --plain は、グラフの元の数値（日 × モデルの重み付きと素の内訳）を出す（描き方に依らず同じ）。
# --pr / --phase / --model / --role / --window / --month / --reconcile / --since / --until / --quota-per-pct / --quota-progress / --heatmap とは併用不可
ocw-meter report --daily [--days <n>] [--rows] [--no-ingest] [--json|--plain]

# 日ごとの消費量のヒートマップ（GitHub の草）: 週を列（月曜始まり）、曜日を行にして、消費の多い日ほど濃く塗る。
# 量は日ごとの重み付きトークンの全モデル合計（--daily と同じ式）、日の境目はローカル時刻。
# 濃さは 0（使用なし）と、使用のあった日を量の 4 分位で分けた 4 段階の計 5 段階（外れ値の 1 日に引っ張られない）。
# 色があれば 256 色の緑、無ければ " ░▒▓█"。既定は端末幅に入るだけの週数（最大 52）、--weeks で減らせる（1〜52）。
# 下に凡例・期間の合計・いちばん多かった日を出す。--json / --plain は日ごとの値・段階・段階の境目を出す。
# --pr / --phase / --model / --role / --window / --month / --reconcile / --since / --until / --quota-per-pct / --quota-progress / --daily とは併用不可
ocw-meter report --heatmap [--weeks <n>] [--no-ingest] [--json|--plain]

# 一画面のダッシュボード（人間向け）: 週の上限の推移（直近 4 週の平均の線つき）・日ごとのモデル別の縦棒・消費のヒートマップを縦に並べる。
# 各グラフは report --quota-progress / --daily / --heatmap と同じ描画で、端末の高さ・幅に合わせる。
# Claude 以外は、その quota.sample が 1 件でもある provider だけ、見出しにタイルの段と、週の利用枠のグラフ（Claude のグラフの下。
# Codex → Grok → Muse の順）が足される。Codex は 5 時間・週の使用率と週のリセットまで、Grok は週の使用率とリセットまで（従量課金の
# 使用額は 0 より大きいときだけ）、Muse は週の使用率とリセットまでと window の使用率（長さが出力に無いので時間の名前は付けない）。
# リセット時刻を過ぎた値は — 。どれも記録が無ければ画面は今までと同じ。
# 高さが足りないときはグラフの高さを詰め、それでも足りなければ Muse のグラフ → Grok のグラフ → ヒートマップ → 日ごとの縦棒 →
# Codex のグラフの順に省いて、省いたことを出す（タイルは残り、Claude の週のグラフは省かない）。
# 全部省いても入らないときは、Grok / Muse の記録がある画面だけ、Claude 以外のタイルを provider ごとに 1 行へ詰める（幅に入らない項目は後ろから外れる）
# （パイプ・ファイルなど高さが取れないときは詰めない）。report と同じく先頭で ingest し（--no-ingest で飛ばせる）、失敗しても止まらず注記に出る。
# --watch [秒] は既定 300 秒ごとに ingest して描き直す（ANSI のエスケープで画面を消す。描き終わってから数えるので ingest が長くても重ならない。
# 失敗しても保存済みの集計で描く）。端末でないときの --watch はエラー、Ctrl-C は終了コード 0。
# 日ごとの縦棒は端末の幅に入るだけの日数を描く（記録の最初の日より前と 52 週より前は描かない。report --daily の既定 14 日は変わらない）。
# --json / --plain は付けられない（エラー。機械が読むなら個別の report のビューを使う）。理由は ADR DOC-2610312031 の決定 9
ocw-meter dash [--watch [<seconds>]] [--no-ingest]

# 月次: cash cost（従量API）/ capacity cost（Claudeサブスク枠）/
# process efficiency（承認済みPRあたりの費用・ラウンド数等）を分離して表示
# --reconcile とは別物（こちらは突合をしない）
ocw-meter report --month [YYYY-MM] [--repo <owner>/<name>] [--no-ingest] [--json|--plain]

# model別トークン集計・推定費用・provider管理画面との突合（coverage比率）
ocw-meter report --reconcile [--month <YYYY-MM>] [--provider-total <model>=<tokens> ...] [--no-ingest] [--json|--plain]

# statusLineコマンドとして呼ばれ、stdinのJSONからquota.sampleを1行append、表示文字列をstdoutへ返す
ocw-meter snapshot-quota

# state/meter-errors.jsonl・state/quota-worktree-refusal.jsonの古いエントリを掃除する（events/には触れない）。
# 既定はdry-run。--applyで実削除、--older-than <日数>で保持期間指定（既定30日）
ocw-meter prune-diagnostics [--older-than <days>] [--apply]
```

| サブコマンド | 失敗時の挙動 |
|---|---|
| `event` / `bind-pr` | **常に exit 0**。stderrに1行warnのみ。本番フローを止めない |
| `snapshot-quota` | **常に exit 0 かつ必ずstdoutに表示文字列を出す**（statusLineが壊れて画面が崩れる事態を絶対に避ける。event/bind-pr以上に厳格なfail-open） |
| `validate` / `report` / `ingest` / `prune-diagnostics` | 失敗したら非ゼロで落ちる（壊れたデータを黙って集計しない）。ただし `report` が実行のたびに自動実行する `ingest` 自体が失敗した場合はこの例外で、`report` は exit 0 のまま失敗をフッターに表示して既存データで応答する（`--no-ingest` で自動実行自体を無効化できる）。**ストア自体がGitワークツリー内にある場合はこの例外に当てはまらない**。`report` は `ingest` を呼ぶ前に同じ判定を自分で行い、非ゼロで即座に終了する（何もフッターに出ない） |

**`prune-diagnostics` の既定保持期間（30日）について**: これは運用上のリテンションポリシーであり、
「今すぐ全部消す」既定ではない。数日〜1週間前にできたばかりのエントリ（一時的な設定ミスの記録など）を
今すぐ後始末したい場合は、`--older-than` に小さい値を明示する（例:
`ocw-meter prune-diagnostics --older-than 1 --apply`）。
`OCW_METER_HOME`（またはその既定値）と `$HOME` 由来の既定rootの両方を調べる
（`state/quota-worktree-refusal.json` は常に既定rootにしか書かれないため。片方がGitワークツリー内で
使えなくても、もう片方が生きていれば処理を続ける）。

**`--repo <owner>/<name>`（`--pr`・standalone `--month`専用。孫5後半で追加）**:

`~/.local/state/ocw-meter`は本マシンの`ocw-meter`が向いた**全リポジトリで共有される1つのストア**だが、
PR番号はリポジトリ**内**でしか一意でない。`--pr`とstandaloneの`--month`（`process_efficiency`集計）は
どちらもこの「どのリポジトリのPR番号か」を解決する必要があり、通常はカレントディレクトリの
`git remote get-url origin`から自動解決される。**git管理外のディレクトリから実行した場合や、
`origin` remoteが無い場合は自動解決できず、`--pr`/standalone `--month`はfail-loudでエラーになる**
（黙って別リポジトリの同番号PRにスコープする、または全イベントを取りこぼす、のどちらの誤動作も避けるため）。
そのようなときは`--repo <owner>/<name>`で明示指定する（`<owner>/<name>`の形式、両側非空でなければ拒否される）。

典型的にこれが必要になるのは、**PRのworktreeを`ocw rm`した後**（`docs/reference/DOC-2608021229-b_...`§2.1の
手順どおりworktree削除前にingestしていれば通常は発生しない）に、別の場所から`report --pr <N>`を
取り直す場合。`--repo`は`--pr`または（`--reconcile`を伴わない）standaloneの`--month`と組み合わせない限り
一切参照されないフィールドのため、それ以外の組み合わせ（`--repo`単体、`--model`と`--repo`のみ等）で
渡すとエラーになる（値を受理して黙って無視する、という状態を避けるため）。

**`ingest` の要点（`docs/planning/DOC-2608021229-a_..._計画.md` 孫3プロンプト / DOC-2608021229 §8 準拠）:**

- **`message.id` で重複排除する。** 1レスポンスがcontent blockごとに複数行へ分割追記されるため
  （実測: assistant行の59.4%がmessage.id重複、DOC-2608021229 §2.2）、素朴に合計すると2倍以上の過大計上になる。
  同一message.idの行が複数あれば**ドキュメント順で最後の行**（usage/stop_reasonが最も完全）を採用する
- **冪等**。`state/ingest-cursor.json` に transcriptファイルごとの (inode, size, mtime, offset) を保持し、
  差分だけ読む。カーソルは書き込み成功後にのみ保存されるため、途中で中断しても再実行で結果が変わらない。
  inode変化・サイズ縮小（ローテート/切り詰め）を検出したら該当ファイルを頭から読み直す
  （重複は message.id キーで自然に吸収される）
- **`message.content` には一切触れない。** 抽出するのは `id`/`model`/`usage`/`stop_reason`/`timestamp`/
  `sessionId`/`gitBranch`/`cwd`/`isSidechain`/`effort` のみ
- 費用推定は `bin/prices/*.json` から。**Anthropicモデル（`claude-*`）は定額契約のため
  `cost_estimate_usd: null` / `cost_basis: "subscription"`**（API単価には換算しない）。
  価格表に無いモデルは `cost_estimate_usd: null` / `completeness: "unknown"`
- role の帰属は Herdr (`herdr pane list`) から解決する。`run_id` はメッセージ自身の `cwd`（=
  worktree）にある `<git-dir>/ocw-run-id` を直接読んで解決する（`bin/ocw` が `git worktree add` 直後に
  書き込み、`ocw rm` が読み戻すのと同じファイル・同じ仕組み）。PR番号は ①その`run_id`に対する
  `pr.bind`（`state/session-pr-links.json` とは別に、このmeter自身のイベントストアから解決）
  ②`state/session-pr-links.json` に永続化されたtranscriptの `pr-link` 行（増分実行をまたいでも保持される）
  ③`gh pr list --head` フォールバック、の順。どれも失敗したら
  `role: "unknown"` / `pr_number: null` / `run_id: null`。**推測で埋めない**
- `--since <ts>` を渡した実行は**増分カーソルを進めない**（読み取り専用）。`--since` でスキップした
  期間を後から `--since` 無しで実行すれば取り込まれる — カーソルが先に進んで永久に欠落することはない
- メッセージの費用は**そのメッセージ自身のtimestampの日付**に対応する価格表で計算する（`ingest`を
  実行した日ではない）。過去に書き込んだイベントの `cost_estimate_usd` は、価格表を追加・更新しても
  **再計算されない**
- **価格表は時間帯（peak/off-peak）課金を表現できる**（孫3、計画書
  [DOC-2608081456](../docs/planning/DOC-2608081456_ocw-meter-accuracy_計画.md)【5】）。
  スキーマの詳細（`time_of_day_pricing`ブロックの書き方・タイムゾーンの扱い・境界の扱い）は
  [`bin/prices/README.md`](prices/README.md)を参照。現時点で実際に投入されている価格表
  のうち `bin/prices/deepseek-2026-09-10.json` が DeepSeek の peak 窓（UTC 01:00–04:00・06:00–10:00）を
  このブロックで表している。ただし本来の peak は月〜金・中国の祝日を除くで、スキーマは曜日・祝日を
  表せないため、週末・祝日の該当時間帯は peak 単価で過大に見積もる（保守側の近似）。
  旧 `deepseek-2026-08-01.json` は時間帯ブロックを使わず、2026-09-10 より前のデータの費用推定のために残している。
  **ただし 2026-08-16〜09-09 は旧表が当たり、実際の単価と合わない**（時間帯課金が始まった 08-16 以降の `deepseek-v4-pro` は旧表より高く、過小計上になる。Flash の当時の単価は未確認のため表を足していない）。この期間の費用は信用せず、必要なら管理画面の値で突合する。根拠は `deepseek-2026-09-10.json` の notes
- **該当する価格表が無い期間は黙って概算しない。** `select_price_table()`が対象日以前に有効な
  テーブルを1枚も見つけられないと、クラッシュせず最も古いテーブルにフォールバックするが、
  そのイベントの`price_effective_date`は実際のメッセージ日付より後になる。`report`のフッター
  `price_table:`行の件数・`report --month`の`price_tables_applied[].is_fallback`で、このフォール
  バックが起きたことを（イベントを書き換えずに読み取り時の突き合わせで）検出・表示する
- `report --reconcile` の月境界は**UTC固定**。DeepSeek管理画面（北京時間 UTC+8想定）等、provider側の
  集計タイムゾーンと異なる場合、月初・月末で最大±8時間分のずれが突合結果に生じうる（計画書17章 R8）

**`snapshot-quota` の要点（詳細設計: `docs/planning/DOC-2608021229-a_..._計画.md` §8.5 / DOC-2608021229 §2.1・§8）:**

- `claude/settings.json` の `statusLine` から `ocw-meter snapshot-quota` として呼ばれる想定
  （`claude/README.md` §3.4 参照）。stdinのstatusLine JSONから `quota.sample` イベントを1行appendし、
  ステータスバー表示文字列（例 `opus5.5 · 7d ▰▰▰▰▰│▰▱▱▱ 62% · 日16:00 3d7h · ctx ◑ 50%`）をstdoutへ返す
- **先頭にモデル名を短く出す。** `model.id` から作り、`claude-opus-5-5` は `opus5.5`、
  `claude-sonnet-5` は `sonnet5`、`deepseek-flash[1m]` は `ds-flash` のようにする。
  版番号は家族名の直後の数字を最大2つまで残し、`haiku-4-5-20251001` のような日付は落とす
- **claude-ds（DeepSeek）の会話では、その会話で使った金額をモデル名の直後に出す**
  （`ds-flash $0.16`。1セント未満は `$<0.01`）。statusLine の `cost.total_cost_usd` は
  Claude Code が Anthropic の価格で見積もった値で、DeepSeek の実額と大きく食い違う
  （実セッションで Claude Code の `$6.20` に対し、価格表から出し直すと `$0.16`）。
  そのため `transcript_path` の会話記録と、そのセッションのサブエージェントの記録
  （`transcript_path` の `.jsonl` を除いたディレクトリの `subagents/agent-*.jsonl`。claude-ds は
  サブエージェントも DeepSeek で動き課金される）を読み、`message.id` の重複（同じ応答が内容
  ブロックごとに 2〜3回書かれる）を除いた usage に `bin/prices/` の価格表を当てて出し直す。
  価格表はメッセージ自身の timestamp の日付で選ぶ（`ingest` と同じ規則）。読んだ位置は
  ファイルごとに `state/statusline-cost/<session_id>.json` に残し、次からは追記された分だけを読む
  （7日より前のセッションの分は新しいセッションができたときに消す）。記録側の
  `session_cost_usd` はこれまでどおり Claude Code の値をそのまま残す
- **claude-ds（DeepSeek）の会話では、ウォレットの残高も出す**（`ds-flash $0.16 · 残高 $12.34`）。
  DeepSeek の残高 API（`GET https://api.deepseek.com/user/balance`）は `balance_infos[].currency`
  （`USD` / `CNY`）ごとの `total_balance`（金額の文字列）を返す。USD は `$12.34`、CNY は
  `CNY 100.00` のように通貨が分かる形で出す。描画のたびには取得せず、キャッシュ
  （`state/statusline-balance.json`）だけを読む。最後の試行から5分（`OCW_METER_BALANCE_INTERVAL`）
  たっていれば、`ocw-meter refresh-balance` を**切り離した子プロセス**で起動して描画は待たない
  （新しい値は次の再描画から出る。二重起動は子のロックで防ぐ）。鍵は `claude-ds` と同じ場所
  （`DEEPSEEK_API_KEY_FILE`、既定は `~/.config/deepseek/api_key`）から読み、キャッシュにも
  ログにも残さない。取得に失敗したときは前回の金額を消さず `残高 $12.34?` と `?` を付けて
  古い値と分かるようにし（取得成功でも max(15分, 3 × 取得間隔) より古い値には付ける。
  スリープ復帰直後など。間隔を延ばしても `?` が出っぱなしにならない）、
  キャッシュが無ければ欄ごと省く。`OCW_METER_BALANCE=0` で無効化
- **週間枠はバーとリセット情報で出す。** バーは使用率、`│` は週の経過位置（7日のうち何割過ぎたか）。
  続けてリセットの曜日と時刻（ローカルタイム）、リセットまでの残り（`3d7h` / `7h12m` / `12m`）を出す。
  バーと数字は、使用率が経過率を5pt超えると黄、15pt超えると赤、それ以内は緑（`NO_COLOR` で無色）。
  `resets_at` が無い・過去・7日より先のときは、リセット情報と `│` を省く
- **5時間枠は来たときだけ出す。** `rate_limits.five_hour` がある場合に限り、先頭に
  `5h ▰▰▱│▱▱ 37% · 15:41 1h40m` のように出す。週間枠と同じ作りで、バーは5マス（1マスが1時間）、
  `│` は5時間のうちの経過位置、続けてリセット時刻（ローカルタイム）と残り。色も週間枠と同じペース判定。
  記録側の `five_hour_resets_at` はepoch秒のままで、これらの変換は表示専用
- **ctx は円アイコンと色で出す。** 使用率を4分の1刻みで `○◔◑◕●` のどれかにし、色は25%以下が緑、
  75%以下が黄、それより上が赤（25ちょうどは緑、75ちょうどは黄）。値が無いときは出さない
- **例外が起きても必ずstdoutに表示文字列を出しexit 0する。** 空入力・不正JSON・巨大入力・
  `rate_limits`欠落のいずれでも壊れない
- **サンプリング間隔を自制する**（既定60秒、`OCW_METER_QUOTA_INTERVAL`で変更可）。statusLineは
  描画のたびに呼ばれるため（実測 最大54回/時間、DOC-2608021229 §2.1）、間隔内の呼び出しは
  `state/quota-last-sample.json` を見て書き込みをスキップし、表示文字列の計算のみ行う
- **ingest を間引いて自動で起動する。** `snapshot-quota` は表示と記録を済ませたあと、最後の試行から
  `OCW_METER_AUTO_INGEST_INTERVAL` 秒（既定3600）たっていれば、`ocw-meter auto-ingest` を**切り離した子プロセス**で
  起動して、完了を待たずに戻る（transcript が Claude Code に消される前に `usage.message` を拾うため。ADR DOC-2611010254）。
  二重起動は子のロックで防ぐ。起動や子の失敗は表示・`quota.sample`・終了コードに影響しない。`OCW_METER_AUTO_INGEST=0` で無効化。
  結果は `state/auto-ingest.json`（`last_attempt_at` / `last_success_at` / `last_result` / `last_error` / `consecutive_failures`）
- **取り込みの遅れ・失敗を表示の1行に警告として足す。** `state/auto-ingest.json` だけを読み、最後に成功した時刻から
  `max(24時間, 間隔の3倍)` 以上たっている、または自動の取り込みが3回続けて失敗しているときだけ、`⚠ ingest 3d`（遅れ。48時間未満は `26h`）・
  `⚠ ingest fail×3`（失敗が続いている）のような短い警告を末尾に足す（両方なら `⚠ ingest 3d fail×3`）。ふだんは何も足さない。
  長い休みのあとの最初の呼び出しが取り込みを起動した直後（10分以内。失敗中は除く）は出さない。状態ファイルが無い・壊れている・
  `OCW_METER_AUTO_INGEST=0` のときも出さない。出たら `ocw-meter ingest` を手で叩いて結果（エラー）を見る
- `rate_limits`（5時間枠・週間枠）が無いセッション（`claude-ds`＝DeepSeek経由は原理的に常にこれ）は
  `five_hour_used_pct`等を`null`、`completeness: "unknown"`として記録する。**推測で埋めない**
- `rate_limits.five_hour.resets_at` が既に過去の時刻（stale値。DOC-2608021229 §2.1で実測: 8サンプル中3件）の
  場合、`window_id`を`null`にして`completeness: "partial"`で記録する（stale値を新しい窓のIDとして
  採用しない）。**表示側でもこの場合はリセット時刻・残り・`│` を出さず、バーと `<使用率>%` だけに戻す**
  （過去の時刻をステータスバーに出すと「もう枠が戻った」と読み違えるため）。値が欠落・非数値・
  範囲外（例: 秒ではなくミリ秒）のときも同様に併記を省く。同一`window_id`内で`used_percentage`が前回より減少した場合も`partial`にしstderrへ警告する
- `context_window.used_percentage`が`null`の場合、**記録するイベントの`context_used_pct`フィールドのみ**
  `total_input_tokens / context_window_size`からフォールバック計算する（DOC-2608021229実測: 66サンプル中7件がnull）。
  **statusLineの表示文字列にはこのフォールバック値を使わない**（DOC-2608021229 §8-7: 生の`used_percentage`が
  `null`の場合、フォールバック計算できても`ctx`セグメント自体を表示しない）
- statusLineの`cost.total_cost_usd`（Claude Code自己申告のセッション累積コスト）を`session_cost_usd`
  として記録する。`usage.message`の`cost_estimate_usd`（ocw-meter自身の推定値）とは**別カラム**であり、
  合算しない。`ocw-meter report --month`のcapacity cost節・`report --pr`のPR単位費用内訳では、これを
  `list_price_equiv_usd`として集計・表示する（`provider == "anthropic"`限定・下限値。詳細は後述
  「`list_price_equiv_usd`の読み方」参照）
- `report --pr <n>` はPRの最初と最後のイベント時刻の範囲に収まる`quota.sample`の`window_id`を集計し、
  同一5時間窓で完走できたか（`five_hour_window_completion`: `yes`/`no`/`unknown`）を出力する。
  **判定はレビュー待ち等の待機時間を含むPRの実時間レンジで行う**（＝PRが長時間openだと、
  実作業がどれだけ短くても`no`になりやすい。「実装に要した時間」ではなく「イベント時刻の
  span」で見ている点に注意）
- **同一`window_id`内でのサンプル間の消費量差分（累積消費のグラフ化等）は現時点では未実装。**
  `snapshot-quota`が記録するのは`window_id`と`five_hour_used_pct`の各時点の値のみで、差分算出・
  グラフ化・時系列集計は将来の集計レポート機能で扱う想定（現時点では`report --pr`の
  同一窓完走判定にのみ利用している）
- `OCW_METER_RAW=1`のときのみ、redaction済みのstatusLine生JSONを`raw/YYYY-MM-DD/`へ保存し、
  イベントの`raw_ref`にそのパスを記録する（既定では一切保存しない）
- **事前準備（必須）**: `ocw-meter` が PATH に無い環境では statusLine コマンド自体が
  `command not found` になり表示が壊れる。必ず先に `./deploy-all.sh --only bin`
  （リポジトリルートから）を実行して `~/bin/ocw-meter` を配置し、`~/bin` が PATH に
  入っていることを確認すること（本ドキュメント §5 参照）

**`list_price_equiv_usd` の読み方（Claude側 list price相当額。孫4、計画書
[DOC-2608081456](../docs/planning/DOC-2608081456_ocw-meter-accuracy_計画.md)）:**

`quota.sample`に眠っている自己申告`session_cost_usd`を集計し、`report --month`のcapacity cost節・
`report --pr`のPR単位費用内訳・`report --window`の各窓に出す。読み方の要点:

- **`provider == "anthropic"`のみが対象。** DeepSeekの`session_cost_usd`は、Claude Codeが
  DeepSeekのモデル名にどの単価を当てているか不明であり、`ocw-meter`自身の推定`cost_estimate_usd`
  と二重計上になるため混ぜない（除外件数は`list_price_equiv_excluded_deepseek_count`等の各
  フィールドに出る）
- **`max()`ではなく「`session_id`ごとに、ストア全体を通じた最初のサンプルはその値そのもの・
  それ以降は直前サンプルとの正の差分」を合計する。** `session_cost_usd`はセッション累積のはずだが、
  `/clear`やコンパクションでリセットされる（非単調になる）ケースが実測されており、単純な`max()`
  ではリセット前の消費分を取りこぼす。**この寄与は必ずストア全体の`quota.sample`から計算し、
  窓/PR/月でスコープを絞った部分集合から再計算してはいけない**（絞ると、窓をまたぐセッションの
  累計が窓2の「最初のサンプル」として丸ごと再計上され、実測で`report --window`の行合計が
  48.7%過大になった）
- **常に下限値であり、請求書ではない。** 最後のstatusLine描画以降の消費は含まれない
  （値が`null`でない限り`list_price_equiv_is_lower_bound: true`がこれを機械可読にも表す。
  対象サンプルが1件も無いスコープでは`list_price_equiv_usd`も`list_price_equiv_is_lower_bound`も
  `null`になる）
- **`usage.message`の`cost_estimate_usd`（cash cost）とは絶対に合算しない。** 出所も信頼レベルも
  異なる別カラムである（この線引きの記録は
  `docs/adr/DOC-2608021229_llm-cost-observability-collection-method.md` §10「Anthropic自己申告値の
  採用は「換算」ではない」を参照）
- **`quota.sample`は各マシンへのデプロイ日から記録が始まる**ため、それより前の月は`list_price_equiv_usd`
  が`null`になる（`$0.00`ではなく「データが無い」の意味）

実際の出力例（サンドボックスで実行して確認したもの。`report --month`のcapacity cost節の抜粋。
先頭の`capacity_message_count`等は省略）:

```
  ...
  list_price_equiv_usd: $2.00+ (下限 / list price相当 / 請求書ではない)
  list_price_equiv_is_lower_bound: True
  list_price_equiv_session_count: 1
  list_price_equiv_excluded_no_session_id_count: 0
  list_price_equiv_excluded_null_cost_count: 0
  list_price_equiv_excluded_deepseek_count: 0
  list_price_equiv_excluded_other_provider_count: 0
  list_price_equiv_note: Claude Code自己申告のsession_cost_usd（statusLineのcost.total_cost_usd）を provider=anthropicのみに絞り、session_idごとに正の差分の総和として積算した下限値（最後のstatusLine描画以降の消費は含まれない）。usage.messageのcost_estimate_usdとは別カラムであり、cash costとは絶対に合算しない。請求書ではない。
```

**attribution行の読み方（`run_id`/`role`の帰属解決。孫5、計画書
[DOC-2608081456](../docs/planning/DOC-2608081456_ocw-meter-accuracy_計画.md)）:**

`usage.message`の`run_id`/`role`は、①ingest実行時点で直接解決できたもの（`ocw-run-id`ファイル /
Herdr live pane list）に加えて、②`quota.sample`との`session_id` joinで解決したものを合算するように
なった（ingest側フォールバックと、既存イベントを読み取り時に補完するreport側joinの両方）。
フッターの`attribution (run_id):`/`attribution (role):`行が全ビュー（既定 / `--phase` / `--model` /
`--role` / `--window` / `--month`）で内訳を示す:

```
attribution (run_id): direct 0.0% / via session_id 66.7% / unresolved 33.3%
attribution (role):   direct 0.0% / via session_id 66.7% / unresolved 33.3%
```

- `direct`: `ocw-run-id`ファイル / Herdr liveから直接解決できたもの
- `via session_id`: `quota.sample`との`session_id` joinで解決したもの（ingest側フォールバック・
  report側joinのどちらで埋まったかは区別せず合算する）
- `unresolved`: どちらでも解決できなかったもの
- **`run_id`と`role`は解決手段が異なるため別々の割合になる**（一致するとは限らない。上の例は
  たまたま同じ値になっている）

**このjoinは`ocw rm`（worktree削除）に一切影響されない**（`quota.sample`は消えないイベントのため。
`ocw-run-id`ファイルはworktreeと一緒に消えるが、`quota.sample`のsession_idはそうではない）。
ただし限界は残る。フッターの`attribution_known_limits`行が示す通り: `quota.sample`の記録開始
（各マシンへのデプロイ日）より前の期間は復元できない。以降の期間でも100%には到達しない
（`claude-ds`セッションやstatusLineが一度も走らなかったセッションは`run_id`/`role`とも復元不能）。
`role`の`unknown`の一部はHerdr外で起動したClaudeであり原理的に取得不能（推測で埋めない方針を維持）。

**保存先と環境変数:**

| Variable | Default | Purpose |
|---|---|---|
| `OCW_METER_HOME` | `~/.local/state/ocw-meter` | 保存先ルート。**git worktree内を指すと拒否される**（誤commit防止）。`event`/`bind-pr`は書き込みをスキップして exit 0（設定ミスが誰にも気づかれないままにならないよう、既定の保存先へ `meter.error` を1件/日で記録し、fallbackした旨をstderrに警告する）、`validate`/`report`/`ingest`は非ゼロで停止する |
| `OCW_METER_RAW` | `0` | `1`にすると `snapshot-quota` がredaction済みのstatusLine生JSONを `raw/YYYY-MM-DD/` へ保存する（既定オフ） |
| `OCW_METER_CLAUDE_PROJECTS_DIR` | `~/.claude/projects` | `ingest` がtranscriptを探すディレクトリ |
| `OCW_METER_PRICE_DIR` | `<symlink を解決した先にある ocw-meter の実体のディレクトリ>/prices` | `ingest` が価格表(`*.json`)を探すディレクトリ |
| `OCW_METER_INGEST_USE_GH` | `0` | `1` にすると、PR番号未解決時に `gh pr list --head <branch>` へフォールバックする（既定オフ = `ingest` はネットワークを叩かない） |
| `OCW_METER_QUOTA_INTERVAL` | `60`（秒） | `snapshot-quota` が実際に `quota.sample` を書き込む最短間隔。数値でない値・負値は既定値にフォールバックする |
| `OCW_METER_BALANCE` | `1` | `0` にすると `snapshot-quota` のDeepSeek残高欄と、その取得の子プロセスを止める |
| `OCW_METER_BALANCE_INTERVAL` | `300`（秒） | 残高を取得する最短間隔。数値でない値・負値は既定値にフォールバックする |
| `OCW_METER_DEEPSEEK_BALANCE_URL` | `https://api.deepseek.com/user/balance` | 残高APIのURL（テスト用。信頼できない相手に鍵を送らないこと） |

**`quota.sample` の保存量について（計画書 §9.1 の前提を上回る規模）**: 計画書 §9.1 の
「JSONLで十分」という判断は「全期間で39,805メッセージ、1イベント約600B」という実績に基づくが、
`quota.sample` は実測 **約1,022B/件**で、既定60秒スロットルの上限（＝1セッションあたり最大60件/時）
まで書き込まれうる。Herdr の commander/implementer/reviewer 3ペイン構成で1日10時間稼働した場合、
理論上限は 60件/時 × 10時間 × 3セッション × 365日 ≈ **65.7万件/年（約650MB/年）**で、
既存の全履歴（39,805件、`usage.message`等これまでの累計実績）を1年で一桁上回りうる規模になる
（実際の呼び出し頻度は DOC-2608021229 §2.1実測で最大54回/時であり、スロットルが常に上限まで
効くとは限らないため、これは理論上限であって実測の目安ではない）。

現時点では自動的なローテーション・削除の仕組みは無い（`OCW_METER_RAW=1`時の`raw/`ディレクトリを除き、
`events/`全体に対する`prune`相当のサブコマンドは未実装）。`ocw-meter report`/`validate`は
`events/`配下を毎回全走査するため、上記規模になった場合はその実行時間にも影響する。
運用上は、`OCW_METER_QUOTA_INTERVAL`を既定の60秒より大きくする、または手動で古い
`events/YYYY-MM-DD.jsonl`を別途アーカイブ・削除する、のいずれかを検討すること。

**`prune`を実装しない決定について（旧傘`ai/llm-cost-observability`の孫5、計画書
[DOC-2608021229-a](../docs/planning/DOC-2608021229-a_ai-llm-cost-observability_計画.md)§9.3の
積み残し解消。本傘`ocw-meter-accuracy`の孫5〈session_id join、上記「attribution行の読み方」参照〉
とは別の孫であることに注意）**: 計画書DOC-2608021229-a §9.3は「保存期間: 既定14日、`ocw-meter prune`で削除」と
書いていたが、`prune`はどの孫の実装スコープにも入っておらず、計画時の書き漏れだった。
（旧傘の）孫5で以下の理由により**意図的に未実装のまま据え置く**と決定した。
**`prune-diagnostics`（上記）とは別物である点に注意**: `prune-diagnostics`が消すのは
`state/meter-errors.jsonl`と`state/quota-worktree-refusal.json`という自己診断・状態ファイルのみで、
**`events/`（費用履歴そのもの）には一切触れない**。ここで未実装のまま据え置いているのは
`events/`を消す`prune`の方であり、`prune-diagnostics`の追加によってこの決定が変わったわけではない:

- `events/`（費用履歴そのもの）は数十MB/年〜数百MB/年規模（上記実測）であり、資産として残す価値が
  ディスクコストを上回る。誤って自動削除する仕組みを持ち込むリスクの方が大きい
- `raw/`（`OCW_METER_RAW=1`時のみ生成、既定オフ）は元々opt-inかつ再現性の低い生データであり、
  肥大化した場合は`rm -rf ~/.local/state/ocw-meter/raw/`で無条件に安全に削除できる
  （events/やstate/には一切影響しない、独立したディレクトリのため）
- 自動削除ロジック（cron等）を追加すること自体が「観測は本番フローに一切割り込まない」という
  本傘の設計方針（計画書§7.1）に新しい可動部を足すことになり、費用対効果に見合わない

必要になった場合の手動削除パス（**いずれもocw-meterの動作を止めない**）:

```bash
# raw/ を丸ごと削除（既定では空。OCW_METER_RAW=1を使った場合のみ意味がある）
rm -rf ~/.local/state/ocw-meter/raw/

# 古いイベントファイルを個別に削除（費用履歴が失われる点に注意）
rm ~/.local/state/ocw-meter/events/2026-01-*.jsonl
```

将来もし実際に運用上の困りごと（`report`/`validate`の実行時間が無視できなくなった等）が出た場合は、
その時点で`ocw-meter prune`の実装を独立したPRとして起票すること（本PRのスコープには含めない）。

保存レイアウト: `events/YYYY-MM-DD.jsonl`（基本はappend-only, mode 600。**例外**: 同一`idempotency_key`を再送すると
後勝ち(last-write-wins)でその日のファイル内の該当行をmkstemp+os.replaceで原子的に置き換える）/
`state/seen-keys/YYYY-MM.txt`（`idempotency_key`による重複排除）/
`quarantine/YYYY-MM-DD.jsonl`（`validate`が隔離した破損イベントの隔離先）/
`quarantine/ingest-transcript.jsonl`（`ingest`が隔離した破損transcript元行の隔離先。前者とは別カウントで
`report`に出る。生コンテンツは保存しない）/
`state/ingest-cursor.json`（`ingest`の増分読み取りカーソル）/
`state/session-pr-links.json`（`ingest`がtranscriptの`pr-link`行から学習したsession→PRの対応。
増分実行をまたいで保持される）/
`state/meter-errors.jsonl`（`meter.error`自己診断専用。
`events/`とは別ファイルにすることで、後勝ちdedupによるイベントファイル書き換えと競合せずlock無しで追記できる。
ただし `ocw-meter prune-diagnostics --apply` はこのファイルを丸ごと書き換える唯一の例外で、
書き換えの瞬間と重なった追記1行を失う可能性がある）/
`state/quota-last-sample.json`（`snapshot-quota`のサンプリング間隔自制・同一window内の異常値検知に使う
直近サンプルの状態）/
`raw/YYYY-MM-DD/*.json`（`OCW_METER_RAW=1`のときのみ。`snapshot-quota`が保存するredaction済みの
statusLine生スナップショット。既定では作成されない）。
ディレクトリは mode 700。`ocw-meter report` は `meter-errors.jsonl` の件数も表示する。

**プライバシー方針**: プロンプト全文・モデル応答全文・ソースコード本文・APIキー・認証ヘッダ・トークン類は
一切保存しない。`--key value` で渡された値のうち `sk-...`（任意長）/ `Bearer ...` / `Authorization: ...` /
GitHub token形式（`ghp_...` 等 / `github_pat_...`）に一致する値、キー名が
`api_key` / `token` / `secret` / `password` / `authorization` に一致するものは保存前に `[REDACTED]` へ置換される。
この置換は保存物だけでなく、meterが出す例外・警告メッセージにも適用される。

**既知の限界（カバレッジは「全部取れている」ものではない — 計画書5.10 / DOC-2608021229 §2.2 実測）**:
- **背景ユーティリティ呼び出し（タイトル生成・要約等）はtranscriptに一切記録されない
  （旧構成での実測カバー率 0%）。** 旧構成ではここにだけ `deepseek-v4-flash` を使っていたため
  モデル単位で 0% に見えたが、原因は呼び出しの役割である。この分は `ingest` では取得できない。
  サブエージェント（Agent ツール）の分は `<slug>/<session>/subagents/agent-*.jsonl` に
  別ファイルで記録され、#184（2026-10-31）から `ingest` が読んでいる
  （`CLAUDE_CODE_SUBAGENT_MODEL=deepseek-flash` で動く）
- **メインセッションのモデルはtranscriptに記録される。** 現構成のメインは `deepseek-flash[1m]`
  （`deepseek-flash` として記録・計上される）。カバー率の実測は旧構成のメイン `deepseek-v4-pro` で
  約89%（残り約11%は他マシン・別期間・streaming中断/retryで課金されたが記録されない分などが要因。
  正確な内訳は provider管理画面との突合が必要 — `ocw-meter report --reconcile --provider-total <model>=<tokens>` を使うこと）。
  `deepseek-flash` をメインにした現構成での再測定はしていない
- `snapshot-quota`（Claude利用枠取得）は `claude-ds`（DeepSeek経由）セッションでは `rate_limits` を
  原理的に取得できない（Claude.aiサブスクリプションの利用枠であり、DeepSeek APIには適用されない）。
  また5時間枠に到達して待機した際の挙動は未観測（その状況が発生した際のログをまだ収集できていない）であり、`blocked`の検出は
  best-effort（`claude/README.md` §3.4参照）
- PR紐付け（`pr-link`）は`ingest`実行時点で読めた範囲の情報に基づく。transcriptへの`pr-link`追記が
  後から起きても、既に書き込み済みの`usage.message`イベントは遡って更新されない
  （`cost_estimate_usd`と同じ「過去は再計算しない」方針）
- `event`/`bind-pr` は1呼び出しごとに git メタ情報の解決（subprocess呼び出し数回）と
  月次seen-keysファイルの全読み込みを行う（実測 約75ms/回）。`ocw`/`pr-review-loop` の工程境界イベント
  （1runあたり数十件）には十分だが、**大量イベントをループでこのCLI経由で書き込む用途には向かない**。
  `ingest` はこの制約を踏まえ、Herdr/run/pr情報を1回だけ解決し、seen-key集合と書き込みロックを
  バッチ全体で保持する専用パス（`bulk_write_events`）を持つ
- **`usage.message`の`run_id`は、`ingest`をworktree削除（`ocw rm`）より後に実行すると直接解決できない。**
  直接解決（`resolve_run_id_via_ocw_run_id_file`）は、そのメッセージの`cwd`（worktreeパス）配下の
  `<git-dir>/ocw-run-id`ファイルを**ingest実行時点**で読む方式であり、`ocw rm`はそのファイルを
  worktreeごと削除する。孫5より前の実測ではこの直接解決だけでは**3,043件 / 57,164件（5.3%）**しか
  `run_id`が埋まっていなかった。
  **孫5で`quota.sample`との`session_id` joinを追加し、直接解決に失敗した`run_id`/`role`を
  quota.sample由来の値で補うようになった**（`quota.sample`の記録開始＝2026-08-01以降の実測では
  `run_id` 61.6%・`role` 72.1%まで上がる。フッターの`attribution`行の読み方は上記
  「attribution行の読み方」参照）。**ただしこのjoinは`quota.sample`の記録開始より前へは遡れない**
  ため、100%には到達しない。direct・session_idのどちらでも解決できなかった`run_id`/`role`は、
  後から同じtranscriptを再ingestしても直らない（他のフィールドと同じ「過去は再計算しない」不変条件
  のため。ただしreport実行時のsession_id join（読み取り時の補完）は保存ファイル自体を書き換えず、
  実行のたびに新しく解決できた分が反映される）。`ocw-meter report --phase`（工程別トークン内訳。
  `run_id`でphase.start/endの時間窓と対応付ける — `docs/reference/DOC-2608021229-c_...`§2.3参照）を
  より確実に使うには、引き続き**PRの作業中〜マージ直後、worktreeを消す前に`ocw-meter ingest`を
  実行する運用が望ましい**（`session_id` joinは直接解決の救済策であり、完全な代替ではない。
  `docs/reference/DOC-2608021229-b_...`§2の計測手順に反映済み）。`--model`/`--role`/
  `--pr`はこの制約の影響を受けない（`run_id`ではなく`model`/`role`/`pr_number`を直接見るため）

### 3.4 persona — 人格のパーソナライズを変える単一の入口

このマシンでの人格のパーソナライズ（口調・一人称/二人称・キャラクター付けなど）の実体は
`~/.claude/CLAUDE.machine.md`（実体は世代を経由しない固定パス。詳細は
[claude/README.md](../claude/README.md)）。Claude Code / OpenCode はこのファイルを live に
読むため、編集するだけで即座に反映される。Grok は `~/.grok/rules/` の symlink 経由で読み、
次に始めた会話から反映される。**Codex と Muse は別ファイルを追加で読み込む手段が
無い**ため（`AGENTS.override.md` は存在しても置き換えであって追加読み込みではないことを
確認済み — [ADR DOC-2609162327](../docs/adr/DOC-2609162327_claude-md-machine-local-tone.md)
§6）、`claude/CLAUDE.md` + `CLAUDE.machine.md` を連結生成した実ファイルを別途持っており、
これを再生成しない限り Codex には反映されない（Muse も `~/.config/muse/AGENTS.md` へ同じ仕組みで
連結生成した実ファイルを持つ。ADR DOC-2612171738）。`persona` はこの再生成も含めて、どのエージェントでも
共通で「パーソナライズを変えるときの入口」を1つにするコマンド。

```bash
# $EDITOR で CLAUDE.machine.md を開き、閉じたら Codex・Muse 向け生成物を自動で再生成する
persona

# 編集せず、Codex・Muse 向け生成物だけを再生成する
# （CLAUDE.machine.md を別の手段で書き換えた後など）
persona --regen
```

- Codex（`${CODEX_HOME:-$HOME/.codex}`）・Muse（`${XDG_CONFIG_HOME:-$HOME/.config}/muse`）は、
  このマシンに未導入（ディレクトリが存在しない）の場合、それぞれ再生成がスキップされる（何もしないログを出して正常終了する — `codex/deploy.sh` と同じ判断基準）
- 生成ロジックは `codex/deploy.sh` と共有しており（`shared/helpers.sh` の
  `generate_codex_agents_md()`）、二重管理していない
- **redeploy は不要。** どちらのモードも `~/.claude/CLAUDE.machine.md` の実体
  （固定パス）と、Codex 向け生成物の実体（同じく固定パス）を直接書き換える

### 3.5 dfup — ローカル → 共有サーバのファイルアップロード

手元のマシンにあるファイル（議事録・データ等）を、共有サーバ上で動く Claude Code から
触れる場所へ運ぶためのコマンド。**ローカルマシン側から、引数なしで叩く。**

```bash
# 1. 送りたいものを out/ に置く（ディレクトリは初回実行時に自動で作られる）
cp ~/Downloads/議事録.md ~/dfxfer/devbox/out/

# 2. 送る
dfup
```

`~/dfxfer/<宛先>/out/` の**中身**が、リモートの `~/dfxfer/inbox/` へ rsync される。

| ローカル | → | リモート |
|---|---|---|
| `$DFXFER_DIR/<宛先>/out/` | `dfup` | `<宛先>:$DFXFER_REMOTE_UP_DIR/` |

**転送後もローカルの原本は残る**（コピーであって移動ではない）。rsync の差分転送なので、
同じディレクトリを何度送っても2回目以降は差分だけが飛ぶ。

**リモートの `~/dfxfer/inbox/` は初回実行時に自動で作られる**（`dfup` が転送前に ssh 経由で
`mkdir -p` する）。rsync は転送先の**最後の1階層だけ**を自動的に作るため、`~/dfxfer` 自体が
まだ無い宛先にそのまま転送すると素の rsync エラーで失敗する。新規に作った場合はその旨を
1行表示する（`DFXFER_REMOTE_UP_DIR` のタイポで意図しない空ディレクトリができたときに
気づけるように）。**`dfup -n`（dry-run）はこの作成をスキップする**ため、リモートには
何も作られない。

#### 設定

宛先はマシンごとに違うので、git 管理下ではなく `~/.zshrc.local` に置く。
**`dfup` は zsh とは別プロセスなので `export` が必須**（設定例は
[zsh/README.md](../zsh/README.md) の「Machine-Local Settings」にもある）:

```bash
cat >> ~/.zshrc.local <<'EOF'
export DFXFER_HOSTS="devbox"   # 宛先の一覧（空白区切り）
export DFXFER_HOST="devbox"    # 既定の宛先
EOF

source ~/.zshrc
```

| 環境変数 | 既定値 | 役割 |
|---|---|---|
| `DFXFER_HOSTS` | （空） | 宛先名を空白区切りで列挙したリスト |
| `DFXFER_HOST` | （空） | 引数なしで使う既定の宛先名 |
| `DFXFER_DIR` | `$HOME/dfxfer` | ローカル側のベースディレクトリ |
| `DFXFER_REMOTE_UP_DIR` | `dfxfer/inbox` | リモート側のアップロード受け皿ディレクトリ（リモートのホームからの相対パス） |
| `DFXFER_RSYNC` | （空） | 使う rsync を明示指定する（自動探索をスキップする） |

**宛先名は `~/.ssh/config` の `Host` エイリアス**であって、ホスト名ではない。
`dfup` は ssh の設定を一切代行しないので、先に `ssh <宛先名>` が鍵認証で通ることを
確認しておくこと。

```
Host devbox
  HostName devbox-001.example.com
  User your-name
  IdentityFile ~/.ssh/id_ed25519
```

宛先は次の順で決まる:

1. `DFXFER_HOST` が設定されていればそれ
2. 未設定で `DFXFER_HOSTS` がちょうど1つならそれ
3. それ以外（未設定・候補が複数・`DFXFER_HOST` がリストに無い）は**エラーで停止**し、
   `~/.zshrc.local` に何を書けばよいかを表示する

**`DFXFER_REMOTE_UP_DIR` / `DFXFER_REMOTE_DOWN_DIR` に空白を含むパスを設定しないこと。**
リモート側のパスは ssh のコマンドラインを経由するため、空白があると分割される。

#### 宛先ごとにディレクトリを分ける理由

ローカル側は `$DFXFER_DIR/<宛先>/` と、宛先名ごとに切ってある。単一の送信ディレクトリに
すると、既定の宛先を切り替えた瞬間に、前の宛先向けに置いたままだったファイルが
新しい宛先へ飛んでしまう。

#### rsync に追加の引数を渡す

`dfup` に渡した引数はそのまま rsync へ透過する。何が飛ぶのかを先に確認したいときは:

```bash
dfup -n          # rsync の dry-run
```

#### 消さないこと

`dfup` は `--delete` も `--remove-source-files` も使わない。**ローカルの原本も、
リモートに既にあるファイルも、このコマンドが消すことはない。** 片道のコピーに徹している。

設計の経緯（macOS 標準 rsync に `--iconv` が無いこと、宛先ごとにディレクトリを切る判断、
自動同期を見送った判断）は計画書
[DOC-2609172237](../docs/planning/DOC-2609172237_file-handoff_計画.md) を参照。

### 3.6 dfdown — 共有サーバ → ローカルマシンのファイルダウンロード

共有サーバ上で動く Claude Code が `~/dfxfer/outbox/` に置いた成果物を、手元のマシンへ
持ち帰るためのコマンド。**ローカルマシン側から、引数なしで叩く。**（`dfup` と同じく、
どちらの方向のコマンドもローカルマシン側で実行する。）

```bash
# 落とす
dfdown

# 2. 落ちてきたものを確認する（ディレクトリは初回実行時に自動で作られる）
ls ~/dfxfer/devbox/in/
```

リモートの `~/dfxfer/outbox/` の**中身**が、`~/dfxfer/<宛先>/in/` へ rsync される。

| リモート | → | ローカル |
|---|---|---|
| `<宛先>:$DFXFER_REMOTE_DOWN_DIR/` | `dfdown` | `$DFXFER_DIR/<宛先>/in/` |

**転送後もリモートの原本は残る**（コピーであって移動ではない。`dfup` と同じ方針 — 計画書 5.4）。
rsync の差分転送なので、同じディレクトリを何度落としても2回目以降は差分だけが飛ぶ。

**リモートの `~/dfxfer/outbox/` は初回実行時に自動で作られる**（`dfdown` が転送前に ssh 経由で
`mkdir -p` する）。rsync が自動的に作るのは転送先の**最後の1階層だけ**（`~/dfxfer` 自体は
作らない）で、しかもそれは push 方向（`dfup`）の話であって、pull 方向（`dfdown`）は送り元
ディレクトリが無いとそもそも素のエラーで失敗する。そのため `dfup` / `dfdown` はどちらも
転送前に ssh 経由でディレクトリを用意しており（3.5参照）、手元の `~/dfxfer/<宛先>/in/` と
同じく人間が事前に用意する必要がない。新規に作った場合はその旨を1行表示する
（`DFXFER_REMOTE_DOWN_DIR` のタイポで意図しない空ディレクトリができたときに気づけるように）。
**`dfdown -n`（dry-run）はこの作成をスキップする**ため、リモートには何も作られない。

**アップロード用（`~/dfxfer/inbox/`）とダウンロード用（`~/dfxfer/outbox/`）はリモート側で別ディレクトリ
に分かれている。** 同じディレクトリを共用すると、`dfup` で送ったファイルがそのままリモートに
残り、次に `dfdown` を叩いたときに「新着」として送り返されてくる（アップロードした自分のファ
イルが手元に返ってくるだけの往復になる）ため。

#### 設定

宛先の決定規則・環境変数（`DFXFER_HOSTS` / `DFXFER_HOST` / `DFXFER_DIR` / `DFXFER_RSYNC`）は
`dfup` と**完全に共通**（`bin/dfxfer-lib.sh` を両方が同じロジックで source している）。
リモート側の受け渡しディレクトリだけは `DFXFER_REMOTE_UP_DIR`（`dfup` 用、既定 `dfxfer/inbox`）と
`DFXFER_REMOTE_DOWN_DIR`（`dfdown` 用、既定 `dfxfer/outbox`）に分かれている。設定方法・
宛先ごとにディレクトリを分ける理由・`~/.ssh/config` の `Host` エイリアスであることは、
上記「3.5 dfup」の「設定」節を参照。

#### rsync に追加の引数を渡す

`dfdown` に渡した引数はそのまま rsync へ透過する。何が落ちてくるのかを先に確認したいときは:

```bash
dfdown -n          # rsync の dry-run
```

#### 消さないこと

`dfdown` は `--delete` も `--remove-source-files` も使わない。**リモートの原本も、
ローカルに既にあるファイルも、このコマンドが消すことはない。** 片道のコピーに徹している。

### herdr-resume

WSL / Windows の再起動で止まった Claude の会話のうち、**再開してよいものだけ**へ再開の指示を送る（Python 3、標準ライブラリだけ）。
計画書 DOC-2611151244 の孫2。判定の根拠と記録の方式は ADR DOC-2611151247 を参照。

```bash
herdr-resume plan      # 判定だけ出す（何も送らない）。--json あり
herdr-resume recover   # 判定して送り、last-recovery.json を書く。同じ boot_id では1回だけ送る
```

- 入力は `claude/hooks/session-state.sh`（Claude Code のフック）が書く `${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/sessions/<session_id>.json`
  と `herdr pane list`。**フックは `claude/settings.json` に登録されるので、配布後はすべての Claude の会話で動く**
- 判定: 作業中だった・巡回 cron が有効な待機中だった会話には送る。承認待ち・質問待ちだった会話、巡回の無い待機中、記録の無い会話、
  Claude 以外には送らない（要確認として報告に載せる）。迷ったら送らない
- 出力: `reboot-recovery/last-recovery.json`（`boot_id`・`windows_last_boot`・`sent`・`not_sent`〈理由と `needs_human`〉）
- `HERDR_RESUME_BOOT_ID` で `boot_id` を差し替えられる（再起動を模す手での確認用）
### 3.7 rebootctl — Windows の勝手な再起動からの復帰の入口

Windows Update の再起動で WSL が落ちたあと、人間がサインインしなくても Herdr を起こし、止まった会話の再開へつなぐ。
採用理由・効く設定と効かない設定・方式の比較は ADR DOC-2611151248。

#### 人間が最初に1回やること

```bash
rebootctl setup    # 表示だけ。何も実行しない
```

出力を**管理者 PowerShell** に貼る。(1) 再起動止めのポリシー（`AUOptions=4` と `NoAutoRebootWithLoggedOnUsers=1`）と、
(2) 起動時のタスク（既定の名前は `dotfiles-reboot-recovery`。サインイン無しで、1つの `wsl.exe -u root` の中で
共有を張る Windows 側のスクリプトを（60秒の上限つきで）呼び、同じ起動の中で `rebootctl netuse-boot` に進み、ユーザーに切り替えて
`rebootctl boot --hold` を走らせる）が入る。共有を張る操作は、`REBOOTCTL_NAS_UNC`（`\\<ホスト>\<共有>`）と
`REBOOTCTL_NAS_MAP_SCRIPT`（スクリプトの Windows 形式のパス。`\` は `/` に直して埋め込む。英数字と `. _ / : + @ % , = ~ -` だけで、空白・引用符・括弧は断る。UNC も英数字と `. _ -` だけ、末尾の `$` は可）が両方設定されているときだけ表示に含まれる
（下の NAS の節。UNC だけのときは、NAS には届かないと表示する。スクリプトと資格情報はこのリポの外で配る。ADR DOC-2611151248 §9）。

タスクの名前を PC ごとに変えるには、`REBOOTCTL_TASK_NAME` か、ファイル `${XDG_CONFIG_HOME:-~/.config}/reboot-recovery/task-name`
の1行目に書く（環境変数が優先。英数字と `.` `_` `-` だけで、前後の空白は無視する）。`setup`・`status`・`pause`・`resume`・`watch` の全部に効く。
cron から呼ぶ `watch` と対話のシェルの `pause` は環境変数を共有しないので、同じ名前を見せたいときはファイルに書く。
使えない文字を含む名前のとき、名前を使うこれらのコマンドは終了コード 2 で断る。`boot` / `netuse-boot` は止まらず、既定の名前で進む
（再起動のあとに Herdr が戻らなくなるのを避けるため）。
**登録済みの PC で名前を変えるときは、先に古い名前のタスクを外す**（管理者 PowerShell で
`Unregister-ScheduledTask -TaskName <古い名前> -Confirm:$false`）。`Register-ScheduledTask -Force` が置き換えるのは同じ名前のタスクだけなので、
外さないと古いタスクが残り、`pause` で止まらず、再起動のときに2つが同時に走る。`setup` は、名前が既定と違うときにも同じ案内を出す。
以下の「既定の名前」（`dotfiles-reboot-recovery`）が出てくるコマンドは、名前を変えた PC では自分の名前に読み替える。
タスクは配布された `~/bin/rebootctl` を呼ぶので、先に `deploy-all.sh` で配っておくこと。

あわせて、**管制の会話を信頼済みにする**（人間が1回）。管制の会話は専用のフォルダ
`${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/control`（`REBOOTCTL_CONTROL_DIR` で差し替え）で起こす。Claude Code は
`$HOME` のフォルダの信頼を保存しないので、そこで起こすと毎回、信頼の確認で止まる。専用のフォルダを一度 `claude` で開き、
信頼を承認しておく:

```bash
mkdir -p "${XDG_STATE_HOME:-$HOME/.local/state}/reboot-recovery/control"
cd "${XDG_STATE_HOME:-$HOME/.local/state}/reboot-recovery/control" && claude   # 信頼を承認して抜ける
```

**今ある管制のワークスペースは `$HOME` で作られたものなので、配ったあとに一度閉じる**（`boot` はラベル「管制」の
ワークスペースがあれば作業フォルダを見ずに使うため、閉じないと、復元された `$HOME` のワークスペースが残って
信頼の確認で止まり続ける。閉じると次の `boot` が専用のフォルダで作り直す）。

#### 確認方法

```bash
rebootctl status         # 人が読める形
rebootctl status --json  # 巡回など機械向け
```

Windows 側（ポリシー・アクティブ時間・再起動待ち・最終起動時刻・タスクの登録）と WSL 側（`boot_id`・Herdr サーバの生死）を
読むだけで、何も書き換えない。`powershell.exe` が使えないときも落ちず、読めなかったと出す。

Herdr サーバは動いている版も出す。0.9.2 より前なら、再起動のあと Muse の会話が自動で戻らないと警告する
（更新の手順は DOC-2612220955、理由は ADR DOC-2612220956）。

NAS に届くかも見る。確認先は環境ごとに違うので、環境変数で渡す（未設定の確認は飛ばして「未設定」と出す）:

```bash
export REBOOTCTL_NAS_MOUNT=/mnt/nas          # WSL の中のマウント先（cifs）
export REBOOTCTL_NAS_UNC='\\<ホスト>\<共有>'   # Windows から見た共有フォルダ
rebootctl status
```

`REBOOTCTL_NAS_UNC` のホスト名は、他のツールの設定の UNC・資格情報マネージャーと同じ短い名前（`.local` 無し）にする。
WSL の cifs のマウント元の名前をそのまま写さない。名前が違うと、起動時の `net use` が張る接続と他のツールが開く接続が
別になり、サインインしない再起動のあと NAS に届かない（`status` の UNC の欄も同じ値を確かめるので「届く」と出て、失敗が見えない。ADR §8・§9）。

出るのは、WSL の中のマウント・Windows のプログラムから UNC・Windows のプログラムから WSL のマウント経由（`wslpath -w`）の
3つ。起動時タスク（S4U）のログオンには NAS の資格情報が無いので、共有を張るのは、タスクの root の操作が `netuse-boot` の直前に
同じ `wsl.exe` の起動の中で呼ぶ Windows 側のスクリプトの仕事で、`rebootctl` は資格情報を扱わない（ADR DOC-2611151248 §9）。
サインインしない再起動のあとも、3つとも「届く」が想定どおり。UNC だけ届かないときは、起動時に共有が張れなかった可能性があるので
`boot.log` の `netuse:` の行（`rebootctl` が届くかを確かめた結果）と、スクリプトのログを見る。
WSL 経由のパス（`\\wsl.localhost\...`）は 9P を経由して転送が大きく遅いので、Windows のプログラムには渡さず UNC で直接使う。

#### boot

`rebootctl boot` はタスクが呼ぶ入口で、手で叩いても安全（冪等）。Herdr のサーバが動いていなければ起動し、会話の復元を
待ち、`herdr-resume` があれば `herdr-resume recover` を呼ぶ。記録は `${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/boot.log`。
`--hold` は最後に居座って WSL を落とさない（タスク専用）。共有を張る仕事は `boot` の中ではなく、タスクの操作が先に呼ぶ外のスクリプトが行い、そのあとの
`rebootctl netuse-boot //<ホスト>/<共有> <ユーザー名> ...`（root で呼ぶ）が、UNC に届くかを `boot.log` に記録し、同じ `wsl.exe` の起動の中で
ユーザーに切り替えて `boot` を呼ぶ。操作を分けると接続が届かない。届かなくても確かめられなくても 0 で終わり、`boot` まで進む。`--once-per-boot` は、この起動で boot が最後まで終わっていれば何もしない（タスクの繰り返し用）。

**WSL だけが起き直したとき。** `rebootctl setup` のタスクは、起動時に加えて5分おきにも走る。`boot --hold` は WSL が
生きているあいだ居座るので、同時に2つは走らない（`IgnoreNew`）。WSL だけが落ちて `wsl.exe` が終わると、次の繰り返しが
WSL ごと起こして `boot` を呼ぶ（最大5分で拾う。WSL が落ちたまま起き直さない場合もここで起こす）。拾えないのは
Windows 自体が止まっているとき。起動の種類は `boot_id` が前回と違うときに決め、Windows の最終起動時刻が前回と同じなら
WSL だけの起き直し、違えば Windows の再起動、読めない・前回が無ければ不明とする。記録は
`${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/boot-state.json`（`cause`）で、管制の会話が通知文に使う。
**意図して止めた WSL も、最大5分で起き直る。** 繰り返しは「落ちた」と「`wsl --shutdown` で止めた」を区別しない。
vhdx の圧縮や `wsl --export` のために WSL を止めておくときは、`rebootctl pause` を使う:

```bash
rebootctl pause              # 起動タスクを無効にする（WSL は止めない）
rebootctl pause --shutdown   # 無効にできたあとで wsl.exe --shutdown も打つ（走っている会話・学習がすべて止まる）
rebootctl resume             # WSL の中から、起動タスクを有効に戻す
```

圧縮のあと WSL が止まっているときは、PowerShell で戻して WSL を起こす:
`Enable-ScheduledTask -TaskName dotfiles-reboot-recovery; Start-ScheduledTask -TaskName dotfiles-reboot-recovery`
（`Start` は手動で1回走らせて WSL を起こし、`boot` まで走らせる。5分おきの繰り返しは起動時トリガーが発火したときに始まるので、`Enable` と `Start` のあとも戻るとは限らず、実機では確かめていない。確実に戻るのは次の Windows の再起動のあと（登録し直しても、起動時トリガーが発火するまで繰り返しが始まるとは限らない）。戻ったかは、`wsl --shutdown` のあと5分以上待って WSL が起き直すかで見る）。`pause` / `resume` は決めた引数（`pause --shutdown` だけ）以外を、`--help` を含めて何もせず拒否する。呼ぶ実行ファイルは
`REBOOTCTL_POWERSHELL` / `REBOOTCTL_WSL_EXE` で差し替えられる（テストと手元の確かめは偽物で行い、本物のタスクを変えない）。
`pause` は `Disable-ScheduledTask` を呼ぶだけで、権限が足りなければ
失敗して理由と管理者 PowerShell で打つ形を表示し、そのときは WSL を止めない（実機での権限は未確認）。
**戻し忘れると、無効のタスクは起動時トリガーでも走らないので、Windows の再起動のあとも WSL・Herdr・管制の会話が起きず、
再起動からの復帰がまるごと止まる。** `rebootctl status` の「起動タスク」の欄は登録の有無に加えて状態（`Disabled` / `Ready`）も出し、
無効のときは戻す案内を出す。
**タスクは登録し直しが要る**（`rebootctl setup` の出力を管理者 PowerShell に貼る。繰り返しは起動時トリガーの発火から始まるので、登録した直後から効くとは限らず、確実なのは次の Windows の再起動のあと。登録済みのタスクは古い形のまま動き続け、
起動時には今までどおり走るが、WSL だけの起き直しは拾わない）。

**起動時の差し込み口。** `boot` は最初（会話の復元を待つより前）に、次の置き場の実行ファイルを呼ぶ:

| 項目 | 決まり |
|---|---|
| 置き場 | `${XDG_CONFIG_HOME:-~/.config}/reboot-recovery/boot.d/`（`REBOOTCTL_BOOT_D` で差し替え） |
| 呼ぶ対象 | 直下の、実行権のある通常ファイル（ドットで始まる名前・ディレクトリ・実行権の無いファイルは呼ばない） |
| 呼ぶ順 | 名前順（`LC_COLLATE=C`）。`10-` `20-` のように数字を前に付けて順を決める |
| 時間の上限 | 1本ごとに60秒（`REBOOTCTL_HOOK_TIMEOUT` で変更）。時間切れ・失敗でも次の1本と `boot` の続きは止まらない。常駐させたい処理は呼ばれた側で切り離して起動する |
| 出力 | 標準出力・標準エラーとも `boot.log` へ。標準入力は空 |
| 渡す環境変数 | `REBOOTCTL_BOOT_CAUSE`（`windows_reboot` / `wsl_restart` / `unknown`）・`REBOOTCTL_BOOT_ID`・`REBOOTCTL_WINDOWS_LAST_BOOT`（読めなければ空。前回の値は渡さない） |
| 呼ばれる回数 | `boot` が走るたび。手で `boot` を叩いても、同じ起動で複数回呼ばれうる。**呼ばれる側は何度呼ばれても害が無いように作る** |

設計の経緯は ADR DOC-2611242024。

最後の手順4で**管制の会話**（スキル `control-tower`。ADR DOC-2611151326）を起こす。Herdr に、ラベル `管制`・cwd `$HOME` の
ワークスペースを作り、`claude --model sonnet --name 再起動管制` を起動する。ラベル `管制` のワークスペースが既にあれば
作り直さない（何度呼んでも1つだけ）。Herdr が復元した会話は待つだけなので、待機中ならそのペインへ起動時の手順を送り、
承認待ちなどには送らず、エージェントが居なければ起動し直す。`claude` が無い・起こせないときは `boot.log` に書いて続行し、
手順1〜3 は止めない。起動後の会話が `last-recovery.json` をスマホへ通知する。スキルが
`~/.claude/skills/` に配られていること（`deploy-all.sh`）が前提。

#### watch（再起動待ちの予告。cron に登録する）

`rebootctl watch` は、Windows が再起動待ちのときだけ管制の会話（ラベル `管制`）へ予告の手順を頼む（ADR DOC-2611232111）。
`rebootctl status --json` を読むだけで、再起動待ちでなければ何も送らず、モデルも呼ばない。同じ `windows_last_boot` への
予告は1回だけで、印は `${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/control-tower.json` の `announced_reboot_for`
（書くのは `watch` だけ。再起動待ちが解けると消える）。管制の会話が待機中（idle / done）でないとき・無いときは送らず、
印も書かず、次の巡回で試す。結果は `boot.log` の `watch:` の行に残る。スマホへ通知するのは管制の会話で、cron の下の
`claude -p` ではスマホへ届かない（Remote Control が対話のセッションにしか無いため。理由は ADR）。

登録は**人間がマージと `deploy-all.sh` のあとに行う**（配布された `~/bin/rebootctl` を呼ぶため）。`crontab -e` に次の1行を足す
（分は 0 を避ける。標準出力・エラーは捨てる。記録は `boot.log` に残る）:

```
17 * * * * $HOME/bin/rebootctl watch >/dev/null 2>&1
```

登録の確かめ方: `crontab -l | grep 'rebootctl watch'` で行があること。cron の下で Windows が読めているかは、終了コードでは
分からない（読めなくても 0）ので、cron 相当の環境で `env -i HOME=$HOME PATH=/usr/bin:/bin ~/bin/rebootctl status --json` を叩き、
`windows_readable` が `true` であることを見る。cron の下で読めなかったときは `boot.log` に「watch: Windows 側を読めなかった」が残る
（`rebootctl` は cron の PATH に無い `powershell.exe` の置き場所を自分で足す。`status` も同じなので、この確かめと `watch` の条件は揃う。場所を変えるときは `REBOOTCTL_WIN_PS_DIR`）。
再起動待ちでないときは何も起きないのが正常。cron は WSL が動いているあいだだけ回る。

#### 起動の方式 A を確認する実験（人間が叩く）

`wsl --shutdown` はこのマシンで動いている会話を全部止める。叩く時刻は自分で決めること。

1. `rebootctl setup` の出力を管理者 PowerShell に貼ってタスクを登録する（登録済みなら飛ばす）
2. 通常の PowerShell で `wsl --shutdown` を打つ
3. `Start-ScheduledTask -TaskName dotfiles-reboot-recovery` を打つ
4. 1分ほど待って WSL を開き、`rebootctl status` で Herdr サーバが running か、`boot.log` に「boot: 終了」があるかを見る
5. **10分以上**待ち、WSL と Herdr サーバがまだ生きているか確認する
6. 本物の再起動で、サインインせずに待ち、同じ確認をする（傘の最終 PR の後の宿題）。あわせて `rebootctl status` の NAS の
   3つが上の想定どおりかを見る

試験をやめてタスクを外すとき（上の手順とは別。順に進めても行き着かない）:
`Unregister-ScheduledTask -TaskName dotfiles-reboot-recovery -Confirm:$false`

## 4. Customization

### ocw のコマンド差し替え

環境変数で commander / implementer / reviewer の実行コマンドを上書きできる:

```bash
# DeepSeek を使う場合（旧デフォルト）
export OCW_COMMANDER_COMMAND=claude-ds
export OCW_IMPLEMENTER_COMMAND=claude-ds

# 別のツールを指定
export OCW_REVIEWER_COMMAND=claude
```

各変数の名前・既定値・`--no-commander` 時の扱いは `ocw help env` を参照。

### claude-ds の API キー設定

```bash
# デフォルトのキーファイル
mkdir -p ~/.config/deepseek
echo "sk-your-api-key" > ~/.config/deepseek/api_key
chmod 600 ~/.config/deepseek/api_key

# 別の場所に置く場合
export DEEPSEEK_API_KEY_FILE=/path/to/your/api_key
```

## 5. Troubleshooting

### `which ocw` returns nothing

`~/bin` の PATH 追加は `zsh/.zshrc` のシェル起動時チェックに依存しています。`deploy.sh` で `~/bin` を新規作成した直後は、シェルを再起動してください:

```bash
exec $SHELL -l
```

bash 等他のシェルを使う場合は、各自で `~/bin` を PATH に通してください。

### `error: Herdr server is not running. Start or attach first with: herdr`

`ocw --herdr` は Herdr サーバーが起動している必要があります。先に `herdr` を実行してサーバーを起動するか、アタッチしてください。

### `Error: DeepSeek API key file not found: ~/.config/deepseek/api_key`

`claude-ds` の API キーが未設定です。以下を実行してください:

```bash
mkdir -p ~/.config/deepseek
echo "sk-your-api-key" > ~/.config/deepseek/api_key
chmod 600 ~/.config/deepseek/api_key
```

別のパスにキーを置く場合は `DEEPSEEK_API_KEY_FILE` 環境変数で指定してください。

### `error: run ocw from inside a Git repository`

`ocw` は Git リポジトリ（bare を含む）の中で実行する必要があります。カレントディレクトリが Git リポジトリのワークツリーか、bare リポジトリ自体であることを確認してください。

### `warning: VS Code CLI 'code' was not found`

`ocw` のデフォルトモード（`--herdr` なし）では worktree 作成後に VS Code を開こうとします。`code` CLI がインストールされていない場合、この警告が出ますが worktree 作成自体は成功しています。VS Code をインストールするか、`--herdr` モードを使用してください。

### VS Code を開かずに worktree だけ作りたい（スクリプト・自動化・動作確認用）

`ocw` 自体の動作をスクリプトや手元のシェルから直接検証したいとき、あるいは自動化パイプラインから呼ぶときは `OCW_NO_VSCODE` を使う。意味論（デフォルト・判定タイミング）は `ocw help env` を参照。

```bash
OCW_NO_VSCODE=1 ocw widget-maker
```

### `[ERROR] No destination configured.`

`dfup` の宛先が未設定です。`~/.zshrc.local` に `export` 付きで設定してください
（`export` を落とすと zsh の中だけの変数になり、別プロセスである `dfup` からは見えません）:

```bash
cat >> ~/.zshrc.local <<'EOF'
export DFXFER_HOSTS="devbox"
export DFXFER_HOST="devbox"
EOF

source ~/.zshrc
```

### `[ERROR] DFXFER_HOSTS lists more than one destination, and no default is set.`

候補が複数あるので、`DFXFER_HOST` でどれを既定にするか指名してください。
エラーメッセージが候補を列挙します。

### `[WARN] rsync at /usr/bin/rsync is not 3.x — transferring without --iconv.`

macOS 同梱の rsync（2.6.9 / openrsync）には `--iconv` がありません。転送自体は続行され、
ASCII のファイル名なら実害はありません。日本語ファイル名を送るなら 3.x を入れてください:

```bash
brew install rsync
# Homebrew が無い Mac（MacPorts）:
sudo port install rsync
```

インストール後は `dfup` が自動で 3.x の方を見つけます（`DFXFER_RSYNC` で明示することもできます）。

### `dfup` が「Nothing to send」と言う

送信元ディレクトリが空です。メッセージに出ているパス（既定は `~/dfxfer/<宛先>/out/`）に
ファイルを置いてから、もう一度実行してください。

### `dfdown` が「Nothing came down」と言う

今回の実行で新しく降りてきたファイルが0件でした（リモートの `~/dfxfer/outbox/` が空だったか、
前回までにすべて取得済みで差分が無かったかのどちらかです）。共有サーバ側で新しいファイルを
置いてから、もう一度実行してください。

### `dfdown` が「Done. This rsync reports no transfer statistics」と言う

転送自体は成功していますが、**使われた rsync が転送件数を報告できない**ため、
「今回何件降りてきたか」を判定できませんでした。表示された受信先ディレクトリの中身を
直接確認してください。

これは、バージョンを名乗らない rsync 互換コマンド（新しめの macOS が rsync の代わりに
同梱している openrsync など）を使ったときに出ます。件数の判定に使う `--stats` は、
知らないオプションを渡された側が転送前にエラー終了してしまうため、**バージョンを
確認できたときだけ**渡しています。件数まで出したい場合は `brew install rsync` で
本物の rsync を入れてください（日本語ファイル名を扱うなら、どのみち必要です）。

### `report` の `meter.error diagnostics` に見慣れない件数が並んでいる（過去のテスト汚染）

`ocw-meter`本傘（計画書
[DOC-2608081456](../docs/planning/DOC-2608081456_ocw-meter-accuracy_計画.md)）以前は、
`bin/tests/test_ocw_meter.py`の一部テストが`HOME`を明示的に上書きせずに`snapshot-quota`相当の
経路を叩いており、実`~/.local/state/ocw-meter`（テスト実行者本人の実ストア）へ
`state/quota-worktree-refusal.json`のエントリと`state/meter-errors.jsonl`の
`storage_home_inside_git_worktree`診断を書き込んでしまっていた（孫1で修正済み。テストは常に
`HOME`をテスト専用tempdirへ上書きするようになった）。もし過去にこのリポジトリでテストを実行した
実績があり、`report`の`meter.error diagnostics: N lines`にテスト由来と思われる古いエントリが
残っている場合は、`ocw-meter prune-diagnostics`（既定dry-run。上記参照）で内容を確認してから
`--apply`で掃除できる。`events/`（費用履歴そのもの）は対象外なので、費用データが失われる心配はない。
