# Herdr のワークスペース構成の細部（SKILL.md §5）

ワークスペースの階層・自分のワークスペースの特定・`ocw -H` が作るペイン構成で迷ったときに読む。

## 「ワークスペース階層（最重要）」の本文

```
傘ブランチのワークスペース（司令官が常駐。3ペイン）
  ├─ commander ← 司令官自身
  ├─ implementer ← /finalize で使う（それまでシェルだけ。/finalize で起動）
  └─ reviewer ← /finalize で使う（同上）

孫ワークスペース（ocw -H --no-commander で孫ごとに作成される別workspace。2ペイン）
  ├─ w2H: 孫1のworkspace（implementer / reviewer）
  └─ w2J: 孫2のworkspace（implementer / reviewer）
```

**Herdr のサイドバーでのまとまり方**（ADR DOC-2610111932）: `ocw -H` はワークスペースを
`herdr worktree open` で開くので、Herdr のワークツリーグループに入る。**グループの単位は
リポ**で、リポのメインのチェックアウトのワークスペースが親、`ocw -H` で作ったワークスペース
（傘も孫も）がその子としてインデントして並ぶ。

- 上の図は論理的な親子関係であり、**サイドバーでの並びとは一致しない。傘の下に孫が入る
  「傘単位」のグループは Herdr の仕様上できない**（リンクされたワークツリーのワークスペースは
  親になれない）。傘も孫も同じ親（メインのチェックアウト）の子として平らに並ぶ
- 子の並びは**作成順**で、並べ替えのコマンドは無い。1本の傘だけを回しているあいだは
  「傘→孫1→孫2…」と隣り合うが、**同じリポで傘を複数本回すと、後から足した孫が別の傘の
  孫の後ろに入って混ざる。** 区別の手がかりは ` :: ` の右側の傘の日本語要約（`<ラベル接頭辞> :: <傘の日本語要約> …`。接頭辞はリポで共通なので手がかりにならない）
- 他リポの孫（§3.2「他リポの孫の spawn」）はそのリポ自身のグループに入り、傘のグループには
  入らない
- メインのチェックアウトのワークスペースが開いていなければ、Herdr が1ペインの親を自動で
  作る。`ocw rm` もロールバックも**親は閉じない**（子の ID だけ閉じる）ので、1ペインの親が
  サイドバーに残る。閉じるのは人間に任せる
- 同じパスのワークスペースが既に開いていると、`ocw -H` は既存へペインを重ねずエラーで止まる
- この方式に切り替える前に `ocw -H` で作ったワークスペースは平らなまま残る（グループには
  自動では入らない）。`ocw rm` で閉じれば消えるので放置してよい

- **司令官は常に傘ブランチのworkspaceにいる。** 孫workspaceではない。
- **傘（司令官）ワークスペースは `umbrella-handoff` が `--label` 付きの `ocw -H`
  （3ペイン、`--no-commander` を付けない）で作る。** 人間が素の `ocw -H` で立てた場合だけ、
  司令官が起動後、自分の workspace を見つけて（後述）日本語ラベルへ改名する
  （§5「ワークスペースラベル」参照）
- **`/spawn`**: `ocw -H --no-commander` が孫workspaceを**新規作成**し、そこの
  implementerに実装させる。commander ペインは作らない（誰も使わないため）
- **`/check`**: 孫workspaceのimplementerを監視
- **`/finalize`**: **司令官自身のworkspace**のimplementer/reviewerで実行。孫workspaceは使わない

## 「自分のworkspaceの見つけ方」の本文

`agent_status == 'working'` で探す方法は使わない。`/autopilot` の巡回中は孫の
implementerも `working` になっており、複数ヒットして自分のworkspaceを一意に
特定できない。次の順で特定する:

1. **`$HERDR_WORKSPACE_ID` が非空ならそれを使う。** herdr は各ペインへ呼び出し元の
   文脈を環境変数（`$HERDR_WORKSPACE_ID` / `$HERDR_TAB_ID` / `$HERDR_PANE_ID`）で渡す
   （2026-10-11、herdr 0.9.0 で確認）。**この環境変数はプロセスが起動したときに受け継いだ
   値で、ペインを別の workspace へ移しても変わらない**（下の注意参照）。
   ```bash
   python3 <スキルのディレクトリ>/scripts/my_workspace.py   # 1・2 を順に試して ID を出す
   ```
