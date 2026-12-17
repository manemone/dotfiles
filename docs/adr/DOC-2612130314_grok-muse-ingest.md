# ADR: ocw-meter は Grok と Muse の使用量を ingest で取り込み、利用枠は裏で取得する

## ステータス

決定（2026-12-13）。ADR DOC-2612040101（grok-cli-support）§3 の「`ocw-meter` は対象外」を置き換える。

Grok の実モデルごとの呼び出し回数（`session.sqlite`）の取り込みは、ADR DOC-2612171833（grok-actual-model-calls）が足した。
2.1・2.2・2.4 の Grok のトークンの取り込みは、この ADR のまま。

## 1. 背景

`ocw-meter` は Claude Code と Codex の使用量だけを記録していた。Grok CLI と Muse Code も定額の枠で使っているので、
Codex（ADR DOC-2611160723）と同じく、金額でなくトークンと利用枠の使用率を残す。

## 2. 決定

### 2.1 読む場所と項目

取り込みは既存の `ocw-meter ingest` の中で行う。置き場が無ければ何もしない。会話本文とアカウントの情報は読み出さない。

| | Grok | Muse |
|---|---|---|
| 置き場 | `OCW_METER_GROK_SESSIONS_DIR` → `${GROK_HOME:-~/.grok}/agent-host/sessions` | `OCW_METER_MUSE_SESSIONS_DIR` → `${XDG_DATA_HOME:-~/.local/share}/muse/sessions` |
| ファイル | `<ID>/usage.json` と `meta.json`（`workspacePaths`・`createdAtMs`） | `YYYY/MM/DD/<ID>/session.jsonl`（サブエージェントは `<親>/subagent/<子>/`） |
| `provider` / `source` | `xai` / `grok-cli` | `meta` / `muse-cli` |

どちらも `cost_basis: "subscription"`・`cost_estimate_usd: null`。`run_id` / `role` / `repo` は Claude と同じ `cwd` からの解決を使う。

### 2.2 数える行と数えない行

- **Grok**: 1ターン × 1モデル（`turns[].modelUsage`）で1件。`modelUsage` の無い行と 0 トークンの行は書かない。モデル名は
  出てきたまま記録する（`default` を推測で置き換えない）。時刻は `endedAt`。`turnId` が `usage:<サブのID>:…` の行は
  サブエージェント。2区切りの `usage:<turnId>` は、0 トークンで残っている親のターン自身の分
- **Muse**: `goal_usage_attribution` の `usage_family: provider` の行と、`automated_review_completed`（自動承認の審査）の行を
  1件ずつ数える。`tool` の行は数えない。`model_completed` は本体の `provider` 行と同じ数字なので使用量としては数えず、
  直後に届くこの行でモデル名と `cache_write_tokens` を補う（使用量の行は先に書き、補うときは同じキーの行を置き換える）。
  `main_root` 以外と審査は `is_sidechain`。reminder には `model_completed` が無いので、モデル名は null のまま
- サブエージェントのファイルに作業ディレクトリは無いので、置き場所から親の `route_facts` をたどる。内部形式の
  `session-index.db` には頼らない

### 2.3 トークンの写し方

どちらの入力もキャッシュ分を含むので、Claude の4区分の意味に合わせて引く。`reasoning_tokens` は内訳で合計に足さない。

- Grok: `input_tokens` = `inputTokens` − `cachedReadTokens` − `cacheCreationTokens`。`totalTokens` = 入力 + 出力であること、
  付属文書が ACP の `inputTokens` を全量としていることによる
- Muse: `input_tokens` = `input_tokens` − `cached_tokens` − `cache_write_tokens`。実測では書き込みが常に 0 で、入力に含まれるかは
  確かめられていない。引くと負になる形のときは引かない

### 2.4 二重に数えない

- キーは `msg:grok:<turnId>:<モデル>`・`msg:muse:<usage_id>`・`msg:muse:review:<review_id>`
- Grok / Muse の行は、保存済みなら書き換えない（上のモデル名の補完だけが例外）。fork や resume が行を別のファイルへ
  複製しても、先に記録した側の帰属が残る
- Grok の `usage.json` は丸ごと書き直されるので、追記のカーソルでなく inode・大きさ・更新時刻で変化を見る。
  fork が `turnId` を振り直しても数えないように、終了時刻・モデル・トークン数が同じ行は、作成が古いセッションの分だけを残す
