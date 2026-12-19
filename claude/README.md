# Claude Code Config (claude)

## Overview

Claude Code の設定ファイル群。`~/.claude/` にデプロイして使う。

| File | Purpose | Deploy Method |
|---|---|---|
| `CLAUDE.md` | Claude Code の個人指示（プロジェクト横断で適用されるグローバル指示）。人格のパーソナライズ（口調など）は`CLAUDE.machine.md`への import のみを持ち、実体を含まない | symlink |
| `settings.json` | Claude Code の汎用設定（モデル、権限ポリシー、テーマ等）。マシン固有設定は**含まない** | 生成（マージ） |
| `settings.machine.json.example` | マシン固有設定のテンプレート・参照用サンプル。**配布されない**（手でコピーする用） | （手動コピー） |

`~/.claude/CLAUDE.machine.md`（マシン固有の人格のパーソナライズの実体）もこのリポジトリの中身では
**ない**。実体は `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/CLAUDE.machine.md` という、
`settings.machine.json` と同じ階層にある**世代を経由しない固定パス**にあり、
`~/.claude/CLAUDE.machine.md` はそこへの symlink として `CLAUDE.md` の隣に張られる（§3.1・§4.9参照）。
`settings.machine.json` と違い、こちらには移行元となる旧パスは無い（新規に導入した実体のため）。

`~/.claude/settings.machine.json`（マシン固有設定の実体）はこのリポジトリの中身では**ない**。
実体は `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/settings.machine.json`
という、`current` や `generations/` と同じ階層にある**世代を経由しない固定パス**にあり、
`~/.claude/settings.machine.json` はそこへの symlink として `settings.json` の隣に
張られる（§4参照）。世代（`claude/settings.machine.json`）を経由しないのは、git 非追跡の
マシン固有ファイルをワークツリーごとに持たせると、machine.json を持たないワークツリー
（傘や孫など）から deploy した瞬間に空扱いされて人間の設定が消えるため
（計画書 [DOC-2609121700](../docs/planning/DOC-2609121700_autopilot-permissions_計画.md)
設計6）。

## 1. Requirements

| Tool | Why | Install |
|---|---|---|
| **Claude Code** CLI | 設定ファイルの読み取り元 | `npm install -g @anthropic-ai/claude-code` |
| **Python 3** | `settings.machine.json` とのマージ、および学習済み `permissions.allow` の保全用。**`settings.machine.json` が無い環境では任意**（無ければ保全だけがスキップされ、ベース設定のみで生成される）。**`settings.machine.json` がある環境では必須**（無いと deploy が失敗する） | `mise use python@latest` |

## 2. Quick Start

初回（新規マシン、まだ何もデプロイしていない状態）は、単体の `claude/deploy.sh` ではなく
必ずリポジトリルートの `deploy-all.sh` を実行してください。単体実行は配布実体
（`current`）経由でしか読まないため、`current` がまだ無い新規マシンではエラーで終了します
（詳細はルート `AGENTS.md`「デプロイの仕組み」節と DOC-2610150520-b を参照）。

```bash
# 1. リポジトリルートから実行（初回は必ずこちら）
cd ~/.dotfiles
./deploy-all.sh --only claude

# 2. Verify
ls -la ~/.claude/CLAUDE.md         # symlink（current 経由）
ls -la ~/.claude/settings.json     # 実ファイル（deploy.sh が生成）
```

すでに一度 `deploy-all.sh` を実行済みで `current` が存在する状態であれば、
`claude/` ディレクトリから単体の `./deploy.sh` を実行しても構いません（配布実体を
作り直さず、既存の `current` を読み直すだけです）。

The deploy script:
- Creates `~/.claude/` directory with mode `700`（認証情報を置く可能性があるため）
- Symlinks `CLAUDE.md` → `~/.claude/CLAUDE.md`
- Symlinks `CLAUDE.machine.md` → `~/.claude/CLAUDE.machine.md`（固定パスの実体。無ければ
  空ファイルを作ってから symlink する。§3.1・§4.9参照）
- Symlinks `settings.machine.json` → `~/.claude/settings.machine.json`（固定パスの実体。無ければ
  空の `{}` を作ってから symlink する。§4参照）
- Generates `~/.claude/settings.json` as a real file（※symlink ではない）。入力は3つ:
  1. ベース設定（`claude/settings.json`）
  2. マシン固有設定（固定パスの `settings.machine.json`。存在すれば）
  3. **今まさに置き換えようとしている生成物（`~/.claude/settings.json`）の `permissions.allow`**
     — Claude Code が対話で学習した allow を deploy 越しに保全する（§3.2.1参照）

`~/.claude/skills/` はこのスクリプトの担当ではない。スキルは Claude Code 専用ではなく
Codex・OpenCode にも同じ実体が配られるため、トップレベルの `skills/` ツールが受け持つ
（[skills/README.md](../skills/README.md) / ADR
[DOC-2608272128](../docs/adr/DOC-2608272128_skills-multi-agent-distribution.md)）。

> **⚠️ 重要**: deploy 実行時に既存の `~/.claude/settings.json` はバックアップ（`.backup` 付きで退避）されます。
> `permissions.allow` は次回 deploy でも自動的に保全されますが（§3.2.1参照）、
> Herdr の `SessionStart` hook や `additionalDirectories` など**`allow` 以外のマシン固有設定は
> 保全されません**。失われるのを防ぐには、**deploy 前に `settings.machine.json`（固定パスの実体。
> §4参照）を作成**してください。固定パスの実体は生成のたびに空へ戻ることはない（§4冒頭参照）ので、
> 一度作れば以後の deploy で毎回作り直す必要はない。

## 3. What's Included

### 3.1 CLAUDE.md

Claude Code がセッション開始時に読み込むグローバルな個人指示（project-level の CLAUDE.md より優先度は低い）。

現在の設定:
- 人格のパーソナライズ（口調・一人称/二人称・キャラクター付けなど）は直書きされていない。
  `@~/.claude/CLAUDE.machine.md`（マシンローカルな固定パス実体への import）を指すだけで、
  空であればパーソナライズの指定は無し（通常どおりの人格・口調で応答する）がデフォルト
  （ADR [DOC-2609162327](../docs/adr/DOC-2609162327_claude-md-machine-local-tone.md)）
- 傘ブランチへの引き継ぎ判断（「こういうことをやりたい」が固まったら、入口の
  `task-intake` スキルでの振り分けを人間に提案する。PR 1本か複数か・どのリポに
  またがるかの判断は `task-intake` に任せ、複数PR規模なら `umbrella-handoff` スキルへ
  振り分けられる。人間がその会話で進めると決めた場合は提案しない）
