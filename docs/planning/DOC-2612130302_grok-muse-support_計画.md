# 計画書: Grok CLI と Muse Code の使用量を ocw-meter で記録し、設定を dotfiles で扱う

傘ブランチ: `grok-muse-support`
ターゲット: `master`

## 概要

Grok CLI（`grok`）と Muse Code（`muse`）を Claude Code / Codex と並べて使うための残りを埋める傘である。

1. **`ocw-meter` が Grok と Muse のトークン使用量と利用枠を記録する（孫1）。** どちらも定額の枠で使っているので、
   Codex と同じく金額でなくトークンと枠の使用率を残す
2. **`report` と `dash` で Grok と Muse の利用枠を見られるようにする（孫2）**
3. **Grok と Muse の既定の設定とマシン固有の設定を dotfiles で扱う（孫3）**

> 本計画書は、相談の会話から渡された引き継ぎブリーフ（一時ファイル。転記後に削除済み）を material として司令官が
> 起草した。必要な内容は転記済みで、以降はこの計画書が正典である。

## 孫ブランチ進捗

| 孫 | ブランチ | 内容 | 状況 |
|---|---|---|---|
| 1 | `gm-01-ingest` | Grok と Muse の会話の使用量を `ingest` で `usage.message` に取り込み、利用枠を裏で取得して `quota.sample` に書く。Claude・Codex の枠の集計には混ぜない | ✅ PR #271 マージ済 |
| 2 | `gm-02-display` | `report --quota-progress --provider` と `dash` に Grok と Muse の利用枠を出す（記録が無いマシンでは今と同じ見た目） | ✅ PR #272 マージ済 |
| 3 | `gm-03-settings` | Grok と Muse の既定の設定とマシン固有の設定を配る仕組み（`grok/` の拡張と `muse/` の新設）と ADR | ✅ PR #270 マージ済 |

依存:

- 孫2 は孫1 のマージ後に spawn する（孫1 が書くイベントを読む。どちらも `bin/ocw-meter` と
  `bin/tests/test_ocw_meter.py` を触る）
- 孫3 は依存なし。孫1 と同時に spawn する

分け方の理由: 孫1 は「二重に数えない」、孫2 は「画面の配分」とレビューの観点が違い、Codex のとき
（計画書 DOC-2611160715）もこの2本で通った。Grok と Muse を別の孫にはしない（同じ箇所を触るため）。

触るファイルの分担（孫1 と孫3 が並行するため）:

- 孫1: `bin/`・`docs/reference/` のイベントスキーマ・新しい ADR。加えて ADR DOC-2612040101 の §3 と `grok/README.md` §4 の
  「`ocw-meter` は記録しない」という記述**だけ**
- 孫3: `grok/`・`muse/`・`shared/`・`tests/`・ルートの `README.md` と `AGENTS.md`・新しい ADR・ADR DOC-2612040101 の
  ステータスと §2.3。上の2か所の記述は触らない（近い行で衝突したら、後からマージする側が rebase で解消する）

## ワークスペースラベル

接頭辞は `ocw label-prefix`（dotfiles では `dotfiles`）。

- 傘: `dotfiles :: Grok と Muse の対応`
- 孫1: `dotfiles :: Grok と Muse の対応 孫1 使用量の取り込み`
- 孫2: `dotfiles :: Grok と Muse の対応 孫2 report と dash`
- 孫3: `dotfiles :: Grok と Muse の対応 孫3 設定の配布`

## 背景1: 問題意識（要約）

持ち主は Claude Code・Codex に加えて Grok と Muse も使っているが、`ocw-meter` にはその使用量が残らない。また、
Grok と Muse の設定は各マシンで手で作っていて、dotfiles から配れない。

## 背景2: 人間が確定させた決定事項（覆さないこと）

- `ocw-meter` で Grok と Muse の両方を記録する。対象はトークン・利用枠・`report` / `dash` の表示
- Grok と Muse の既定の設定とマシン固有の設定を dotfiles で扱う。これは ADR DOC-2612040101 の §2.3（Grok の表示の
  設定は配らない）と §3（`ocw-meter` は対象外）の変更にあたる

相談の AI が提案し、人間が個別には答えていない点は、司令官が設計0・設計3 で決めた（定額の枠として扱う・従量課金の
使用額も記録する・枠は裏で間隔を空けて取る）。

既定に入れる項目は、司令官の仮決めを見せたうえで人間が 2026-12-13 に決めた（設計3 の表）:

- Grok の `permission_mode` は、今の値 `always-approve` を全マシンの既定にする
- Grok の既定のモデルは Auto にする。推論の強さは既定に入れない
- Grok の状態行と Muse のテーマ（`dracula`）は、司令官の案のとおり既定にする

## 背景3: 既存の仕組み（master `4316425` 時点）

- `ocw-meter` の取り込み元は、Claude Code の会話記録・statusLine・Codex の rollout。先例は ADR DOC-2611160723
  （取り込み・二重計上の排除・枠を provider ごとに分ける・`dash`）と計画書 DOC-2611160715
- `bin/ocw-meter` は約 9,700 行の単一ファイル（bash に Python を埋め込んだもの）。関係する箇所（行番号は目安）:
  - `SOURCE_ENUM`（714）、`QUOTA_PROVIDER_LABELS`（3536）、`quota_progress()`（3543）
  - `dash_layout()`（4174）、`_dash_codex_tiles()`（4160）、`auto_ingest_for_report()`（5089）、`--provider` の検査（5302）
  - Codex の取り込み（7076〜）、`is_codex_event()` / `is_claude_quota_sample()` / `is_quota_sample_of()`（7264〜）、
    `perform_ingest()`（7285〜）
  - `maybe_start_auto_ingest()`（9127）、切り離した子プロセスで外部の値を取る先例
    `maybe_start_statusline_balance_refresh()` / `cmd_refresh_balance()`（8401〜）
- **`is_claude_quota_sample()` は「Codex でないもの」を Claude とみなす。** 何もせずに Grok / Muse の `quota.sample` を
  書くと Claude の枠の集計に混ざる
- `grok/deploy.sh` は `CLAUDE.machine.md` を `${GROK_HOME:-~/.grok}/rules/` へ symlink するだけで、`config.toml` は扱わない。
  `muse/` は無い
- マシン固有の設定の先例は `settings.machine.json`（`shared/helpers.sh` の `dotfiles_machine_json_path()`。git の管理外の
  固定パスに置き、`claude/deploy.sh` の `merge_claude_settings` が既定とマージした実ファイルを生成する）

## 背景4: 実測（2026-12-13、Linux。会話本文は読まず、キーと数字だけを見た）

### 4.1 Grok の使用量（grok 2.0.15）

- 置き場: `~/.grok/agent-host/sessions/<ID>/usage.json`。`session`（合計）と `turns[]` を持つ。各ターンに `turnId`・
  `turnNumber`・`endedAt`・`inputTokens`・`outputTokens`・`cachedReadTokens`・`cacheCreationTokens`・`reasoningTokens`・
  `totalTokens`・`modelCalls`・`modelUsage{モデル: 同じ項目}`・`primaryModelId`
