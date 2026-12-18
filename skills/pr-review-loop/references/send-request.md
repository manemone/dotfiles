# Phase 2 Step 3・4: 依頼の送信と配信確認

レビュー依頼を送るとき・届いたか確認するときに読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

### Step 3: 依頼を送信

レビュワーが `idle` または `done`（どちらも待機状態）であることを確認した上で、依頼を送信する。
**送信の直前に、PR が Draft なら Ready にする**（対象HEAD まで push 済みであることを先に確認する。
「PR の Draft と Ready」の「Ready にしてよい Draft」に当たらなければ、Ready にも送信もせず人間に確認する）。

**送信は `umbrella-orchestrator/SKILL.md` §5「AI間送信手順（二段構え）」に従う**
（正典はそちらにあり、本スキルは参照するだけで全文をコピーしない。背景・実測は
ADR DOC-2609072215 参照）: **既定は `SendMessage`。** 宛先は、`$REVIEWER_PANE` の
`ocw` が保存した reviewer の起動行の会話名を `ListAgents` で引いて決める
（引き方は正典の「2. 宛先の解決」）。**自分（この Phase を実行している側）が
`SendMessage` を呼べない（Codex / OpenCode 等で実行している）、レビュワーが Codex /
OpenCode である、または宛先が1つに決まらない場合に限り**、次のフォールバックへ落ちる。
フォールバックを使ったときは、その理由を Phase 2 の記録（PR コメントや報告）に一言残す。

```bash
herdr agent prompt "$REVIEWER_PANE" "以下を読んでPRレビューを実行してください。レビュー指示: $REVIEW_REQUEST" --wait --timeout 10000
```

返り値の読み方（`timeout` / `agent_prompt_stalled` は未達の証明にならず**再送しない**、
`agent_blocked` は何も送られていない、など）は同節「フォールバック」に従う。

### Step 4: 配信確認

**`SendMessage` を使った場合**: 送信直前に記録した `agent_status`（Step 3 の直前に
`herdr pane get "$REVIEWER_PANE"` で取得しておく）から変化していることを確認する。
変化していなければ（特に送信前がすでに `done` だった場合、状態だけでは届いたか
判別できない）`herdr pane read "$REVIEWER_PANE" --source recent-unwrapped --lines 10`
で画面を目視し、新しい応答が出ていなければフォールバック（`herdr agent prompt`）に切り替える。

**フォールバック（`herdr agent prompt`）を使った場合**: 返り値と、必要なら
`herdr agent get "$REVIEWER_PANE"` / `herdr agent read "$REVIEWER_PANE"` で確認する
（読み方は `umbrella-orchestrator/SKILL.md` §5「フォールバック」に従う。`send-keys Enter` は
不要）。**同じ本文を再送しない。**

工程計測:

```bash
command -v ocw-meter >/dev/null && ocw-meter event phase.end --phase review_request --source pr-review-loop --round "$ROUND" || true
```