- 大きい出力を文脈へ流し込まない作法（ファイルは必要な行範囲だけ読む・約100行/5,000字超の出力は
  一時ファイルへ書き出して要約だけ見る・長いファイルは丸ごと書き換えず変更する部分だけ編集する）。3エージェント
  共通の文書のため短く保ち、ツール名に依存せず書く。`skills/umbrella-orchestrator/SKILL.md` §3.2 の
  自動付与指示（全文は `skills/umbrella-orchestrator/references/spawn-suffix-same-repo.md` と `spawn-suffix-other-repo.md`）の3項目と同じ内容（調査: DOC-2610142335）

**人格のパーソナライズは `deploy` 不要、`~/.claude/CLAUDE.machine.md` を直接編集するだけで
即座に反映される。** `~/.claude/CLAUDE.machine.md` は固定パス
（`${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/CLAUDE.machine.md`）への symlink であり
（§4参照）、世代を経由しないため、単体の `claude/deploy.sh` はおろか `deploy-all.sh` の
再実行すら要らない。**以前 `claude/CLAUDE.md` に直書きされていた口調の指定をこのマシンへ移したい場合**は、
自分の口調の指定の文を `~/.claude/CLAUDE.machine.md` へ書く（エディタで編集するか、
`cat >~/.claude/CLAUDE.machine.md` で書き込む）。

初回 deploy 時は固定パスに実体が無いため空ファイルが自動生成される（`--dry-run` では生成
されない）。空のままならパーソナライズの指定なし（デフォルト）で応答する。

**このファイルは Claude Code 専用ではない。** [`codex/deploy.sh`](../codex/README.md) と
[`opencode/deploy.sh`](../opencode/README.md) も同じファイルを symlink しており、
`~/.codex/AGENTS.md` と `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` は実体としては
この `CLAUDE.md` と同一である（ADR
[DOC-2609072334](../docs/adr/DOC-2609072334_codex-opencode-global-instructions-distribution.md)）。
編集する際は3エージェント全部に影響することを意識すること。
Grok も `~/.claude/CLAUDE.md` を自分で読むので、影響は Grok にも及ぶ。

`~/.claude/CLAUDE.md` を直接編集すればその場ですぐに反映されるが、これは配布実体（世代
ディレクトリ）内のコピーを直接編集しているだけで、リポジトリの作業ツリー側
（`claude/CLAUDE.md`）には反映されない。恒久的に変更したい場合はリポジトリ側を編集して
再デプロイするか、編集のたびに即時反映させたいなら dev モード（`./deploy-all.sh --dev`）を
使うこと。詳細は §4.8 を参照。

### 3.2 settings.json

Claude Code の設定ファイル。以下の汎用設定を含む（マシン固有の `additionalDirectories`、
`hooks`（git-guard などの配布物のフックを除く。§3.5参照。machine 側の `hooks` は配布物に連結される — §4.3）は**意図的に除外**。`permissions.allow` は
リポジトリ側のベース設定には分類器対策の狭いルール（`mkdir -p` / `chmod +x` /
一時ディレクトリの `rm -r`。§3.5・ADR §3.3/§3.5参照）と、司令官と実装の孫が自分のペインだけを compact する
`ocw self-compact`（ADR DOC-2610130913。`herdr agent prompt` 全般は許していない）のみ含む。deploy 時には、これに加えて学習済みの分が自動的に
合成される — §3.2.1参照）。

| Setting | Value | Notes |
|---|---|---|
| `model` | `opus` | デフォルトモデル |
| `language` | `Japanese` | 応答言語 |
| `effortLevel` | `high` | 推論深度 |
| `theme` | `dark` | テーマ |
| `editorMode` | `normal` | エディタモード |
| `autoCompactEnabled` | `true` | 自動コンパクション |
| `cleanupPeriodDays` | `90` | transcript（`~/.claude/projects/`）を消すまでの日数（既定30）。`ocw-meter` の取り込み前に transcript が消えて使用量の記録が欠落するのを防ぐ保険。値の根拠は ADR DOC-2611010251_transcript-retention-days。`0` は検証エラーになるので使わない。マシンごとに変えるなら `settings.machine.json` で上書きする |
| `switchModelsOnFlag` | `true` | フラグによるモデル切り替え |
| `skipWorkflowUsageWarning` | `true` | ワークフロー警告スキップ |
| `permissions.defaultMode` | `acceptEdits` | 権限のデフォルトモード |
| `permissions.allow` | 分類器対策の狭いルール（9件） | `mkdir -p` / `chmod +x` / 一時ディレクトリの `rm -r` は auto mode の分類器待ちになるため、`permissions` 側で即決させる（ADR DOC-2609121719 §3.3/§3.5）。`ocw self-compact *` は司令官・実装の孫が自分のペインへ `/compact` と続きの1通だけを送る専用コマンド（宛先は `$HERDR_PANE_ID` 固定。ADR DOC-2610130913） |
| `statusLine` | `{"type":"command","command":"ocw-meter snapshot-quota"}` | Claude 利用枠(5時間枠・週間枠)のステータスバー表示。§3.4参照 |

#### 3.2.1 学習した allow は deploy 越しに保全される

Claude Code が対話中に「今後確認しない」で `~/.claude/settings.json` の
`permissions.allow` へ学習した内容は、**deploy を実行しても消えない**。
`claude/deploy.sh` は settings 生成の入力として、ベース設定・
`settings.machine.json`（存在すれば）に加えて、**今から置き換えようとしている
生成物自身の `permissions.allow`** を読み、重複を除いて合成する
（設計の詳細は計画書
[DOC-2609121700](../docs/planning/DOC-2609121700_autopilot-permissions_計画.md)
設計3を参照）。

**保全されるのは `permissions.allow` だけ。** `ask` / `deny` / `hooks` /
`additionalDirectories` などその他のキーは保全されない。理由は2つ:

- 優先順位は `deny > ask > allow` なので、保全した `allow` がフックの `deny` や machine 設定の
  `deny` / `ask` を弱める心配が要らない。`ask` や `deny` まで保全すると、対話や `/permissions` で
  一時的・誤って足された `ask` が deploy のたびに引き継がれ続けてしまう
  （実際に一度これが起きた。§2の「⚠️ 重要」参照）
- `hooks` や `additionalDirectories` のようなマシン固有の恒久設定は、
  `settings.machine.json` に書くのが正規の経路（§4.3・§4.5）