- 隣の `meta.json` に `workspacePaths[]`・`createdAtMs`
- `usage.json` のあった9セッションすべてで、`turns` の `totalTokens` の合計 = `session.totalTokens`。`turnId` は
  ファイル内で重複なし
- `totalTokens` = input + output。`inputTokens` は `cachedReadTokens` を含み、`outputTokens` は推論分を含むように見える
- 記録の単位は1ターン（複数のモデル呼び出しの合計）。Claude / Codex は1応答
- サブエージェントの分は親の `turns` に `turnId` が `usage:<サブのID>:…` の行で入り、確認した3つの子のディレクトリに
  `usage.json` は無い。`usage:<親の turnId>` の形の行もある（何の分かは未確認。対になる元のターンは 0 トークンで
  `modelUsage` が無い）
- `modelUsage` の無い 0 トークンの行がある（`failed:` で始まる行を含む）。`turnNumber` は重複しうるのでキーに使えない
- モデル名は `grok-4.7`・`composer-2.5` のほか、新しいセッションでは `default` としか出ない。`default` は画面に Auto と出る
  自動選択のモデルの ID で、実際にどのモデルが動いたかは分からない
- 付属文書（`~/.grok/docs/user-guide/17-sessions.md`）によると、セッション合計は resume・fork で引き継いだ履歴を含む。
  `costUsdTicks` の記載もあるが、実物の `usage.json` には無かった

### 4.2 Grok の利用枠

`grok usage --json` → `status`・`plan`・`period: "weekly"`・`usedPercent`（小数）・`resetsAt`・
`payAsYouGo{mode, usedCents}`・`partialFailure`。約3.5秒かかり、通信する。過去の値は取れない。

### 4.3 Muse の使用量（Muse Code 1.4.28）

- 置き場: `~/.local/share/muse/sessions/YYYY/MM/DD/<ID>/session.jsonl`。1行1イベント。使用量は
  `payload_type: runtime.session` の `payload.event`、時刻は `recorded_at`（マイクロ秒の epoch）
- **数える行は2種類**
  - `kind: goal_usage_attribution` の `record`: `usage_id`（確認した範囲で重複なし）・`usage_family`・
    `owner{owner_type, requester_kind, session_id, run_id}`・`quantity{input_tokens, output_tokens, cached_tokens,
    reasoning_tokens, main_llm_steps, reported, unit}`。`usage_family` が `provider` の行を数える。`tool` の行は
    `reported: false` で全部 0。`owner_type` は `main_root`（本体）・`reminder_child`（裏の reminder）・
    `native_child`（サブエージェント）
  - `kind: automated_review_completed`（操作の自動承認の審査）の `usage`: `cached_input_tokens`・
    `non_cached_input_tokens`・`input_tokens`・`output_tokens`・`reasoning_tokens`・`total_tokens` と、`review_id`・
    `model{model_id, provider_id, reasoning_effort}`。上の行には含まれない（1件ずつ照合済み）
- **数えない行**: `kind: model_completed` の `usage`。本体の `provider` 行と同じ数字（本体55件が全件一致、サブエージェントも
  件数と合計が一致）。ただしモデル名（`model`）と `cache_write_tokens` はこの行にしか無い
- モデル: 本体とサブエージェントは `muse-wonder-1.0`、審査は `muse-spark-1.3`。reminder のモデル名は未確認
- サブエージェントは別ファイル。本体は `<親>/subagent/<子のID>/session.jsonl`、子の審査は親と同じ階層の
  `<子のID>/session.jsonl`。親のファイルに子の行は無い
- 作業ディレクトリは親の `runtime.session.route_facts` の `payload.record.cwd`。子の本体のファイルには見当たらないので、
  置き場所から親をたどる。`session-index.db`（SQLite、内部形式）にも `workspace_root`・`model_id` がある
- `session.jsonl` は1会話で約6MB になり、会話本文を含む

### 4.4 Muse の利用枠

`muse usage --json` → `allowance{asOfMs, source, tier, weekly{resetsAtMs, usedPercent}, window{resetsAtMs, usedPercent}}`。
未使用のときは `allowance: null` と `reason: server_sent_no_usage`。`window` の長さは出力に無い。

`~/.local/bin/muse` は起動用の bash スクリプトで、実体のダウンロードと更新の確認（`MUSE_UPDATE_INTERVAL_SECONDS`、
既定 3600 秒）も行う。

### 4.5 Grok の設定

- `~/.grok/config.toml` は Grok 自身も書き換える（`/settings`・`[cli]` の導入元など）。このマシンにある項目は `[cli]`・
  `[cli.channels.unified]`・`[ui] permission_mode`・`[models] default / default_reasoning_effort`
- **`$GROK_HOME/managed_config.toml` を、`config.toml` より下の層の既定値として読む**（付属文書 `26-config-reference.md` の
  読み込み順）。`config.toml` に書いた値が勝つ。このマシンには無い。組織の管理画面から同期される場合もあると書かれている。
  `ui.status_line`・`ui.permission_mode`・`models.*` はこのファイルで指定できる
- 効いている値と出どころは `grok inspect --json` で見られる

### 4.6 Muse の設定

- `~/.config/muse/settings.json`（JSON）。このマシンにある項目は `schema_version`・`tui.theme`・
  `tui.foreign_context_notice_shown`・`contributor_mode_enabled`・`contributor_mode_disclosure_acknowledged`・`mcpServers`。
  既読や同意の記録が混ざる。隣の `trust.json`・`auth.json`・`approval-policy.json` は配らない
- 既定値の層は `muse config status` の `defaults` にあるが、`system_file`（`$HOME` の外）で、ユーザーの領域には見当たらない
- `muse skills list --source user` の出力で、**Muse が `~/.claude/skills` のスキルをすでに読んでいる**ことを確認した。
  実行ファイルには `~/.claude/CLAUDE.md` のパスも含まれる。実際に読むか、`@` の取り込み行を展開するかは未確認

### 4.7 未確認のまま残っていること

- Grok・Muse の fork / resume で使用量の行が別のファイルへ複製されるか（孫1 が確かめる）
- Grok の `default` の実際のモデル、Muse の reminder のモデル名、Muse の `window` の長さ（分からなければ分からないまま記録する）
- Muse が `~/.claude/CLAUDE.md` の内容と `CLAUDE.machine.md` を読むか（孫3 が確かめる）

## 関係するリポ

傘のリポ（dotfiles）のみ。

## 決定的な制約（孫は全部守ること）

- dotfiles の `AGENTS.md` の最重要ルール。`master` への反映は人間だけ。孫は承認されてもマージしない
- **認証情報（`auth.json` など）と会話の本文を、読まない・記録しない・コミットしない。** 取り込みは設計0 に挙げた項目だけを使う。
  Muse の `mcpServers` は認証情報を含みうるので、値を表示・記録・コミットしない