2. **空のとき（herdr の外のシェルなど）だけ、`cwd` 突き合わせへ落ちる。** `python3` が
   起動時に継承する現在の作業ディレクトリ（傘ブランチのワークツリーの絶対パス）を使い、
   `herdr pane list` の各pane の `cwd` と突き合わせる:
   司令官の作業ディレクトリと一致するpaneのworkspace_idが司令官のworkspace。傘
   ワークスペースは複数pane（3ペイン）が同じ`cwd`を持つため、重複は1つにまとめて出す（`my_workspace.py` がする）。

**注意**: ペインを別の workspace へ移すと、そのペインの workspace ID は変わる（herdr の
公式スキルの記述）。一方 `$HERDR_WORKSPACE_ID` は移したあとも古い値のままで、`cwd` 突き合わせにも
落ちない。移したあとに取り直すときは環境変数ではなく
`herdr pane current --current` の `result.pane.workspace_id` を使う（読み取り専用。2026-10-11、
herdr 0.9.0 で確認）。cron 本文に登録時に埋めた `<司令官のworkspace_id>` も、司令官のペインを
移したら古くなる。

## 「`ocw -H` が作るもの」の本文

孫の spawn では `--no-commander` を付ける。傘（司令官）ワークスペースは付けない
既定のままにする（3ペインが要る理由は上の「ワークスペース階層」参照）。

```bash
ocw -H --no-commander <孫ブランチ名> <傘ブランチ名>
```

**`<孫ブランチ名>` には、進捗テーブルの「ブランチ」列（§2.1）の値をそのまま渡すこと。**
`ocw` はブランチ名に接頭辞を一切付けない（正規化した入力そのものがブランチ名になる）ので、
テーブルの値がそのまま実ブランチ名である。これは**新規に作る**孫ブランチの命名方針であり、
既存の `ai/*` ブランチを遡って改名する話ではない（既存ブランチはそのままでよい）。

これだけで以下が**全部**できる:

```
git worktree 作成（<孫ブランチ名> がそのままブランチ名になる。`/` はディレクトリの
  ネストとして温存される）
  → herdr workspace 作成（`herdr worktree open` でリポのグループの子として開く。
    ラベルは `--label` で渡した日本語ラベル。省略時の既定は `<ラベル接頭辞> :: <slug>`
    〈区切りは `::`〉。「ワークスペースラベル」節参照）
  → 2ペイン構成（commander は作らない）:
     ┌──────────────┬──────────┐
     │ implementer  │ reviewer │
     │ claude       │ （シェル）│
     │ 実装+PR      │ レビュー │
     └──────────────┴──────────┘
  → エージェントを起動するのは implementer だけ（reviewer のペインは作るがシェルのまま。
    pr-review-loop がレビューを頼むときに `ocw agent` で起動する。agents の欄を混雑させない
    ため。ADR DOC-2610112129）
  → 標準出力に pane ID が出力される（`commander:` 行は出ない）
```

出力例（`--no-commander`。`commander:` 行が無いことに注意）:
```
workspace:   w1
implementer: w1:p1
reviewer:    w1:p2
```

**既定（`--no-commander` を付けない）の `ocw -H` は3ペイン。** 傘（司令官）ワークスペースを
人間が立ち上げるときはこちらを使う。

```
     ┌────────────┬─────────────┬────────────┐
     │ commander  │ implementer │ reviewer   │
     │ claude     │ （シェル）  │ （シェル） │
     │ 司令官自身 │ finalize用  │ finalize用 │
     └────────────┴─────────────┴────────────┘
```

出力例（既定・3ペイン）:
```
workspace:   w0
commander:   w0:p1
implementer: w0:p2
reviewer:    w0:p3
```

**ペインは全部作るが、エージェントを起動するのは今すぐ使うペインだけ**（既定は commander、
`--no-commander` は implementer）。残りは、使うときにそのペインで `ocw agent`
（`herdr pane run <pane> "ocw agent"`）を打つ。起動行（会話の名前・`OCW_*_COMMAND`）は作成時に
git dir へ残してあるので、後から起動しても即時起動と同じになる。

各ペインの既定の起動コマンドは `claude`（`bin/ocw` の `OCW_COMMANDER_COMMAND` /
`OCW_IMPLEMENTER_COMMAND` / `OCW_REVIEWER_COMMAND` で個別に上書き可能。§3.2 注意点4。
`--no-commander` の2ペインモードでは `OCW_COMMANDER_COMMAND` は使われない）。