既存の生成物が無い・壊れている・`permissions.allow` を持たない場合は、
何も保全せず従来どおりベース（+machine）だけで生成する（deploy は失敗しない）。
`settings.machine.json` が無ければ `python3` が無くても保全をスキップして動作するが、
`settings.machine.json` がある環境では `python3` は必須である（§1参照）。

`--dry-run` では、何件の `allow` を保全する予定かをログに出す
（実ファイルには一切書き込まない）。

**保全は一方通行 — `allow` の取り消しは deploy では反映されない。** この仕組みは
「既存生成物の `allow` を無条件に次の生成物へ足し戻す」ものなので、**一度
`~/.claude/settings.json` の `permissions.allow` に入った項目は、以後どのような
deploy を実行しても消えない。** これは学習した allow を残したい場合は意図どおりだが、
`settings.machine.json` 由来の `allow` にも等しく効く。たとえば
`settings.machine.json.example` や §4.2 が例示する `"Bash"`（無条件許可）を一度
deploy した後、`settings.machine.json` からその行を削除して再デプロイしても、
生成物の `allow` には `"Bash"` が残り続ける。

取り消したい場合は、`~/.claude/settings.json` を直接編集する（または Claude Code の
`/permissions` から削除する）こと。`settings.machine.json` の行を消す・
`settings.machine.json` を削除する・`.backup` から復元する、のいずれも
**削除の取り消しにはならない**（§4.2・§4.7・§5「デプロイで既存設定が消えた」も参照）。

### 3.3 Skills

スキルは `claude/` の配布物ではない。Claude Code / Codex / OpenCode の3者が同じ
`SKILL.md` 形式を読むため、トップレベルの `skills/` ツールが全エージェントへ同じ実体を
配っている。スキルの一覧・配布先・追加方法は [skills/README.md](../skills/README.md) を、
切り出した理由と却下案は ADR
[DOC-2608272128](../docs/adr/DOC-2608272128_skills-multi-agent-distribution.md) を参照。

### 3.4 statusLine — Claude 利用枠スナップショット

`ocw-meter snapshot-quota`（`bin/README.md` §3.3 参照）を `statusLine` コマンドとして配線し、
Claude Code のステータスバーにモデル名・週間枠（バー・リセット日時・残り時間）/ コンテキスト使用率を表示する。
5時間枠は Claude Code が報告してきたときだけ表示する。
詳細設計は `docs/planning/DOC-2608021229-a_ai-llm-cost-observability_計画.md` 第5.6章・第8.5章、
`docs/adr/DOC-2608021229_llm-cost-observability-collection-method.md` §2.1・§8 を参照。

**表示内容**（例。実際は色が付く）:

```
opus5.5 · 7d ▰▰▰▰▰│▰▱▱▱ 62% · 日16:00 3d7h · ctx ◑ 50%
```

先頭の `opus5.5` はモデル名を短くしたもの（`claude-opus-5-5` → `opus5.5`、`deepseek-flash[1m]` →
`ds-flash`）。`claude-ds`（DeepSeek）のセッションでは、そのすぐ後ろにその会話で使った金額が出る
（例 `ds-flash $0.16`）。この金額は会話記録とサブエージェントの記録（`subagents/agent-*.jsonl`。
claude-ds はサブエージェントも DeepSeek で動く）のトークン数に `bin/prices/` の DeepSeek 価格表を
当てて出し直したもので、Claude Code の `/cost`（Anthropic の価格での見積もり）とは一致しない。
`claude-ds` のセッションでは、この金額の後ろに DeepSeek のウォレット残高も出る
（例 `ds-flash $0.16 · 残高 $12.34`）。残高は5分おきに裏の子プロセスが取り直し、
取得に失敗したときは前回の金額に `?` を付けて古い値と分かるようにする（キャッシュが無ければ出さない）。
バーは週間枠の使用率、`│` は週の経過位置（7日のうち何割過ぎたか）。続く `日16:00` は
リセットの曜日と時刻（ローカルタイム）、`3d7h` はリセットまでの残り。バーと数字は、使用率が
経過率を5pt超えると黄、15pt超えると赤、それ以内は緑（`NO_COLOR` で無色）。`resets_at` が無い・
過去・7日より先のときは、日時・残り・`│` を省く。5時間枠が報告されたときは
`5h ▰▰▱│▱▱ 37% · 04:10 1h40m` を先頭に足す（5マスのバー、1マスが1時間。リセット時刻はローカルタイムの
`HH:MM`、続けて残り。色は週間枠と同じペース判定）。`ctx` は使用率を `○◔◑◕●` の円アイコンで示し、
25%以下は緑、75%以下は黄、それより上は赤。

取得できない項目は表示しない（例: `claude-ds`（DeepSeek）セッションでは `rate_limits` が
一切来ないため `5h`/`7d` は出ず、`ds-flash $0.16 · 残高 $12.34 · ctx ...` のようにモデル名・金額・
残高・`ctx` だけになる。
会話記録が読めないときは金額だけを省く）。
`ctx` は `context_window.used_percentage` が生の値として取得できているときのみ表示する
（推定値からのフォールバック計算は記録用イベントにのみ使い、表示には使わない）。

**事前準備（必須）**: `ocw-meter` が PATH に無い環境では statusLine コマンド自体が
`command not found` になり、表示が壊れる。必ず先に `./deploy-all.sh --only bin`
（リポジトリルートから）を実行して `~/bin/ocw-meter` を配置し、`~/bin` が PATH に
入っていることを確認すること（`~/bin` の PATH 追加は `zsh/.zshrc` 依存。`bin/README.md` §5 参照）。

**観測は既存フローに一切割り込まない。** `snapshot-quota` は例外が起きても必ず表示文字列を
stdout に返し exit 0 する（statusLine が壊れて画面が崩れる事態を避けるための最優先事項）。
サンプリングは既定60秒に1回（`OCW_METER_QUOTA_INTERVAL` で変更可）に自制されており、
statusLine が描画のたびに呼ばれても書き込みが肥大しない。

**取得できない項目（実測に基づく既知の制約。詳細は DOC-2608021229 §2.1 参照）:**

- `claude-ds`（DeepSeek）セッションでは `rate_limits` が原理的に来ない
  （Claude.ai サブスクリプションの利用枠であり、DeepSeek API 経由のセッションには適用されない）。
  `five_hour_used_pct` 等は `null`、`completeness: "unknown"` として記録される（推測しない）
- 5時間枠に到達して待機した際の挙動は**未観測**（その状況が発生した際のログをまだ収集できていない）。
  `blocked` の検出は best-effort であり、`ocw-meter` は明示的な待機時間を計測しない