- Claude と Codex の既存の集計結果・表示を変えない（例外: リセット時刻のずれで分かれていた Codex の週をまとめる
  修正は、人間が 2026-12-13 に認めた）
- `grok usage` / `muse usage` の失敗・遅延で、`report`・`dash`・statusLine を止めない・待たせない
- CLI もデータの置き場も無いマシンでは、今とまったく同じに動く（エラーも警告も出さない）
- deploy スクリプトを実 `$HOME` に対して実行しない。`~/.grok`・`~/.config/muse`・`~/.local/state/ocw-meter` の実物を
  書き換えない。手での確認は `OCW_METER_HOME` や `HOME` を `mktemp -d` に向ける（読み取り元は実物を読み取り専用で指してよい）
- linter の抑制や設定の緩和をしない。`git stash` は使わない
- dotfiles は公開リポである。他のリポの名前・ホスト名・会話のタイトル・セッション ID・アカウントの ID・プラン名・使用量の実数を、
  計画書・PR・コミット・文書・テストデータに書かない。テストデータは形だけを写した合成値にする
- 人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない

## スコープ外

- Grok / Muse の価格表を作って定価換算すること
- 枠の「1% が何トークンか」の推定を Grok / Muse に広げること
- `report --month` / `--window` / `--pr` の枠の集計を Grok / Muse に広げること（混ざらないようにするまで）
- フォルダの信頼（Grok の `trusted_folders.toml`、Muse の `trust.json`）の配布
- Muse 向けのフックの配布

## 必須の検証ステップ（AGENTS.md「コミット前の必須ステップ」と DOC-2610150520。省略しない）

- `pre-commit run --files <変更したファイル>`
- `bin/` を変えたら `bin/tests/lint.sh` と `python3 -m unittest discover -s bin/tests -v`
- デプロイ関連を変えたら `tests/deploy_smoke.sh` と `./deploy-all.sh --dry-run`
- `docs/` の新規ファイルは `DOC-DOCID_PLACEHOLDER_<名前>.md` で作り、`./tools/doc-id/doc-id assign <path>` で採番して
  `./tools/doc-id/doc-id verify` を通す

テストは DOC-2610150520-a に従い、現実的な regression を防ぐものだけを足す。

## 設計0: 使用量の記録で固定する値（孫1・孫2 共通。変える必要が出たら司令官に知らせる）

| 項目 | Grok | Muse |
|---|---|---|
| `provider` | `xai` | `meta` |
| `source` / `plan_source` | `grok-cli` | `muse-cli` |
| 表示名 | Grok | Muse |
| 会話の置き場を変える環境変数 | `OCW_METER_GROK_SESSIONS_DIR` | `OCW_METER_MUSE_SESSIONS_DIR` |
| 既定の置き場 | `${GROK_HOME:-$HOME/.grok}/agent-host/sessions` | `${XDG_DATA_HOME:-$HOME/.local/share}/muse/sessions` |
| 枠を取るコマンドを変える環境変数 | `OCW_METER_GROK_BIN`（既定 `grok`） | `OCW_METER_MUSE_BIN`（既定 `muse`） |

1. **取り込みは既存の `ingest` の中で行う**（別のサブコマンドを作らない。ADR DOC-2611160723 §2.1 と同じ）。置き場が無ければ何もしない
2. **`usage.message` の写し方。** 4区分を Claude と同じ意味にする（`input_tokens` からキャッシュ読みを引く。キャッシュ書きが
   入力に含まれるかは実物で確かめ、含まれるならそれも引く。`reasoning_tokens` は内訳で合計に足さない）。
   `cost_basis: "subscription"`・`cost_estimate_usd: null`
   - Grok: 1ターン × 1モデル = 1イベント（`modelUsage` のモデルごと。0 トークンの行は書かない）。モデル名は出てきたまま
     記録し、`default` を推測で置き換えない。時刻は `endedAt`。サブエージェントの行は `is_sidechain` / `agent_id` に写す
   - Muse: `provider` の行と審査の行をそれぞれ1イベントにする。`model_completed` はモデル名と `cache_write_tokens` を
     補うためだけに使い、使用量としては数えない。`main_root` 以外と審査は `is_sidechain` にする。モデル名が分からない行は
     null のまま記録し、推測しない
3. **重複を数えない。** キーは何度取り込んでも同じになる形にする。fork / resume で同じ行が別のファイルへ複製されるなら、
   複製側を数えない（見分け方は孫1 が実物か付属文書で確かめ、ADR に書く）。Grok の `usage.json` は書き直される1つの JSON なので、
   行の追記を前提にしたカーソルをそのまま使えない点に注意する
4. **`run_id`・`role`・`repo` は、既存の `cwd` からの解決をそのまま使う**（Grok は `workspacePaths`、Muse は親の `route_facts`）
5. **利用枠は切り離した子プロセスで取る。** DeepSeek の残高の取得（`refresh-balance`）と同じ形の内部サブコマンド
   `refresh-cli-quota` を作る
   - 起動するのは `snapshot-quota`（statusLine）と `report` / `dash`（`--no-ingest` のときは起動しない）。どれも待たずに戻る。
     `report` / `dash` からも起動するのは、Claude Code を開かず Grok や Muse だけを使うときも枠を残すため
   - 間隔は `OCW_METER_CLI_QUOTA_INTERVAL`（既定 1800 秒）、止めるのは `OCW_METER_CLI_QUOTA=0`。状態ファイルとロックを
     `auto-ingest` とは別に持ち、失敗を取り込みの失敗の警告に数えない
   - 1回ごとに時間の上限を設け、標準入力を閉じ、リポの外のディレクトリで実行する。コマンドが無ければ何もしない
   - 片方が失敗しても、もう片方は記録する。値が無い（`allowance: null`、`partialFailure` など）ときは書かず、0% にしない
   - 実行で会話が作られる・更新が走るなどの副作用が無いか確かめ、避けられるなら避ける
   - **テストから本物の `grok` / `muse` を呼ばない。** 既存のテスト全体で無効にしておく
6. **`quota.sample` の写し方。** `weekly` は `seven_day_used_pct` / `seven_day_resets_at`（epoch 秒）。Muse の `window` は長さを
   確認できていないので `five_hour_*` に入れず、新しい項目 `window_used_pct` / `window_resets_at` に入れる。Grok の従量課金の
   使用額は `payg_used_cents` に入れる。アカウントを特定できる値は書かない
7. **Claude と Codex の枠の集計は、Grok / Muse の `quota.sample` を見ない。** Codex だけを名指しで除く今の形を、
   Claude 以外の CLI をまとめて除く形にする。provider が null の古い記録と DeepSeek の扱いは変えない（ADR DOC-2611160723 §2.6）
8. `--daily` / `--heatmap` / `--model` には全モデルの `usage.message` として自然に現れる。加重の式は変えない

## 設計1: 取り込みと枠の記録（孫1）

