# `/check` のマージ検出と検証の細部（SKILL.md §3.3 手順1〜4）

`/check` でマージ済みの孫を検出し、検証し、計画書を更新するときに読む。

## §3.3 手順1〜4 の本文

**やること**:

1. **PR マージを検出**
   ```bash
   gh pr list --head <孫ブランチ名> --state merged --json number,title
   ```
   **これが一次手段。** `git branch -r --merged origin/<傘ブランチ>` は
   squash マージされた孫を検出できない（ブランチ tip の祖先関係しか見ないため。
   §3.3 後述のとおり孫は squash マージされることが多く、GitHub の squash merge
   でリモートブランチごと消えていれば `git branch -r` の一覧にも載らない）ので、
   一括検出の代替としては使わない

   **他リポの孫（§2.1）は `-R` でそのリポを指定する。** 付け忘れると司令官の cwd（傘のリポ）を
   探して0件になり、マージ済みの孫を永久に見失う:
   ```bash
   gh pr list -R <owner/name> --head <孫ブランチ名> --state merged --json number,title
   ```
   0件なら `gh pr list -R <owner/name> --head <孫ブランチ名> --json number,state` で
   オープンな PR を探し、§2.4 の読み方で承認済み（対象HEAD が最新と前方一致）なら、
   状況を `⏳ 人間のマージ待ち (PR <owner/name>#XX)` に更新して人間にマージを依頼する
   （**司令官はマージしない**。§2.4）

   **同じリポの孫でマージ済みが0件のとき**は、オープンな PR を `gh pr list --head <孫ブランチ名>
   --json number,title,state` で探し、あれば §2.4 の読み方で承認済みかを確認する。承認済み
   （対象HEAD が最新と前方一致・implementer が `working` でない・base が傘ブランチ・
   人間の「待て」が無い）なら、§3.6 手順3 のマージを行ってから手順2へ進む。孫の実装AIは
   承認されてもマージしないため、この確認を飛ばすと承認済みの PR が誰にもマージされないまま残る

2. **マージ済み孫を検証**

   **他リポの孫は、この手順2（検証）を行わない。** 司令官が他リポの lint / test を回すには
   そのリポのメインワークツリーで既定ブランチへ `git checkout` / `git merge` することになるが、
   そこは人間の作業ツリーであり dirty なことがある（人間の作業を巻き込む）。他リポの孫の検証は、
   その孫自身の `pr-review-loop`（そのリポの `.claude/pr-review.yml` の `lint_cmd` /
   `test_cmd`）とそのリポの CI に委ね、司令官はマージ検出だけを行って手順3へ進む。
   以下は同じリポの孫の検証手順:

   - 傘ブランチに checkout
   - `git fetch origin`
   - `git merge --ff-only origin/<傘ブランチ>`（`git pull` は使わない。失敗したら
     傘ブランチのローカルに未pushのコミットがあり fast-forward できない。`reset --hard`
     等で憶測により解決せず、検証を中断して人間に報告する）
   - lint / test のコマンドは実行ファイルが決める（pr-review-loop Phase 0.5 と同じ方式）。`lint<TAB>` / `test<TAB>` / `doc-id<TAB>` で始まる行ごとに、タブの後ろから次の種類の行の直前まで（複数行の値は改行を含む）をそのまま順に実行する:
     ```bash
     python3 <スキルのディレクトリ>/scripts/verify_cmds.py
     ```
     `.claude/pr-review.yml` の `lint_cmd` / `test_cmd` があればそれを最優先（`null` ならその種類はスキップ）。
     無ければ言語を自動検出する（最初に当たったものだけ）: `Gemfile` → `bundle exec rubocop` + `bundle exec rspec`、
     `pyproject.toml` / `setup.py` / `setup.cfg` → `ruff check` + `python -m pytest`、`package.json` → `npx eslint .` + `npx jest`、
     `go.mod` → `go vet ./...` + `go test ./...`、`Cargo.toml` → `cargo clippy --all-targets` + `cargo test`。
     検出できなければ検証をスキップ（失敗扱いにしない）。`bin/doc-id`、なければ `tools/doc-id/doc-id` があれば、そのパスで `<パス> verify` の行も出る

3. **計画書を更新**
   - 検証通過した孫を `🔄 実装中` / `⏳ CI待ち (PR #XX)` → `✅ PR #XX マージ済` に
   - 他リポの孫は、マージを検出したら `🔄 実装中` / `⏳ 人間のマージ待ち (...)` →
     `✅ PR <owner/name>#XX マージ済` に（手順2 の検証は無い）
   - commit + push（計画書は傘のリポにあるので、傘のワークツリーで行う）

4. **未着手の孫を列挙**