- `rate_limits.five_hour.resets_at` が過去時刻（stale値）を返すケースが実測されている
  （DOC-2608021229 §2.1: 8サンプル中3件）。stale と判定された場合は `window_id` を `null` にして
  `completeness: "partial"` で記録する（推測で新しい窓を開始しない）

**⚠️ 重大な注意 — `~/.claude/settings.json` の `hooks` 消失リスク（計画書17章 R3）:**

`~/.claude/settings.json` は **Herdr（`SessionStart` hook）と `claude/deploy.sh` の両方が書き込む
競合地帯**である。`claude/deploy.sh` は machine 設定（固定パスの実体。§4参照）が `hooks` を
含まない場合、Herdr が実行時に書き足した `hooks` ごと上書きしてしまう
（実機検証中に実際にこの事故が発生している — 詳細は DOC-2608021229 Appendix A 参照）。

> かつては machine.json が git 非追跡のワークツリー相対ファイルだったため、
> machine.json を持たないワークツリー（傘や孫など）から deploy するだけでもこの事故が
> 起きた（計画書 [DOC-2609121700](../docs/planning/DOC-2609121700_autopilot-permissions_計画.md)
> 背景3-B）。孫6でこの実体が固定パスへ移り、どのワークツリーから deploy しても同じ
> machine 設定を使うようになったため、**「別のワークツリーから deploy したら消えた」という
> 形のこの事故は起きなくなっている。** 残るのは、machine 設定自体が `hooks` を持っていない
> （そもそも設定していない）場合に Herdr の書き足しが上書きされるケースのみ。

**`statusLine` を配線した本設定を deploy する前に、必ず以下を確認・実施すること:**

1. `~/.claude/settings.json` の現在の `hooks` を確認する:
   ```bash
   python3 -c "import json; print(json.dumps(json.load(open('$HOME/.claude/settings.json')).get('hooks'), indent=2))"
   ```
2. `~/.claude/settings.machine.json`（固定パスへの symlink。§4参照）に、
   確認した `hooks`（通常は Herdr の `herdr-agent-state.sh`）を明記する（§4.3参照）
3. `./deploy-all.sh --only claude`（リポジトリルートから）を実行する。machine 設定は
   固定パスから直接読まれるため、単体の `claude/deploy.sh` でも反映されるが、
   `settings.json` のベース側の変更まで確実に拾いたい場合は `deploy-all.sh` を使うこと
4. deploy 後、再度 手順1 のコマンドを実行し、`hooks.SessionStart` が健在であることを確認する

**statusLine の無効化方法:**

`settings.machine.json`（固定パスの実体）に `"statusLine": null` は効かない（machine側の shallow merge は
`null` も値として上書きしてしまうだけで、キー自体を消せない）。無効化したい場合は
`~/.claude/settings.json` の `statusLine` キーを deploy 後に手動で削除する
（**次回 `./deploy-all.sh` 実行時に `claude/settings.json` の内容で再度上書きされる**ので、
恒久的に無効化したい場合はリポジトリ側の `claude/settings.json` から `statusLine` を削除すること）。

### 3.5 git-guard フック — 保護ブランチへの `gh pr merge` と `git push` を見る最小ガード

`~/.claude/hooks/git-guard.sh`（`claude/hooks/git-guard.sh` から symlink される
PreToolUse フック）が担保するのは次の2つだけである。

> 1. `gh pr merge` のマージ先（base）が `main` / `master` なら **deny**。ただし、リモートの base 上の
>    `.claude/pr-review.yml` に `default_branch_merge: auto` の宣言（リポごとの opt-in）があれば通す。
>    宣言が無い・確認に失敗したときは deny のまま。
> 2. 宛先が `main` / `master` と確定できる `git push` は、Claude では **ask**、Grok では **deny**。

Grok も `~/.claude/settings.json` のこのフックを実行するので、Grok のシェル実行
（`tool_name` が `run_terminal_command`）も同じように判定する。ただし Grok の対話では、
信頼していないフォルダだと自分のフックも動かない（[grok/README.md](../grok/README.md)）。

承認・CI green・人間の「待て」の確認はフックに持ち込まず、スキル（`pr-review-loop`）の責務である。
宣言の設計は ADR [DOC-2611261545](../docs/adr/DOC-2611261545_default-branch-merge-opt-in.md)、push の判定と
`permissions.ask` を無くした理由は ADR [DOC-2612140118](../docs/adr/DOC-2612140118_permission-rules-to-hooks.md)。

**それ以外は何も言わない。判定できない入力も何も言わない**（`ask` に倒さない）。
設計の根拠・破棄した初版の設計・受け入れた残余リスクは ADR
[DOC-2609121719](../docs/adr/DOC-2609121719_git-operation-permission-policy.md)
を参照。

**判定表:**

| 対象コマンド | 判定 |
|---|---|
| `gh pr merge`（PR 番号 / URL / 省略＝現ブランチ）で base が `main`/`master`、宣言なし（404・キー無し・値が `auto` 以外）または確認の失敗 | **deny** |
| `git push` の宛先（refspec の右側・削除を含む）が `main`/`master` | Claude は **ask**、Grok は **deny** |
| `git push`（refspec 無し / `HEAD`）で、今のブランチの push 先が `main`/`master` | 同上 |
| `gh pr merge` が1つで、base が `main`/`master` でない（か宣言あり）かつ、ほかが傘のマージの手順の形 | **allow** |
| 上記以外のすべて（作業ブランチへの push、解決できない base、読めない宛先、`rm` を連結した `gh pr merge` …） | **何も言わない** |

「傘のマージの手順の形」は、`cd`、`gh pr view` / `list` / `checks`、`git fetch` / `merge --ff-only` /
`log` / `status` / `diff`、表示だけのコマンドで、ファイルへのリダイレクトが無いもの。コマンドの文字列に `$(`・
バッククォート・`${`・`$'`・`<(`・`>(`・`<<`・`((`・`#` があれば、引用符の中でも `allow` にしない。
`allow` はコマンド全体に効き、auto mode の分類器も飛ばすため（ADR DOC-2612140118 §2.3）。

`-R` / `--repo` は `gh pr view` 側へ引き継ぐ（別リポジトリの PR を手元のブランチ
構成で判定しないため）。宣言は `gh pr view` が返す PR の URL のリポから `gh api` で読む
（`ref=<base>`。作業ツリーや PR の head は見ない）。`gh` の待ち時間は base の解決 12 秒 +
宣言の読み取り 8 秒で、フックの `timeout` は 25 秒。`--repo` は `gh pr` の inherited flag なので、`gh` の直後
（`gh -R o/r pr merge 7`）と `pr merge` の後ろ（`gh pr merge 7 -R o/r`）の両方を見る。