- 設計0 の実装。`infer_provider()` を呼ぶ箇所に Grok / Muse のモデル名（`default` や null を含む）が来ても表示が崩れないことを確かめる
- Muse の `session.jsonl` は大きいので、増分で読み、使用量に関係する種類の行だけを JSON として解釈する
- Muse のサブエージェントと審査のファイルから、置き場所をたどって親の作業ディレクトリを引く。SQLite の `session-index.db` には頼らない
- `ocw-meter help`・`bin/README.md`・イベントスキーマ（DOC-2608021229-c）を更新する
- ADR を1本足す: 読む場所と項目、数える行と数えない行、重複の避け方、枠の取り方と間隔、`window` を5時間としなかった理由。
  ADR DOC-2612040101 の §3 と `grok/README.md` §4 の「記録しない」を、新しい ADR を指す記述に改める

## 設計2: `report` と `dash` の表示（孫2）

- `report --quota-progress --provider` に `xai` と `meta` を足す（既定は `anthropic` のまま）。描画は既存と同じコードを使う。
  1% あたりのトークン数の見積もりは無いので、Codex と同じ扱いにする
- `dash`: Grok / Muse の `quota.sample` があるときだけ、見出しにそれぞれのタイルの段を足す。Grok は週の使用率と週のリセットまで、
  Muse はそれに `window` の使用率を加える（リセット時刻を過ぎた値は —）。`window` を「5時間」と表示しない。
  従量課金の使用額は 0 より大きいときだけ出す
- 週の推移のグラフは、高さに余裕があるときだけ Grok・Muse の分も出す。足りないときは、グラフの高さを詰めたあと、
  **Grok / Muse のグラフを最初に省く**（Muse → Grok → 既存の順）。Claude と Codex の見え方を今より悪くしないため。タイルは残す
- Codex 専用に書かれた関数を Grok / Muse 用に写して増やさず、provider を引数にする形へまとめる
- 記録が1件も無いときの画面は、今と変わらない
- `ocw-meter help` と `bin/README.md`、孫1 の ADR に表示の節を足す

## 設計3: 設定の配布（孫3）

### Grok

- 既定は `grok/managed_config.toml` に書き、`$GROK_HOME/managed_config.toml` に**実ファイルとして書き出す**（symlink にしない）。
  マシン固有の層は、もともとマシンごとのファイルで優先順位も上の `config.toml` とし、dotfiles はこれを書き換えない。
  これで TOML のマージは要らない
- symlink にしない理由: このファイルは Grok が組織の管理画面と同期する先でもあり、同期の書き込みが symlink をたどると世代の中が
  書き換わる。署名つきの同期の動きは手元で確かめられないので、起きても世代に届かない形にする
- 先頭に dotfiles が書き出した印のコメントを入れる。**印の無い既存のファイル（symlink を含む）は、上書きも削除もせず警告して飛ばす。**
  `uninstall.sh` は印のあるファイルだけを消す。中身が同じなら書かない。途中で失敗しても壊れたファイルを残さない書き方にする
- Grok が同期でこのファイルを消すと、既定が黙って効かなくなる。`--status` で「無い」「配布元と違う」が分かるようにし、
  README に `grok inspect` での確かめ方と、配り直せば戻ることを書く。個人のアカウントの通常の起動で消えないかは手元で確かめられて
  いないので、ADR に未確認と書く

### Muse

- `muse/settings.json`（既定）と、git の管理外の固定パスに置くマシン固有のファイル（`shared/helpers.sh` に
  `dotfiles_machine_json_path()` と並べて関数を足す。ファイル名は `muse-settings.machine.json`）を、既存の
  `~/.config/muse/settings.json` に重ねた実ファイルを書く。優先順位は **マシン固有 > 既定 > 既存の内容**
- **既定にもマシン固有にも無い項目（既読・同意・`mcpServers` など）は、既存の値をそのまま残す。** 辞書は再帰的に重ねる。
  既存のファイルが JSON として読めないときは、上書きせず失敗として報告する。権限を変えず、途中で失敗しても元のファイルが残る書き方にする
- 中身が変わらないときは書かない。`--dry-run` では書かない
- Muse の設定の置き場（`${XDG_CONFIG_HOME:-$HOME/.config}/muse`）が無いマシンでは何もしない
- `settings.json` は Muse 自身のデータを含むので、`uninstall.sh` で消さない
- `~/.claude/CLAUDE.md` と `CLAUDE.machine.md` が Muse に届くかを確かめて README に書く。`CLAUDE.machine.md` が届かず、symlink 1本で
  届く置き場があるなら Grok と同じく symlink する。それ以上の仕組みが要るなら作らず、分かったことだけを PR に書く

### 既定とマシン固有の線引き（人間が決めた。背景2）

| 項目 | 扱い | 理由 |
|---|---|---|
| Grok `ui.permission_mode = "always-approve"` | 既定 | 人間の判断。承認を省く設定なので、README にその旨と、`config.toml` でマシンごとに変える方法を書く |
| Grok `models.default = "default"` | 既定 | 人間の判断で Auto にする。**画面に Auto と出るモデルの ID は `default`**（`grok models` の一覧に `auto` という ID は無い） |
| Grok `ui.status_line`（`grok/README.md` §3.2 の内容） | 既定 | README が全マシンで手作業を勧めている内容 |
| Muse `tui.theme = "dracula"` | 既定 | 今の設定 |
| Grok `models.default_reasoning_effort` | 既定に入れない | 人間の判断。モデルを Auto にするほうを選んだ |
| Grok `[cli]`、Muse の既読・同意・`schema_version` | 扱わない | 本体が書く記録 |
| Muse `mcpServers` | 既定に入れない。マシン固有か Muse 自身に任せる | 認証情報を含みうる |

### 共通

- 新しいツールの追加は DOC-2610150520-c に従う（`links_for_tool()`・`--status`・`uninstall.sh`・ルートの README と `AGENTS.md`・
  スモークテスト）。デプロイの仕組みは DOC-2610150520-b を先に読む
- ADR を1本足し、ADR DOC-2612040101 の §2.3 を置き換えたことを両方に書く。`grok/README.md` §3 と `muse/README.md` に、
  マシンごとの設定の書き方を書く

## 進行記録

- 2026-12-13: 計画書を起草。司令官がブリーフに加えて確かめたのは、Grok の `managed_config.toml` の層（4.5）、Muse が
  `~/.claude/skills` を読むこと（4.6）、`is_claude_quota_sample()` が Codex 以外をすべて Claude とみなすこと（背景3）
- 2026-12-13: 孫1・孫3 を spawn。孫2 は孫1 のマージ待ち
- 2026-12-13: 孫3 の調査で、Grok の `managed_config.toml` は Grok 自身の同期先でもあり、同期で書き込み・削除されうると分かった。
  孫3 の提案を採り、司令官の判断で symlink から印つきの実ファイルへ変えた（設計3）
