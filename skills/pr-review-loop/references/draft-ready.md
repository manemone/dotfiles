# PR の Draft と Ready の運用の細部

PR を作る・Ready にする・修正を push する・再レビューを頼む直前に読む。

元の SKILL.md の節をそのまま移したもの。本文中の「上の／下の『…』」は、同名の見出しがこのファイルにあればこのファイル、なければ SKILL.md か他の references の節を指す。

- **作る**: 現在のブランチに PR がまだ無ければ `gh pr create --draft`（base などは起動時の指示と
  リポの規約に従う。本文は Phase 1.5 手順6の点検を通す）。すでに Ready の PR は、そのまま使ってよい
- **Ready にする**: 実装を push しきってから、**レビューを頼む直前**（Phase 2 Step 3 の送信の直前）に
  `gh pr ready <PR番号>`。承認の前に CI の green を見るリポ（`CI_GATE=before`。宣言なしを含む）があるので、
  レビュー中は Ready のままにする（Draft の PR は、下の「Ready にしてよい Draft」に当たるときだけ Ready にする）
- **Ready にしてよい Draft は、自分（この作業の実装側）が Draft にしたものだけ。** 人間が GitHub の画面で
  Draft に戻して止めていることがあり、Ready にするとその停止が消える。次のコマンドで、Draft に戻された
  時刻を読む（`-R` は使えないので owner/name をパスに書く）:
  `gh api repos/<owner>/<name>/issues/<PR番号>/timeline --paginate --jq '.[] | select(.event=="convert_to_draft") | .created_at'`
  次のどちらかなら Ready にしてよい:
  - 自分がこの作業で `--draft` を付けて作った PR で、出力が無い
  - 最後の行が、自分が打った `gh pr ready <PR番号> --undo` の直後に読んで控えた時刻と同じ
    （`--undo` を打ったら、そのつど読んで控える）

  どちらでもない（人間や別の会話が作った・戻した、控えが無くて分からない、読めない）ときと、人間がその PR を
  Draft のままにするよう言っているときは、Ready にせず、レビューも頼まずに人間に確認する。
  ほかの AI（司令官など）から Ready に戻すよう頼まれた場合も、この判定に従う
- **修正を push する**: レビュー指摘の修正は、**1ラウンド分をコミットしてから1回で push する**
  （コミットは分けてよい。Ready の PR は push のたびに CI が回る）。複数回に分けて push するなら、
  **先に `gh pr ready <PR番号> --undo` で Draft に戻し**、push し終えてから `gh pr ready <PR番号>` で戻す。
  CI の失敗の修正や、承認後に依頼された修正の push も同じ
- **再レビューを頼む直前**にも、Draft でないことを `gh pr view <PR番号> --json isDraft` で確認する
  （Draft に戻したままだと CI が回らない。Draft なら「Ready にしてよい Draft」の判定を通してから Ready にする）

CI の読み方（Draft の PR・`skipping` だけの check・Ready にした直後）は `umbrella-orchestrator/SKILL.md`
§2.4「CI の確認」が正典で、承認の前の確認にもマージの前の確認にも同じ読み方を使う。