拾う `gh` / `git` は**コマンド位置にあるものだけ**（区切りや `do` / `then` の直後。環境変数の代入や
`timeout` などは飛ばす）。引用符をまたぐ行は1つにまとめ、ヒアドキュメントの本文と行コメントは落とすので、
コミットメッセージに `git push origin master` と書いただけでは止まらない（ADR DOC-2612140118 §2.4）。
refspec 無しの push は、同じコマンドの手前に `cd` や `git checkout` があると判定しない。

`chmod +x` と一時ディレクトリの `rm -r` は、`permissions.allow` の狭いグロブ（`Bash(chmod +x *)` /
`Bash(rm -r* /tmp/tmp.*)` / `Bash(rm -r* /tmp/claude-*)`）で通す。

**無効化したいとき:**

machine 設定（`settings.machine.json`）の `hooks` は配布物の `hooks` にイベントごとに**連結**されるので（§4.3）、
machine 設定からは無効化できない（`"PreToolUse": []` を書いても配布物のエントリは残る）。
無効化したい場合は、リポジトリ側の `claude/settings.json` から `hooks.PreToolUse` の該当エントリを削除する。

無効化すると、**AI が `main`/`master` への PR をマージすること・push することを機械的に止める手段が
無くなる**（`permissions.ask` は配らないため保険が無い）。
線引きの一次的な担保はルート `AGENTS.md` の最重要ルールであり、フックはその機械的な
裏打ちにすぎないが、無人運転中はその裏打ちが唯一の歯止めになることに注意すること。

### 3.6 compact-reminder フック — 実装の孫に自己 compact の判断を思い出させる

`~/.claude/hooks/compact-reminder.sh`（`claude/hooks/compact-reminder.sh` から symlink される
PostToolUse フック）は、**`OCW_ROLE=implementer` のペインでだけ**、文脈が 150,000 トークン（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を
超えたら「区切りなら `ocw self-compact` を判断すること」と `additionalContext` で差し込む。
**compact そのものは打たない。** それ以外の役割（司令官・レビュワー・未設定）には何も言わない。

- 文脈は transcript の末尾 1 MiB だけを読んで測る（全体は読まない）
- **区切りのツール呼び出し**（Bash の `git commit` / `git push` / `gh pr create` / `herdr agent prompt`、
  `SendMessage`）で閾値超えなら、50,000 の間引きとは別枠で差し込む。文面は「次のターンの冒頭で、compact するか
  見送るかを1行書くこと」。同じ区切りで繰り返さないよう、コミット系（commit / push / PR 作成）と依頼系（`herdr agent prompt` / `SendMessage`）に分け、種類ごとに直前から 5 分は出さない。承認後の報告は文面で見送ってよいと伝える
- 区切りでない呼び出しの間引き: 超えた最初の 1 回と、その後は前回の差し込みから 50,000 増えるごと。閾値以下に戻ると
  （compact した）状態を消す。状態は `${XDG_STATE_HOME:-~/.local/state}/dotfiles/compact-reminder/<session_id>`
- 判定できない入力（python3 無し・transcript が読めない・壊れた JSON）は何も言わず、エージェントを止めない
- テストは `tests/compact_reminder_test.sh`。**実機で `additionalContext` が孫の文脈に届くかは未検証**
  （デプロイ後に確認する。閾値 150,000 の根拠は ADR [DOC-2611032102](../docs/adr/DOC-2611032102_self-compact-rules-revision.md)。ADR [DOC-2610142359](../docs/adr/DOC-2610142359_implementer-compact-reminder-hook.md) §4）

無効化するには、リポジトリ側の `claude/settings.json` から `hooks.PostToolUse` の該当エントリを削除する
（machine 設定の `hooks` は連結されるので、machine 設定からは無効化できない。§3.5・§4.3）。

### 3.7 secret-guard フック — 秘密ファイルの読み書きを止める

`~/.claude/hooks/secret-guard.sh`（PreToolUse フック）は、次のファイルを読み書きする呼び出しに **deny** を返す
（Claude・Grok 共通）。以前 `permissions.deny` で配っていた範囲と同じで、ルールをフックに移した理由は
ADR [DOC-2612140118](../docs/adr/DOC-2612140118_permission-rules-to-hooks.md) §5。

- 作業ディレクトリと、会話を始めたディレクトリの直下: `.env`・`.env.*`・`secrets/` 配下・`config/master.key`・`config/credentials*.yml.enc`
- ホーム: `~/.ssh/`・`~/.aws/`・`~/.config/deepseek/`・`~/.config/opencode/`・`~/.config/gh/` の配下、
  `~/.git-credentials`・`~/.netrc`

| 呼び出し | 判定 |
|---|---|
| ファイルツール（読み取り・編集・検索・削除）に渡したパスが対象 | **deny** |
| シェルで中身を読み書きするコマンド（`cat`・`grep`・`sed`・`cp`・`tee` など）の引数やリダイレクトの相手が対象 | **deny** |
| 文字列として出るだけ（`echo .env >> .gitignore`、コミットメッセージ、検索語） | 何も言わない |
| 中身を出さない操作（`ls`・`ssh -i`・`test -f`・`git check-ignore`・`source`） | 何も言わない |
| 触るファイルが分からない（変数で渡す、`grep -r x .`、`python -c`、`cd` のあとの相対パス） | 何も言わない |

`..` をたたんだパスと symlink を解決したパスの両方で比べる。コマンドの字句解析は `git-guard.sh` と共有の
`claude/hooks/shell_lex.py`（symlink せず、フックが実体の隣から読む）。テストは `tests/secret_guard_test.sh`。

`deny` ルールより確実さは落ちる（フックが失敗したとき、python3 が無いとき、Grok で信頼していないフォルダを
開いたときは効かない）。見落とす形は ADR DOC-2612140118 §5.4。

## 4. Customization — マシン固有設定の追加

`settings.json` にはマシン固有の設定（`permissions.allow`、`additionalDirectories`、`hooks`）が含まれていません。

**Claude Code はユーザーレベルの `~/.claude/settings.local.json` を読み取りません。**
（`--setting-sources` の `local` はプロジェクトレベルの `.claude/settings.local.json` を指します。）

代わりに `settings.machine.json` を使います。実体は
`${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/settings.machine.json`
という**世代を経由しない固定パス**（`current` や `generations/` と同じ階層）にあり、
`~/.claude/settings.machine.json` はそこへの symlink です。deploy.sh がこれをベース設定と
マージして `~/.claude/settings.json` を生成します。