- 2026-12-13: 既定に入れる項目を人間が決めた（背景2・設計3 の表）。Grok の Auto の ID が `default` であることを司令官が確かめた
- 2026-12-13: 孫3（PR #270）をマージし、`tests/deploy_smoke.sh`・`./deploy-all.sh --dry-run` を傘ブランチで確認。
  4.7 の未確認のうち1つが分かった: Muse は `~/.claude/CLAUDE.md` を読むが `@` の行を展開しないので、`CLAUDE.machine.md` は届かない。
  symlink 1本で足せる置き場も無いので作っていない
- 2026-12-13: 孫1（PR #271）をマージし、`bin/tests` の全件と lint を傘ブランチで確認。fork で使用量の行が複製されるかは
  実物で確かめられず、複製される前提の扱いにした（ADR DOC-2612130314）。孫2 を spawn
- 2026-12-13: 孫2（PR #272）をマージし、lint と `bin/tests` の全件を傘ブランチで確認。1回目は
  `test_used_pct_decrease_within_same_window_is_flagged_partial` だけが失敗し、単独の15回と全件の2回目は成功した。前回の記録より
  時計が戻ると `snapshot-quota` は間引きとみなして何も出さず、同じ失敗になることを再現した（WSL の時計の補正が疑わしい）。
  このテストと判定は以前からあり、この傘では変えていない。全孫がそろったので最終 PR へ進む
- 2026-12-13: 最終 PR のレビューで、リセット時刻が数秒ずれると同じ週の記録が別の週に分かれると指摘された。
  Grok / Muse に加えて、同じずれが起きている Codex もまとめる修正を入れると人間が決めた（ADR DOC-2612130314）

## 最終 PR で人間に確認すること

- デプロイしたあと Grok を何度か使い、`~/.grok/managed_config.toml` が残っていて `grok inspect` に既定が出るか
- `dash` の高さが足りないとき、Grok / Muse のグラフから省く順でよいか

## 孫1用プロンプト:

````markdown
# 傘ブランチ: grok-muse-support
# 孫ブランチ: gm-01-ingest
# ターゲット: master（傘経由）
# 内容: Grok と Muse の使用量と利用枠の取り込み

計画書: `/home/manemone/projects/dotfiles/grok-muse-support/docs/planning/DOC-2612130302_grok-muse-support_計画.md`

**まず計画書の「概要」「孫ブランチ進捗」（触るファイルの分担まで）「背景2」「背景3」「決定的な制約」「スコープ外」「必須の検証ステップ」と、
「背景4」の 4.1〜4.4・「設計0」「設計1」「進行記録」を読むこと。** 続けて dotfiles の `AGENTS.md` の作業別の索引から、テストを足す（DOC-2610150520-a）・コミット前（DOC-2610150520）・実装時の注意（DOC-2610150520-c）と、先例の ADR DOC-2611160723 を読む。
`bin/ocw-meter` は 9,000 行を超えるので、`grep -n` で当たりをつけて必要な範囲だけ読むこと。

## 実装開始前の必須手順

`ocw` がすでに `gm-01-ingest` ブランチのワークツリーを用意しているので、`git fetch origin` と `git log --oneline -3` で、
そのブランチが `origin/grok-muse-support` の先端から切られていることを確かめる（`git pull` は使わない）。

## やること

1. 実物の会話の置き場を**読み取り専用で**、使用量のキーと数字だけ見て、背景4.1・4.3 の観測を確かめる。特に fork / resume で
   使用量の行が複製されるか、Grok の `usage:<親の turnId>` の行が何の分か、キャッシュ書きが入力に含まれるかを確かめる
2. `ingest` に Grok と Muse の取り込みを足す（設計0 の 1〜4）
3. `refresh-cli-quota` と、その起動・間隔・状態の記録を足す（設計0 の 5・6）
4. Claude と Codex の枠の集計・表示が Grok / Muse の `quota.sample` を見ないようにする（設計0 の 7）。`is_codex_event()`・
   `is_claude_quota_sample()`・`is_quota_sample_of()` を呼ぶ箇所をすべて確かめる
5. `OCW_METER_HOME` を `mktemp -d` に向けて実物を取り込み、`report --model` に現れること、セッションの合計と一致すること、
   もう一度取り込んでも増えないこと、Claude と Codex の表示が変わらないことを確かめる（範囲だけを PR に書き、実数は書かない）
6. 文書と ADR を更新する（設計1）。表示（`--provider` の追加と `dash`）は孫2 の範囲なので作らない
7. 設計0 で固定した値を変える必要が出たら、変えずに司令官へ知らせる

## 検証方針

以下の重要な behavior / regression risk が、自動テストまたは既存テストによって保護されていること。

- Grok と Muse の使用量が設計0 の 2 のとおり4区分に写り、Muse の `model_completed` と 0 トークンの行を数えない
- **同じ使用量を二重に数えない（再取り込み、書き直された Grok の `usage.json`、fork / resume の複製、Muse の親と子のファイル）。
  この regression は必ず自動テストで固定する**
- **Grok / Muse の `quota.sample` があっても、Claude と Codex の枠の集計が変わらない。この regression は必ず自動テストで固定する**
- `grok` / `muse` の失敗・時間切れ・値なしで 0% を書かず、`report` と statusLine を止めない
- 置き場もコマンドも無いときに今と同じに成功する
- 会話の本文とアカウントの情報がイベントに入らない

各項目と test example を1対1対応させる必要はない。複数の条件を1つの scenario で検証してよい。
既存テストで同じ regression を検出できる場合、新規テストは追加しない。

## 実行すべき検証コマンド（省略しない）

```bash
pre-commit run --all-files
bin/tests/lint.sh
python3 -m unittest discover -s bin/tests -v
./tools/doc-id/doc-id verify
```

## 実装完了後の流れ（必須）

実装が完了したら、以下を**自律的に**実行してください:

1. PRを `gh pr create --draft` で Draft として作成する。**PRの向き先は必ず `grok-muse-support` にすること。master には絶対に出さない。**
   作る前の push は `/pr-review-loop` の「全件を流すフックと push の打ち方」に従う（このスキルの本文を先に読む）
2. `/pr-review-loop` を起動する（PRがない場合は Draft で作成し、そのままレビューを開始する）。
   レビューを頼む直前に `gh pr ready` で Ready にする
3. レビュー指摘があれば修正し、承認されるまで繰り返す。修正は1ラウンド分をまとめて1回で push する
   （分けるなら先に `gh pr ready --undo` で Draft に戻し、push し終えてから `gh pr ready`。
   詳細は pr-review-loop「PR の Draft と Ready」）
4. **承認されてもマージしない。** `/pr-review-loop` の手順にマージへ進む記述があっても実行しない
   （孫が人間のフィードバック前に勝手にマージするのを防ぐため。マージは傘の司令官が行う）