- fork で行が複製されるかは実物で確かめられていない（付属文書は、セッション合計が引き継いだ履歴を含むとしている）。
  上の2つは、複製される場合に備えた扱い

### 2.5 利用枠は切り離した子プロセスで取る

`grok usage --json` と `muse usage --json` は通信して数秒かかり、過去の値は取れない。`refresh-cli-quota`（内部用）を
`snapshot-quota` と `report` / `dash`（`--no-ingest` を除く）が起動し、待たずに戻る。`report` / `dash` からも起動するのは、
Claude Code を開かず Grok や Muse だけを使うときも枠を残すため。

- 間隔は `OCW_METER_CLI_QUOTA_INTERVAL`（既定 1800 秒）、`OCW_METER_CLI_QUOTA=0` で止める。状態は `state/cli-quota.json`。
  失敗は自動 ingest の失敗の警告に数えない
- 30秒で打ち切る。標準入力を閉じ、`state/` で実行する。自動更新と対話のログインは環境変数で止める
  （`GROK_DISABLE_AUTOUPDATER`・`MUSE_NO_AUTO_UPDATE`・`MUSE_LOGIN=0`）。実行で会話は作られない
- 値が無い（`allowance: null`・`partialFailure`・失敗）ときは何も書かない。0% にしない

`quota.sample` の `weekly` は `seven_day_*`、Grok の従量課金の使用額は `payg_used_cents`。Muse の `window` は出力に長さが
無いので `five_hour_*` に入れず、`window_used_pct` / `window_resets_at` に入れる。

### 2.6 Claude と Codex の枠の集計は Grok / Muse を見ない

ADR DOC-2611160723 §2.6 の「Codex を除く」を「Claude 以外の CLI をまとめて除く」にした（`is_other_cli_event()`）。
provider が null の古い記録と DeepSeek の扱いは変えない。

### 2.7 表示（`dash`・`report --quota-progress --provider xai|meta`）

描画と provider ごとの読み分けは Codex（ADR DOC-2611160723 §5）と同じコードを使う。1% あたりのトークン数の見積もりは無い。

- `dash` は、`quota.sample` がある provider だけ見出しにタイルの段を足す。Grok は週の使用率・週のリセットまで・
  従量課金の使用額（0 より大きいときだけ）、Muse は週の使用率・週のリセットまで・`window` の使用率。`window` は長さが
  分からないので時間の名前を付けない。リセット時刻を過ぎた値は — にする
- 取得は間隔が空くので、週の記録が 1 件だけで推移を描けないときも、タイルにはその値を出す
- Codex / Grok / Muse は、リセット時刻の差が 1 時間以内の記録を同じ週にまとめ、最大の時刻をその週のキーにする。時刻が数秒
  ずれた記録が 1 件あるだけで週が分かれ、グラフと平均から残りが落ちるのを防ぐため。ずれは保存済みの Codex の記録で起きているので、
  Codex も対象にする（落ちていた記録が戻り、Codex の週のグラフと平均が変わる）。Claude の記録にはリセット時刻の
  ずれが無いので、Claude は対象にしない
- 高さが足りないときは、グラフの行数を詰めたあと Muse → Grok の週のグラフ → ヒートマップ → 日ごとの縦棒 → Codex の
  グラフの順に省く。Grok / Muse のグラフを足したために Claude と Codex のパネルが省かれないようにするため
- Grok / Muse の記録がある画面は、全部省いても入らないとき、Claude 以外のタイルを provider ごとに 1 行へ詰める。
  4 つの provider の記録と注記の警告 2 つがあっても、67 桁以上なら 24 行の端末に収まる(それより狭いと、週のグラフの凡例が上の罫線に入らず本文の 1 行に回るので超えうる)
- Grok / Muse の記録がある画面は、省いたことを知らせる行を短い文にして、狭い端末では折り返す

## 3. 却下した案

- `usage.json` の `session`（合計）を差分で数える: fork・resume で引き継いだ履歴が混ざる
- `model_completed` を使用量として数える: reminder の分が無く、`provider` 行と足すと二重になる
- 対になる `model_completed` が届くまで使用量の行を書かない: 会話がそこで終わると記録されない
- `snapshot-quota` の中で直接 `usage` を呼ぶ: statusLine が数秒止まる