**settings.json のベース設定や CLAUDE.md と違い、machine 設定は世代を経由しない実パスから
直接読まれる。** そのため、`~/.claude/settings.machine.json`（またはその実体）を編集した後は、
単体の `claude/deploy.sh`（`current` さえあれば動く）でも `./deploy-all.sh` でも、
どちらでも変更が反映される。

### 4.1 初回セットアップ

初回 deploy 時に固定パスの実体が無ければ、deploy が自動的に空の `{}` を作成します。
最初から内容を入れておきたい場合は、deploy 前に手動で固定パスへ作成してください:

```bash
mkdir -p "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles"
vim "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/settings.machine.json"
```

`settings.machine.json.example` は**内容を確認するための参照用サンプルであり、
丸ごとコピーしてはいけません。** 中身は `"allow": ["Bash", "Read", "Edit", "WebFetch", ...]`
という無条件の全許可と、存在しないパス（`/path/to/your/hook.sh`）を指す壊れた
`SessionStart` フックです。この傘（計画書 [DOC-2609121700](../docs/planning/DOC-2609121700_autopilot-permissions_計画.md)
背景3-I）が締め直した権限をこれで上書きすると、孫1のガードフックが `allow` を返しても
無条件 `Bash` の `allow` が並び立ってしまい、権限ポリシーが実質的に無効化されます。
固定パスはワークツリーをまたいで共有され `uninstall.sh` でも消えないため、一度ここに
全許可が入ると以前より気づきにくく消えにくくなります。実際に必要な項目（自分の
`additionalDirectories` や Herdr の `hooks.SessionStart` など）だけを、パスを自分の
環境に合わせて書き換えたうえで手作業でコピーしてください。

内容を書いたら、デプロイを実行します（ベース + machine をマージして
`~/.claude/settings.json` を生成）:

```bash
cd ~/.dotfiles
./deploy-all.sh --only claude
```

すでに `~/.claude/settings.machine.json` が symlink として存在する場合は、それを直接
編集して構いません（固定パスの実体を編集するのと同じことです）:

```bash
vim ~/.claude/settings.machine.json
cd ~/.dotfiles && ./deploy-all.sh --only claude
```

固定パスの実体は `.gitignore` で除外されている旧パス（`claude/settings.machine.json`）とは
別物で、そもそもリポジトリの外（`$XDG_DATA_HOME` 配下）にあるため commit されません。
旧パスにファイルが残っている場合は、次の deploy で自動的に固定パスへ移行されます
（§7「移行手順 — settings.machine.json の固定パス化」参照）。

### 4.2 `permissions.allow` の追加

```json
{
  "permissions": {
    "allow": [
      "Bash",
      "Read",
      "Edit",
      "WebFetch",
      "Read(//home/manemone/projects/my-project/**)",
      "Bash(git checkout *)",
      "Bash(git fetch *)",
      "Bash(git branch *)"
    ]
  }
}
```

マージの仕組み:
- `settings.json`（ベース）の上に `settings.machine.json` を shallow merge
- `permissions` 内のリストキー（`allow`, `deny`, `ask`）は**結合**（重複除去、machine 側の項目が末尾に追加）。
  ただし配布物は `ask` / `deny` を持たない。**machine 設定に1件でも足すと、そのマシンの Grok に確認が戻る**
  （ADR DOC-2612140118。空のリスト `[]` は影響しない）
- `autoMode` 内のリストキー（`allow`, `soft_deny`, `hard_deny`, `environment`）も**結合**（重複除去、machine 側の項目が末尾に追加）。machine 側からは、配布物の許可の文や先頭の `"$defaults"` を取り除けない（生成物 `~/.claude/settings.json` を直接編集して消しても、次の deploy で配布物の内容に戻る。恒久的に外すには、配布物 `claude/settings.json` 側を変える）
- `hooks` はイベント名ごとに**結合**（JSON として等しいエントリは重複除去、machine 側のエントリが末尾に追加。§4.3）。machine 側からは配布物のフックを取り除けない（配布物が持つイベントに `null` などの配列でない値を書いても、`hooks` 自体を `null` にしても無視される）
- それ以外のキーは machine 側の値で上書き

> **⚠️ ここで足した `allow` は、後で `settings.machine.json` から行を削除しても取り消せない。**
> `~/.claude/settings.json` の生成物側に一度入った `allow` は deploy 越しに保全され続ける
> （§3.2.1「保全は一方通行」参照）。取り消すには `~/.claude/settings.json` を直接編集する
> （または `/permissions` から削除する）必要がある。

### 4.3 `hooks` の追加

セッション開始時のフックを追加する例:

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "bash '/path/to/your/hook.sh' session",
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

machine 設定の `hooks` は、配布物の `hooks` に**イベント名ごとに連結**される（machine 側のエントリが配布物の後ろに
足される）。JSON として等しいエントリは重複させない。そのため machine 側に `PreToolUse` を書いても、配布物の
`git-guard.sh`（§3.5）の登録は消えない。キーの順だけが違うエントリは等しいとみなすが、`timeout` などの値が1つでも
違えば別のエントリとして両方が登録される（同じスクリプトが2回走る）ので、配布物と同じフックを machine 側へ
書き写さないこと（issue #117 の修正前の暫定対処として写しを持っているマシンは、写しを消してよい）。

逆に、machine 設定から配布物のフックを外す手段は無い。外したい用途は今のところ無いので仕組みを作っていない。
必要になったら、無効化するエントリの一覧のような別の仕組みで扱う（ADR
[DOC-2612102046](../docs/adr/DOC-2612102046_machine-hooks-concat.md)）。

> **注意**: Herdr の `herdr-agent-state.sh` hook が必要な場合は、これを含めてください。

### 4.4 `model` / `theme` の上書き

```json
{
  "model": "sonnet",
  "theme": "light"
}
```

### 4.5 `additionalDirectories` の追加

```json
{
  "permissions": {
    "additionalDirectories": [
      "/home/manemone/projects/my-other-project/config"
    ]
  }
}
```

### 4.6 `defaultMode` の上書き

```json
{
  "permissions": {
    "defaultMode": "acceptEdits"
  }
}
```

### 4.7 設定の反映確認

`settings.machine.json`（固定パスの実体、または `~/.claude/settings.machine.json` symlink
経由）を編集した後は、再デプロイで反映されます。固定パスは世代を経由せず直接読まれるため、
単体の `claude/deploy.sh`（`current` が既にある環境）でも `./deploy-all.sh` でも構いません:

```bash
cd ~/.dotfiles
./deploy-all.sh --only claude
```

Claude Code は起動時に設定を読み込むため、設定変更後は Claude Code を再起動してください。