5. 最終報告を書き終えたら、最後の行動として、司令官が spawn の送信文で渡した司令官の Herdr ペインへ
   承認を報告する（渡されていなければ報告せず、人間に「承認済み。マージは司令官（または人間）が行う」と伝えて止まる）。
   送り方は umbrella-orchestrator スキル §5「AI間送信手順（二段構え）」に従う。本文は
   「孫1 `gm-01-ingest` の PR #<番号> が HEAD <短縮SHA> で承認されました。マージをお願いします。」
   だけにする。報告は1回だけ。送れなくても再送せず、送れなかったことを人間に1行伝えて止まる

なお `/pr-review-loop` は、レビューを依頼した直後の区切りで文脈が大きければ `ocw self-compact` で
自分を compact する（その手順は pr-review-loop 側。使えなければ何もしない）。compact の後は、
復帰メモに従ってレビュー待ちに戻り、この「実装完了後の流れ」を最後まで続けること。
実装の途中でも、検証が通ってコミットした直後の区切りで、文脈が
150,000 トークン（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を超えていれば
`ocw self-compact` で自分を compact してよい（WIP のコミットは区切りでない。指摘対応の修正の途中は対象外。回数の上限は無いが、
前回の compact から文脈が 100,000 以上増えていなければ見送る。ADR DOC-2610142337・DOC-2611032102）。
測り方は `/pr-review-loop` の「区切りでの自己 compact（実装側のみ）」の手順1のコマンドと同じ（その節の (3) の項だけを読めばよい。
手順の「Phase 3 へ進む」は実装途中には当てはまらない）。復帰メモ（リポの外の一時ファイル）には、計画書のパスと孫の節・
済んだこと（コミットの一覧）・作業中に下した判断とその理由・残り・次の一手・検証コマンドを書き（増分の起点は復帰後に測るので
メモには書かない）、先頭に「計画書の続きから実装を再開する。レビュー待ちではない」と書く。コマンドを実行したらそのターンを終える。
使えない・拒否・失敗なら何もせず実装を続ける（人間に提案もしない）。
実装が終わったタイミングで止まらず、必ずここまでやりきってください。
reviewerはdone状態で完了し完了通知は来ないので、待機して停止せず gh pr view をポーリングして
レビューの有無を確認してください。

## 大きい出力を文脈へ流し込まない（実装中ずっと）

文脈の膨張は、1k〜20k字級の出力の積み重ねと、自分で書く長い出力で起きる。次を守ること:
- ファイルを `cat` / `sed -n` で丸ごと読まず、`grep -n` / `wc -l` / `head` で当たりをつけて必要な行範囲だけ読む
- 約100行・5,000字を超えそうな出力（テスト・分析・ログ・`git diff`・JSON）は `mktemp -d` の一時ファイルへ書き出し、`tail` / `grep` / 件数だけ見る
- 既存の長いファイルや、繰り返し修正して実行するスクリプトを Write / heredoc で丸ごと書き直さない。一度ファイルに置き、変更は Edit の差分で行う（新規ファイルを最初に1回書くのは構わない）

## リポジトリに書かないもの

人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない
（計画書や送信文にあっても写さない）。何への対応かを自分の言葉で書く。
非公開のリポジトリの名前・ホスト名・会話のタイトル・セッション ID・アカウントの ID・使用量の実数も書かない（dotfiles は公開リポ）。
書き直すときは、人間が挙げた例を要件として言い切らない・誰の判断や提案かを落とさない・意味に要らない固有名詞を残さない。

## ブランチ作成時の注意（最重要）

作業ブランチは**必ず `grok-muse-support` から切ること**。master から切ると PR の diff に傘ブランチ全体が
混入してレビュー不能になる。`ocw` が `origin/grok-muse-support` から切ったワークツリーを用意済みなので、
上の「実装開始前の必須手順」で確かめるだけでよい（`git pull` は使わない）。

## PR作成時の注意

PR を作る前に `docs/design/DOC-2608020715_プルリクエストの作法.md` を読むこと。
````

## 孫2用プロンプト:

````markdown
# 傘ブランチ: grok-muse-support
# 孫ブランチ: gm-02-display
# ターゲット: master（傘経由）
# 内容: report と dash の Grok と Muse の表示

計画書: `/home/manemone/projects/dotfiles/grok-muse-support/docs/planning/DOC-2612130302_grok-muse-support_計画.md`

**まず計画書の「概要」「孫ブランチ進捗」（触るファイルの分担まで）「背景2」「背景3」「決定的な制約」「スコープ外」「必須の検証ステップ」と、
「設計0」「設計2」「進行記録」を読むこと。** 続けて dotfiles の `AGENTS.md` の作業別の索引から、テストを足す（DOC-2610150520-a）・コミット前（DOC-2610150520）・実装時の注意（DOC-2610150520-c）と、孫1 が足した ADR、先例の ADR DOC-2611160723 §5 を読む。
`bin/ocw-meter` は 9,000 行を超えるので、`grep -n` で当たりをつけて必要な範囲だけ読むこと。

## 実装開始前の必須手順

`ocw` がすでに `gm-02-display` ブランチのワークツリーを用意しているので、`git fetch origin` と `git log --oneline -3` で、
そのブランチが `origin/grok-muse-support` の先端から切られていることを確かめる（`git pull` は使わない）。

## やること

1. `report --quota-progress --provider xai|meta` を足す（設計2）。`--json` / `--plain` と、不正な値のエラー文も合わせる
2. `dash` に Grok と Muse のタイルとグラフを足す。高さが足りないときの省き方は設計2 の順に従う
3. Codex 専用の関数は provider を引数にする形へまとめ、Grok / Muse 用の写しを増やさない
4. `OCW_METER_HOME` を `mktemp -d` に向けて合成の記録を置き、いくつかの端末の幅と高さで `dash` を表示し、行があふれないこと、
   Claude だけ・Claude と Codex だけのときの画面が変更前と同じことを確かめる
5. `ocw-meter help`・`bin/README.md`・孫1 の ADR を更新する

## 検証方針

以下の重要な behavior / regression risk が、自動テストまたは既存テストによって保護されていること。

- Grok / Muse の記録が無いとき、`dash` と `report --quota-progress` の出力が今と変わらない
- 各 provider の値が互いに混ざらない
- 端末の高さが足りないとき、Grok / Muse のグラフから省かれ、画面が高さを超えない
- Muse の `window` とリセット済みの枠を、古い値のまま表示しない

各項目と test example を1対1対応させる必要はない。複数の条件を1つの scenario で検証してよい。
既存テストで同じ regression を検出できる場合、新規テストは追加しない。

## 実行すべき検証コマンド（省略しない）

```bash
pre-commit run --all-files
bin/tests/lint.sh
python3 -m unittest discover -s bin/tests -v
./tools/doc-id/doc-id verify
```

## 実装完了後の流れ（必須）

実装が完了したら、以下を**自律的に**実行してください:

1. PRを `gh pr create --draft` で Draft として作成する。**PRの向き先は必ず `grok-muse-support` にすること。master には絶対に出さない。**
   作る前の push は `/pr-review-loop` の「全件を流すフックと push の打ち方」に従う（このスキルの本文を先に読む）
