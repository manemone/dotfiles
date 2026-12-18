# `/finalize` の細部（SKILL.md §3.4）

全孫がマージ済みになり、傘の最終 PR を implementer に作らせるときに読む。

## §3.4 の本文

全孫が `✅ マージ済` なら、傘→main PR を implementer に作成させ、pr-review-loop で承認まで持っていく。

他リポの孫（§2.1）が `⏳ 人間のマージ待ち` のまま残っていれば、`/finalize` へ進む前に
人間に「他リポの PR <owner/name>#XX が未マージのまま、傘の最終 PR を作ってよいか」を確認する。
最終 PR の本文には、他リポの孫の PR（`owner/name#XX`）を一覧で載せる（継ぎ目。§2.1）。

**最重要: `/finalize` は「司令官自身がいるワークスペース」の implementer/reviewer で実行する。**
孫 spawn で作られたワークスペース（w2G, w2H, w2J 等）は使わない。階層が違う。
（孫→傘 は各孫ワークスペース、傘→main は司令官ワークスペース）

**やること**:

1. **司令官自身のワークスペースを特定**（§5「自分のworkspaceの見つけ方」に従う。
   `$HERDR_WORKSPACE_ID` が非空ならそれが `MY_WORKSPACE`、空のときだけ `cwd` 突き合わせ。
   `agent_status=='working'` 方式は使わない。孫のワークスペースは §3.3 のクリーンアップで
   片付けるまで（「残して」と言われた孫は残り続け）、その pane が `working` になりうるため、誤って孫のワークスペースを選んでしまう）
   ```bash
   echo "MY_WORKSPACE=$HERDR_WORKSPACE_ID"
   ```
   空なら §5 の `cwd` 突き合わせ（`my_workspace.py`）で得る。
   `MY_WORKSPACE` が司令官のワークスペース。以後このワークスペースの implementer/reviewer を使う。

2. **ペイン構成を確認**
   ```bash
   herdr pane list --workspace $MY_WORKSPACE
   ```
   - commander（司令官自身）、implementer、reviewer の3ペインが揃っていることを確認
   - 足りなければ `herdr pane split` で追加
   - **implementer / reviewer にエージェントがいなければ起動する。** `ocw -H` は agents の欄を
     混雑させないため commander だけを起動し、この2ペインはシェルのままである（ADR
     DOC-2610112129）。各ペインを `herdr pane get <pane>` で見て、`agent_status` が `unknown` で
     `herdr pane read <pane> --source detection --lines 3` がシェルプロンプトだけなら、次で
     起動して `agent_status` が `idle` になるまで待つ（最大30秒。会話の名前と `OCW_*_COMMAND` は
     作成時のものが付く）。`ocw agent` が使えない（`ocw` が無い・起動行が無い古いワークスペース）
     ときは、`herdr agent start <NAME> --kind claude --pane <pane>` で起動する。
     エージェントが動いているペインには打たない（文字列がそのまま依頼として届く）
     ```bash
     herdr pane run <impl-pane-id> "ocw agent implementer"
     herdr pane run <reviewer-pane-id> "ocw agent reviewer"
     ```

3. **implementer に最終PR作成プロンプトを送信**
   - implementer が `idle` または `done`（どちらも待機状態）であることを確認
     （手順2で起動したばかりなら `idle`）
   - **送信は §5「AI間送信手順（二段構え）」に従う**（既定は `SendMessage`。
     implementer の宛先が `ListAgents` で1つに決まらないなど理由があるときだけ
     `herdr agent prompt`）
   - 以下の情報を含むプロンプトを送信:
     - base: `<ベースブランチ>`、head: `<傘ブランチ名>`（ベースブランチは傘ブランチが追跡するリモートブランチから判定。`main`/`master` 等リポジトリごとに異なる）
     - 変更概要（孫PR番号、変更ファイル数、テスト結果）
     - reviewer ペイン ID
     - 最終 PR も Draft で立て、レビューを頼む直前に Ready にすること（`pr-review-loop`「PR の Draft と Ready」）
     - PR説明文の作法（対象リポジトリの `docs/design/` にある「プルリクエストの作法」文書を
       参照させる指示。DOC-ID は対象リポジトリごとに異なるため、文書名で指示する）

   **プロンプトは短くする。** 要点だけを伝え、詳細は計画書を読ませる（§3.2 の送信の注意点）。

   **推奨フォーマット（フォールバック時）**:
   ```
   herdr agent prompt <implementer-id> "最終PRをDraftで作成してください（Readyはレビュー依頼の直前。pr-review-loop「PR の Draft と Ready」）。base:<ベースブランチ> head:<傘ブランチ>。完了したらpr-review-loopを起動。reviewerは<reviewer-id>。計画書 docs/planning/DOC-XXXX_計画.md も参照。" --wait --timeout 10000
   ```

4. **implementer の起動を確認**

   `SendMessage` 経路なら §5「AI間送信手順」#4（送信直前の状態からの変化を見る。
   送信前が `idle` / `done` で届いていなければフォールバックへ切り替える）に従う。**この implementer は
   以前に作業を終えている可能性があり、フォーカスされていなければ `done` のまま
   張り付く**（§3.5 の `/autopilot` 手順と同じ前提）ため、「`working` にならなければ
   未達」という基準は使わない。

   フォールバック経路（`herdr agent prompt`）なら §5「AI間送信手順」の「フォールバック」の
   返り値の読み方に従う。**同じ本文を再送しない**（プロンプト欄に2重に積まれる）。

5. **以降は自律運転**
   - implementer が PR を作成し、`/pr-review-loop` を起動
   - reviewer がレビューし、指摘があれば implementer が修正
   - 承認されたら implementer が、`pr-review-loop` の Phase 7 手順5に従う。リポが既定ブランチへのマージを
     宣言していれば、条件を確かめて implementer がマージする。宣言が無ければ人間に「マージしてください」と依頼する
   - 司令官は関与しない（既定ブランチへのマージは人間、または宣言のあるリポでは implementer の仕事）

**補足**:
- 孫ブランチと異なり、新たな worktree は不要（傘ブランチそのものが作業ディレクトリ）
- PR の向き先は **傘ブランチのベースブランチ**（孫は傘に向けるが、最終PRはベースブランチに向ける）。ベースブランチは `git rev-parse --abbrev-ref @{upstream}` から `origin/` を除いたもの、または計画書に明記されたものを使用する。リポジトリによって `main` や `master` 等異なるため、ハードコードしない
- 司令官は実装もレビューもしない。implementer と reviewer に任せる