**例外: `permissions.allow` の削除は反映されない。** `settings.machine.json` から
`allow` の行を削除して再デプロイしても、生成物側に既に入っている `allow` は消えない
（§3.2.1「保全は一方通行」参照）。反映されるのは `allow` の**追加**と、`allow` 以外の
キーの変更・削除だけである。

### 4.8 CLAUDE.md の編集

既定（世代モード）では、`~/.claude/CLAUDE.md` は配布実体（世代ディレクトリ）内のコピーへの
symlink であり、**リポジトリの作業ツリーを直接指してはいない**（旧方式（作業ツリー直リンク）
とは異なる点に注意）。

- `~/.claude/CLAUDE.md` を直接編集すると即座に反映されるが、リポジトリ側には反映されず、
  次回 `./deploy-all.sh` 実行時に上書きされる
- リポジトリ側の `claude/CLAUDE.md` を編集しても、`./deploy-all.sh` を再実行するまで
  `~/.claude/CLAUDE.md` には反映されない。**単体の `claude/deploy.sh` を実行しても
  反映されない**（配布実体経由でしか読まないため。新しい世代を作るのは `deploy-all.sh` だけ）
- 編集のたびに即時反映させたい場合は dev モード（`./deploy-all.sh --dev`）を使う。この場合
  `current` が作業ツリーそのものを指すため、リポジトリ側の編集がそのまま
  `~/.claude/CLAUDE.md` に反映される（世代方式の詳細はルート `AGENTS.md`
  「デプロイの仕組み」・ADR DOC-2608040229 を参照）

```bash
# 恒久的に変更する場合（世代モード）
vim ~/.dotfiles/claude/CLAUDE.md
cd ~/.dotfiles && ./deploy-all.sh --only claude

# 試行錯誤したい場合（dev モード）
./deploy-all.sh --dev
vim ~/.dotfiles/claude/CLAUDE.md   # 即座に ~/.claude/CLAUDE.md に反映される
```

**人格のパーソナライズ（`CLAUDE.machine.md`）はこの§4.8とは別の経路で編集する。** `CLAUDE.md`
本体は「傘ブランチへの引き継ぎ判断」のようなリポジトリ側の恒久的な指示を扱い、
パーソナライズは§4.9 の固定パス実体を直接編集する（deploy 不要）。両者を混同しないこと。

### 4.9 CLAUDE.machine.md（人格のパーソナライズ）の編集

`~/.claude/CLAUDE.machine.md` は `settings.machine.json` と同じ**世代を経由しない固定パス**
（`${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/CLAUDE.machine.md`）への symlink である
（ADR [DOC-2609162327](../docs/adr/DOC-2609162327_claude-md-machine-local-tone.md)）。
`CLAUDE.md` 本体・`settings.json` のベース設定と違い、**世代を経由せず固定パスから直接
読まれるため、deploy を挟まず直接編集するだけで次のセッションから反映される**:

```bash
vim ~/.claude/CLAUDE.machine.md
```

空であればパーソナライズの指定は無し（通常どおりの人格・口調で応答する）がデフォルト。
`claude/CLAUDE.md` のベース文言（`@~/.claude/CLAUDE.machine.md`）は「定義元を指す」
import であり、`CLAUDE.machine.md` の内容をベース側へ連結・上書きすることはない。

### 4.10 Figma プラグイン（`figma@synced`）をユーザー全体で止め、リポごとに有効にする

claude.ai から同期された Figma プラグインは、何も書かなければ有効で、スキル一覧に14個分
（約2.5k トークン）が毎回載る。Figma を使わないリポでは要らないので、ユーザー全体では止め、
Figma を使うリポでだけ有効にできる。`enabledPlugins` の user / project / local の上書きが
同期プラグインにも効くことは実測済み（検証の方法と結果は
[DOC-2610150527](../docs/reference/DOC-2610150527_Figmaプラグインの有効範囲の検証.md)）。

**ユーザー全体で止める（このマシンだけ。人間が行う）。** 配布物 `claude/settings.json` には入れず、
`settings.machine.json` に書く:

```json
{
  "enabledPlugins": {
    "figma@synced": false
  }
}
```

```bash
vim ~/.claude/settings.machine.json
cd ~/.dotfiles && ./deploy-all.sh --only claude
```

deploy が `~/.claude/settings.json` を作り直して初めて反映される。ベース設定に `enabledPlugins` が
無いので、machine 設定の値がそのまま入る（ベース側に同じキーが将来できても、machine 側の
キーが足されるだけで他のプラグインは消えない）。

**Figma を使うリポで有効にする。** そのリポの `.claude/settings.json`（コミットする）に書く:

```json
{
  "enabledPlugins": {
    "figma@synced": true
  }
}
```

既存のキーは壊さず、`enabledPlugins` だけを足す。`.claude/settings.local.json` でも効くが、
作業ツリーごとのファイルで `ocw` が作る新しいワークツリーに引き継がれないため、リポ側は
`.claude/settings.json` に書く。

**順序。** 実機で止めるのは、Figma を使う全リポの有効化がそれぞれの既定ブランチに
マージされてから。先に止めると、その間に Figma を使うリポでスキルが読まれなくなる。

## 5. Troubleshooting

### `~/.claude/settings.json` の変更を反映したい

Claude Code は起動時に設定を読み込みます。

- **マシン固有の設定を追加・変更する** → `~/.claude/settings.machine.json`（固定パスへの
  symlink）を編集して再デプロイ:
  ```bash
  cd ~/.dotfiles && ./deploy-all.sh --only claude
  ```
- **`~/.claude/settings.json` を何らかの理由で直接編集した** → Claude Code を再起動。
  ただし次回 `./deploy-all.sh` 実行時に上書きされるため、恒久的な変更は `settings.machine.json` に転記してください。

### `settings.machine.json` の変更が反映されない

`settings.machine.json` は世代を経由しない固定パスから直接読まれるため、単体の
`claude/deploy.sh` でも `./deploy-all.sh` でも編集内容は拾われます。それでも反映されない
場合は、症状に応じて次を確認してください:

```bash
cd ~/.dotfiles && ./deploy-all.sh --only claude
```

- 固定パスとソースツリー（`claude/settings.machine.json`。旧パス）の**両方**にファイルが
  あり、内容が異なる場合は deploy がエラーで停止します（§7参照）。deploy のログに
  `Both ... exist with DIFFERENT content` が出ていないか確認してください
- 編集した先が `~/.claude/settings.machine.json` の symlink 先（固定パス）と一致しているか
  `readlink ~/.claude/settings.machine.json` で確認してください