2. `/pr-review-loop` を起動する（PRがない場合は Draft で作成し、そのままレビューを開始する）。
   レビューを頼む直前に `gh pr ready` で Ready にする
3. レビュー指摘があれば修正し、承認されるまで繰り返す。修正は1ラウンド分をまとめて1回で push する
   （分けるなら先に `gh pr ready --undo` で Draft に戻し、push し終えてから `gh pr ready`。
   詳細は pr-review-loop「PR の Draft と Ready」）
4. **承認されてもマージしない。** `/pr-review-loop` の手順にマージへ進む記述があっても実行しない
   （孫が人間のフィードバック前に勝手にマージするのを防ぐため。マージは傘の司令官が行う）
5. 最終報告を書き終えたら、最後の行動として、司令官が spawn の送信文で渡した司令官の Herdr ペインへ
   承認を報告する（渡されていなければ報告せず、人間に「承認済み。マージは司令官（または人間）が行う」と伝えて止まる）。
   送り方は umbrella-orchestrator スキル §5「AI間送信手順（二段構え）」に従う。本文は
   「孫2 `gm-02-display` の PR #<番号> が HEAD <短縮SHA> で承認されました。マージをお願いします。」
   だけにする。報告は1回だけ。送れなくても再送せず、送れなかったことを人間に1行伝えて止まる

なお `/pr-review-loop` は、レビューを依頼した直後の区切りで文脈が大きければ `ocw self-compact` で
自分を compact する（その手順は pr-review-loop 側。使えなければ何もしない）。compact の後は、
復帰メモに従ってレビュー待ちに戻り、この「実装完了後の流れ」を最後まで続けること。
実装の途中でも、検証が通ってコミットした直後の区切りで、文脈が
150,000 トークン（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を超えていれば
`ocw self-compact` で自分を compact してよい（WIP のコミットは区切りでない。指摘対応の修正の途中は対象外。回数の上限は無いが、
前回の compact から文脈が 100,000 以上増えていなければ見送る。ADR DOC-2610142337・DOC-2611032102）。
測り方は `/pr-review-loop` の「区切りでの自己 compact（実装側のみ）」の手順1のコマンドと同じ（その節の (3) の項だけを読めばよい。
手順の「Phase 3 へ進む」は実装途中には当てはまらない）。復帰メモ（リポの外の一時ファイル）には、計画書のパスと孫の節・
済んだこと（コミットの一覧）・作業中に下した判断とその理由・残り・次の一手・検証コマンドを書き（増分の起点は復帰後に測るので
メモには書かない）、先頭に「計画書の続きから実装を再開する。レビュー待ちではない」と書く。コマンドを実行したらそのターンを終える。
使えない・拒否・失敗なら何もせず実装を続ける（人間に提案もしない）。
実装が終わったタイミングで止まらず、必ずここまでやりきってください。
reviewerはdone状態で完了し完了通知は来ないので、待機して停止せず gh pr view をポーリングして
レビューの有無を確認してください。

## 大きい出力を文脈へ流し込まない（実装中ずっと）

文脈の膨張は、1k〜20k字級の出力の積み重ねと、自分で書く長い出力で起きる。次を守ること:
- ファイルを `cat` / `sed -n` で丸ごと読まず、`grep -n` / `wc -l` / `head` で当たりをつけて必要な行範囲だけ読む
- 約100行・5,000字を超えそうな出力（テスト・分析・ログ・`git diff`・JSON）は `mktemp -d` の一時ファイルへ書き出し、`tail` / `grep` / 件数だけ見る
- 既存の長いファイルや、繰り返し修正して実行するスクリプトを Write / heredoc で丸ごと書き直さない。一度ファイルに置き、変更は Edit の差分で行う（新規ファイルを最初に1回書くのは構わない）

## リポジトリに書かないもの

人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない
（計画書や送信文にあっても写さない）。何への対応かを自分の言葉で書く。
非公開のリポジトリの名前・ホスト名・会話のタイトル・セッション ID・アカウントの ID・使用量の実数も書かない（dotfiles は公開リポ）。
書き直すときは、人間が挙げた例を要件として言い切らない・誰の判断や提案かを落とさない・意味に要らない固有名詞を残さない。

## ブランチ作成時の注意（最重要）

作業ブランチは**必ず `grok-muse-support` から切ること**。master から切ると PR の diff に傘ブランチ全体が
混入してレビュー不能になる。`ocw` が `origin/grok-muse-support` から切ったワークツリーを用意済みなので、
上の「実装開始前の必須手順」で確かめるだけでよい（`git pull` は使わない）。

## PR作成時の注意

PR を作る前に `docs/design/DOC-2608020715_プルリクエストの作法.md` を読むこと。
````

## 孫3用プロンプト:

````markdown
# 傘ブランチ: grok-muse-support
# 孫ブランチ: gm-03-settings
# ターゲット: master（傘経由）
# 内容: Grok と Muse の設定の配布

計画書: `/home/manemone/projects/dotfiles/grok-muse-support/docs/planning/DOC-2612130302_grok-muse-support_計画.md`

**まず計画書の「概要」「孫ブランチ進捗」（触るファイルの分担まで）「背景2」「背景3」「決定的な制約」「スコープ外」「必須の検証ステップ」と、
「背景4」の 4.5〜4.7・「設計3」「進行記録」を読むこと。** 続けて dotfiles の `AGENTS.md` の作業別の索引から、デプロイ（DOC-2610150520-b）・シェルを書く（DOC-2608020715-a）・テストを足す（DOC-2610150520-a）・実 `$HOME` を汚さない検証（DOC-2608020715-b）・コミット前（DOC-2610150520）・実装時の注意（DOC-2610150520-c）と、ADR DOC-2612040101 を読む。
**deploy スクリプトを実 `$HOME` に対して実行しない。`~/.grok` と `~/.config/muse` の実物を書き換えない。**

## 実装開始前の必須手順

`ocw` がすでに `gm-03-settings` ブランチのワークツリーを用意しているので、`git fetch origin` と `git log --oneline -3` で、
そのブランチが `origin/grok-muse-support` の先端から切られていることを確かめる（`git pull` は使わない）。

## やること

1. Grok の `managed_config.toml` が既定値の層として効くこと、Grok がこのファイルを書き換えるかどうかを、一時ディレクトリの
   `GROK_HOME` と `grok inspect --json` で確かめる。前提が崩れたら司令官に知らせる（設計3）
2. `grok/managed_config.toml` を足し、`grok/deploy.sh` で印つきの実ファイルとして書き出す（設計3）
3. `muse/`（`settings.json`・`deploy.sh`・`README.md`）を新設し、既定とマシン固有の設定を既存の `settings.json` に重ねる
4. Muse に `~/.claude/CLAUDE.md` と `CLAUDE.machine.md` が届くかを確かめる（設計3 の範囲を超えて作り込まない）
5. `shared/helpers.sh`・`uninstall.sh`・`--status`・ルートの `README.md` と `AGENTS.md` を新しいツールに合わせる
6. ADR を足し、ADR DOC-2612040101 のステータスと §2.3 を更新する。§3 と `grok/README.md` §4 の `ocw-meter` の記述は孫1 の
   範囲なので触らない
7. 設計3 の線引きの表を変えない。疑問があれば PR 本文の「人間に確認すること」に書く

## 検証方針

以下の重要な behavior / regression risk が、自動テストまたは既存テストによって保護されていること。

- **Muse の既存の `settings.json` にある、既定にもマシン固有にも無い項目（既読・同意・`mcpServers`）を消さない・書き換えない。
  この regression は必ず自動テストで固定する**
- **既存の `settings.json` が壊れている・マージに失敗したときに、元のファイルを失わない。この regression は必ず自動テストで固定する**
- 優先順位が マシン固有 > 既定 > 既存 になり、2回続けて配っても結果が変わらない
- `uninstall.sh` が Muse の `settings.json` と Grok の `config.toml` を消さない
- 印の無い `managed_config.toml` を、配布でも `uninstall.sh` でも上書き・削除しない
- Grok / Muse が入っていないマシンでは何も作らない。`--dry-run` では何も書かない

各項目と test example を1対1対応させる必要はない。複数の条件を1つの scenario で検証してよい。
既存テストで同じ regression を検出できる場合、新規テストは追加しない。

## 実行すべき検証コマンド（省略しない）

```bash
pre-commit run --all-files
tests/deploy_smoke.sh
./deploy-all.sh --dry-run
./tools/doc-id/doc-id verify
```

## 実装完了後の流れ（必須）

実装が完了したら、以下を**自律的に**実行してください:

1. PRを `gh pr create --draft` で Draft として作成する。**PRの向き先は必ず `grok-muse-support` にすること。master には絶対に出さない。**
   作る前の push は `/pr-review-loop` の「全件を流すフックと push の打ち方」に従う（このスキルの本文を先に読む）
2. `/pr-review-loop` を起動する（PRがない場合は Draft で作成し、そのままレビューを開始する）。
   レビューを頼む直前に `gh pr ready` で Ready にする
3. レビュー指摘があれば修正し、承認されるまで繰り返す。修正は1ラウンド分をまとめて1回で push する
   （分けるなら先に `gh pr ready --undo` で Draft に戻し、push し終えてから `gh pr ready`。
   詳細は pr-review-loop「PR の Draft と Ready」）
4. **承認されてもマージしない。** `/pr-review-loop` の手順にマージへ進む記述があっても実行しない
   （孫が人間のフィードバック前に勝手にマージするのを防ぐため。マージは傘の司令官が行う）
5. 最終報告を書き終えたら、最後の行動として、司令官が spawn の送信文で渡した司令官の Herdr ペインへ
   承認を報告する（渡されていなければ報告せず、人間に「承認済み。マージは司令官（または人間）が行う」と伝えて止まる）。
   送り方は umbrella-orchestrator スキル §5「AI間送信手順（二段構え）」に従う。本文は
   「孫3 `gm-03-settings` の PR #<番号> が HEAD <短縮SHA> で承認されました。マージをお願いします。」
   だけにする。報告は1回だけ。送れなくても再送せず、送れなかったことを人間に1行伝えて止まる

なお `/pr-review-loop` は、レビューを依頼した直後の区切りで文脈が大きければ `ocw self-compact` で
自分を compact する（その手順は pr-review-loop 側。使えなければ何もしない）。compact の後は、
復帰メモに従ってレビュー待ちに戻り、この「実装完了後の流れ」を最後まで続けること。
実装の途中でも、検証が通ってコミットした直後の区切りで、文脈が
150,000 トークン（claude-ds 以外の Claude は 200,000。`ANTHROPIC_BASE_URL` に `deepseek` を含むかで見分ける）を超えていれば
`ocw self-compact` で自分を compact してよい（WIP のコミットは区切りでない。指摘対応の修正の途中は対象外。回数の上限は無いが、
前回の compact から文脈が 100,000 以上増えていなければ見送る。ADR DOC-2610142337・DOC-2611032102）。
測り方は `/pr-review-loop` の「区切りでの自己 compact（実装側のみ）」の手順1のコマンドと同じ（その節の (3) の項だけを読めばよい。
手順の「Phase 3 へ進む」は実装途中には当てはまらない）。復帰メモ（リポの外の一時ファイル）には、計画書のパスと孫の節・
済んだこと（コミットの一覧）・作業中に下した判断とその理由・残り・次の一手・検証コマンドを書き（増分の起点は復帰後に測るので
メモには書かない）、先頭に「計画書の続きから実装を再開する。レビュー待ちではない」と書く。コマンドを実行したらそのターンを終える。
使えない・拒否・失敗なら何もせず実装を続ける（人間に提案もしない）。
実装が終わったタイミングで止まらず、必ずここまでやりきってください。
reviewerはdone状態で完了し完了通知は来ないので、待機して停止せず gh pr view をポーリングして
レビューの有無を確認してください。

## 大きい出力を文脈へ流し込まない（実装中ずっと）

文脈の膨張は、1k〜20k字級の出力の積み重ねと、自分で書く長い出力で起きる。次を守ること:
- ファイルを `cat` / `sed -n` で丸ごと読まず、`grep -n` / `wc -l` / `head` で当たりをつけて必要な行範囲だけ読む
- 約100行・5,000字を超えそうな出力（テスト・分析・ログ・`git diff`・JSON）は `mktemp -d` の一時ファイルへ書き出し、`tail` / `grep` / 件数だけ見る
- 既存の長いファイルや、繰り返し修正して実行するスクリプトを Write / heredoc で丸ごと書き直さない。一度ファイルに置き、変更は Edit の差分で行う（新規ファイルを最初に1回書くのは構わない）

## リポジトリに書かないもの

人間（持ち主）の発言そのものを、PR の本文・コミットメッセージ・文書・コードのコメントに書かない
（計画書や送信文にあっても写さない）。何への対応かを自分の言葉で書く。
非公開のリポジトリの名前・ホスト名・会話のタイトル・セッション ID・アカウントの ID・使用量の実数も書かない（dotfiles は公開リポ）。
書き直すときは、人間が挙げた例を要件として言い切らない・誰の判断や提案かを落とさない・意味に要らない固有名詞を残さない。

## ブランチ作成時の注意（最重要）

作業ブランチは**必ず `grok-muse-support` から切ること**。master から切ると PR の diff に傘ブランチ全体が
混入してレビュー不能になる。`ocw` が `origin/grok-muse-support` から切ったワークツリーを用意済みなので、
上の「実装開始前の必須手順」で確かめるだけでよい（`git pull` は使わない）。

## PR作成時の注意

PR を作る前に `docs/design/DOC-2608020715_プルリクエストの作法.md` を読むこと。
````