**`permissions.allow` の行を削除した場合はこれに当てはまらない。** 削除は再デプロイしても
反映されない（§3.2.1「保全は一方通行」参照）。`allow` を取り消したいときは
`~/.claude/settings.json` を直接編集すること。

### デプロイで既存設定が消えた

deploy.sh は既存の `~/.claude/settings.json` を `.backup` 付きで退避します。
退避されたファイルから設定を確認し、`settings.machine.json` に転記してください:

```bash
# バックアップを確認
ls -la ~/.claude/settings.json.backup*

# バックアップから復元（必要に応じて）
cp ~/.claude/settings.json.backup ~/.claude/settings.json
```

**このバックアップから `permissions.allow` を丸ごと復元すると、消したかったはずの
`allow` エントリも一緒に恒久化される。** バックアップは「消えた設定を探す」ためだけに使い、
`allow` は必要な項目だけを `~/.claude/settings.json` へ個別に転記すること。

### `python3` がないと言われる

`settings.machine.json` を使わない場合は必須ではありませんが、無いと**学習した
`permissions.allow` の保全（§3.2.1）もスキップされます**（deploy 自体は失敗せず、
警告を出してベース設定のみで生成します）。`settings.machine.json` によるマージ・
allow の保全のどちらかでも使いたい場合は python3 をインストールしてください:

```bash
mise use python@latest
# または
sudo apt install python3
```

### `settings.machine.json` が JSON として invalid

```bash
python3 -m json.tool ~/.claude/settings.machine.json
```

エラーが出たら JSON の構文を修正してください。

### symlink が壊れている

```bash
cd ~/.dotfiles

# 確認
ls -la ~/.claude/CLAUDE.md
./deploy-all.sh --status   # current の向き先・リンク切れの有無も確認できる

# 修復
./deploy-all.sh --only claude
```

### `CLAUDE.machine.md` を編集しても人格のパーソナライズが変わらない

```bash
readlink ~/.claude/CLAUDE.machine.md   # 固定パスを指しているか確認
cat ~/.claude/CLAUDE.machine.md        # 編集内容が実体に届いているか確認
```

**Claude Code を再起動すること。** `CLAUDE.md`（グローバル指示）はセッション開始時に
読み込まれるため、編集後に新しいセッションを開始しないと反映されない。

`@~/.claude/CLAUDE.machine.md` という import 記法自体が実際に解決されるかどうかは、
本変更を取り込んだ時点では実機で確認できていない（ADR
[DOC-2609162327](../docs/adr/DOC-2609162327_claude-md-machine-local-tone.md) §4「未検証事項」
参照）。単に `~/.claude/CLAUDE.md` の内容を見ても import が解決されたかは分からないため、
Claude Code のセッション内で `/memory` を実行し、`CLAUDE.machine.md` が読み込まれた
メモリファイルとして列挙されているかを確認する。再起動してもパーソナライズが一切変わらず、
`/memory` にも `CLAUDE.machine.md` が現れない場合は、解決されていないとみなし、
ADR に追記のうえ設計（import 記法）を見直すこと。

## 6. 移行手順 — この変更（allow 保全）を取り込んだ後、次の deploy 前に人間が行うこと

孫2（学習した allow の deploy 越し保全。計画書
[DOC-2609121700](../docs/planning/DOC-2609121700_autopilot-permissions_計画.md)
設計3）と、孫1（git-guard フック。ADR
[DOC-2609121719](../docs/adr/DOC-2609121719_git-operation-permission-policy.md)）が
両方マージされたあと、実際に deploy する前に**必ず**次を行うこと。
`settings.machine.json` は git 非追跡のマシン固有ファイルなので、
AI はこのファイルを編集しない（PR の diff に乗らない変更を人間が知らないうちに
受け取ることになるため）。**この節はその手順を文書化するだけで、AI 自身は実行しない。**

1. **`settings.machine.json`（`~/.claude/settings.machine.json` の symlink先。固定パスの
   実体）の `permissions.deny` から `"Bash(git merge *)"` と `"Bash(git merge --*)"` の
   2行を削除する。** この2行を消さないと、新しい git-guard フックが `allow` を返しても
   `deny` が勝つため（優先順位は `deny > ask > allow`）、`git merge` が
   保護ブランチ以外でも一切実行できないままになる（計画書 背景3-B参照）
2. 現在 `~/.claude/settings.json` に**手で**入っている `"Bash(git merge *)"`
   （`permissions.ask`）は、この孫2の保全対象（`allow` のみ）に含まれないため
   **何もしなくても次の deploy で自然に消える**。これは意図した挙動であり
   （背景3-Aで指摘された「手で足された `ask` が永久に固定化する」状態を
   壊すのが目的）、復元する必要はない

上記1を行わずに deploy すると、`git merge` が保護ブランチ以外でも
`deny` によって完全に不能になる（時限爆弾。背景3-B参照）。

> 背景3-Bにはもう一つの側面（「machine.json を持たないワークツリーから deploy すると
> machine.json ごと消える」）があったが、これは孫6（§7参照）で実体を固定パス化した
> ことで解消済み。ワークツリーを選んで deploy する必要はもう無い。

## 7. 移行手順 — settings.machine.json の固定パス化（孫6）

孫6（計画書 [DOC-2609121700](../docs/planning/DOC-2609121700_autopilot-permissions_計画.md)
設計6）で、`settings.machine.json` の実体は git 非追跡のソースツリー相対パス
（`claude/settings.machine.json`）から、`${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/settings.machine.json`
という世代を経由しない固定パスへ移った。

- **旧パスにファイルがあり、固定パスに何も無い場合**: `claude/deploy.sh` が deploy 時に
  自動的に移行する（`mv` して、何をどこへ移したかログに出す）。人間が事前に何かする
  必要はない
- **旧パスと固定パスの両方にファイルがあり、内容が同じ場合**: deploy は警告を出すだけで
  続行する。旧パスのファイルは以後読まれないので、削除して構わない
- **旧パスと固定パスの両方にファイルがあり、内容が異なる場合**: **deploy はどちらを
  採用するか自動で決めず、エラーで停止する。** 該当するワークツリーの
  `claude/settings.machine.json`（旧パス）を、固定パスの内容を見比べたうえで
  手動で削除するかマージしてから再デプロイすること
- 移行後は `~/.claude/settings.machine.json` が固定パスへの symlink になる。以後の編集は
  この symlink（または固定パス自体）に対して行う
- `uninstall.sh` はこの symlink だけを撤去し、固定パスの実体には触れない
  （人間のマシン設定であり、この repo の配布物ではないため）
