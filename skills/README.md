# AI Agent Skills (skills)

## Overview

AI コーディングエージェント向けのスキル。**Claude Code 専用ではない。**
同じスキルディレクトリを、このマシンに入っている全エージェントのスキルディレクトリへ
個別 symlink で配る。

| Skill | Purpose |
|---|---|
| `pr-review-loop` | PRレビューサイクルを自動化。Herdr の reviewer ペインと連携し、レビュー→修正→再レビューを承認まで繰り返す |
| `ui-review` | 画面を触る PR を、作った人とは別の目で確認する。機械チェック → 画面の文言 → 流れ 1 本（見たい中身が見えるか・押すまで中身の分からないボタン・追加と削除の場所・アイコンで足りる文言、などを問う）→ 原則との突き合わせ。1 つの幅・30 分以内。リポ側の入口（`.claude/pr-review.yml` の `ui_review:` が指すファイル）に項目があるときだけ、`pr-review-loop` のレビュー役が回す。入口の形を `references/` に持つ |
| `figma-design-workflow` | 傘ブランチ（司令官＋担当の会話）で Figma の画面の叩き台を作り込む手順。体制・1件の流れ（下調べ→了承→控え→書く→数で突き合わせ→絵→記録→PR）・ユーザーとのやり取り・Figma の安全（書いてよい範囲・控え・上限と自動再開）を定め、パターン・点検スクリプトの雛形・実装への受け渡し・落とし穴を `references/` に持つ。自動発動しない（`/figma-design-workflow`） |
| `screen-design-lifecycle` | 新しい画面のデザインを始める・進めるときの、工程の全体と各工程の入口と出口。準備 → FB の取り込み → 決めと記録 → Figma の作り込み → 実装への申し送り → 差分の洗い出しと分担ボード → デモ後の受け口の順に、作る文書・番号の接頭辞・渡す先のスキルを定める。Figma の作り込み以降は `figma-design-workflow` へ渡す。自動発動しない（`/screen-design-lifecycle`） |
| `pr-group-review` | 他人の PR 群（複数リポにまたがるものを含む。1 本だけでもよい）をレビュワーとしてレビューする。読み取り専用で取得し、PR 群の地図と継ぎ目を見て、人間の確認後に COMMENT だけを投稿する。修正コードは書かない。地図テンプレート・継ぎ目チェックリスト・状態ファイル形式を `references/` に持つ |
| `pr-group-request` | 自分の PR 群（傘ブランチの計画書からも作れる）のレビューを他人に頼む準備をする。地図と継ぎ目の自己チェック、人間の確認後の PR 本文の更新、チャット用の依頼文の下書きを用意する（投稿は人間）。参照文書は `pr-group-review/references/` を相対パスで再利用する |
| `umbrella-orchestrator` | 傘ブランチの孫ライフサイクル管理。計画書の読み取り、孫ブランチの spawn、マージ検出と検証、計画書更新を自動化 |
| `task-intake` | 「こういうことをやりたい」の入口。どのリポにまたがるか・PR 1本か複数か・司令官をどのリポに置くかを判断し、人間に1回確認して振り分ける。1本なら軽いハンドオフ（ブリーフ＋2ペインのワークスペース）をその場で行い、複数なら `umbrella-handoff` へ渡す。ブリーフ雛形を `references/` に持つ |
| `umbrella-handoff` | 相談で問題意識が固まった直後から傘の司令官が計画書を書き始める直前までを自動化。ブリーフ起草・傘ブランチ作成・commander への引き継ぎ |
| `repo-baseline` | `templates/repo-baseline/` copier テンプレートを既存リポジトリへ適用する手順と判断ガイド |
| `ocw` | `ocw` CLI（Git worktree 管理）の存在告知。使い方は `ocw help <topic>` へ誘導するだけで、挙動の事実は書かない |
| `worktree-cleanup` | 不要になった git ワークツリーの掃除。現在地からスコープ（傘／リポジトリ／herdr全体）を自動決定し、削除候補を一覧提示して人間の承認を得てから `ocw rm` で削除する。ワークツリーが無いのに残った Herdr ワークスペース（孤児）の閉鎖は `orphan` を明示指定する |
| `control-tower` | 再起動の管制の会話（Herdr に常駐する Claude）の振る舞い。起動時に `herdr-resume` の報告 `last-recovery.json` をスマホへ1回通知し、再起動の予告の巡回を登録し、外からの「状況は」「再開して」「止めて」を受ける。破壊的操作・承認の代行・外部サービスへの送信はしない。`rebootctl boot` が起こす（ADR DOC-2611151326） |
| `dfxfer` | 共有サーバ上で `dfup`/`dfdown` の受け渡し場所（`~/dfxfer/inbox` / `~/dfxfer/outbox`）を扱うときの知識。「inbox に来てるファイル」「outbox に置いといて」のような指示に対応する |

`pr-review-loop` は各Phaseの境界で `ocw-meter event`（工程計測。
`docs/planning/DOC-2608021229-a_ai-llm-cost-observability_計画.md` 参照）を呼び出す。
すべて `command -v ocw-meter >/dev/null && ... || true` 形式の fail-open 呼び出しで、
レビュー規約・判定基準・停止条件には一切影響せず、`ocw-meter` が存在しない環境でも
スキルは完全に動作する。

## 1. 配布先

| エージェント | 配布先 | 配布条件 |
|---|---|---|
| Claude Code | `~/.claude/skills/<名前>/` | 常に配る（`~/.claude` はこのリポジトリの持ち物） |
| Codex | `$CODEX_HOME/skills/<名前>/`（既定 `~/.codex/skills/`） | `$CODEX_HOME` が実在するときだけ |
| OpenCode | `~/.config/opencode/skills/<名前>/` | `~/.config/opencode` が実在するときだけ |

3者はいずれも「`SKILL.md` + YAML frontmatter（`name` / `description`）+ Markdown 本文」
という同じスキル形式を読む。だからスキルの中身をエージェントごとに分岐させる必要は無く、
1つの実体を複数箇所から symlink するだけで済む。

Grok CLI は `~/.claude/skills/` を自分で読むので、`~/.grok` へは配らない
（[grok/README.md](../grok/README.md)）。

エージェントの設定ディレクトリが存在しない場合、そのエージェントはスキップされる
（インストールしていないツールのためにディレクトリツリーを勝手に掘らない）。
例外は `~/.claude` で、このリポジトリは Claude Code の設定を無条件に配っているため、
無ければ作る。採用理由と却下案は ADR
[DOC-2608272128](../docs/adr/DOC-2608272128_skills-multi-agent-distribution.md) を参照。

## 2. Quick Start

初回（新規マシン、まだ何もデプロイしていない状態）は、単体の `skills/deploy.sh` ではなく
必ずリポジトリルートの `deploy-all.sh` を実行してください。単体実行は配布実体
（`current`）経由でしか読まないため、`current` がまだ無い新規マシンではエラーで終了します
（詳細はルート `AGENTS.md`「デプロイの仕組み」節と DOC-2610150520-b を参照）。

```bash
# 1. リポジトリルートから実行（初回は必ずこちら）
cd ~/.dotfiles
./deploy-all.sh --only skills

# 2. Verify
ls -la ~/.claude/skills/           # 各スキルが symlink（herdr など独自スキルは残る）
ls -la ~/.codex/skills/            # Codex を入れていれば同じスキルが並ぶ
ls -la ~/.config/opencode/skills/  # OpenCode を入れていれば同じスキルが並ぶ
```

すでに一度 `deploy-all.sh` を実行済みで `current` が存在する状態であれば、
`skills/` ディレクトリから単体の `./deploy.sh` を実行しても構いません（配布実体を
作り直さず、既存の `current` を読み直すだけです）。

## 3. デプロイの仕組み

- **ディレクトリ全体 symlink は禁止。** 例えば `~/.claude/skills` をまとめて symlink すると、
  Herdr 管理の `herdr` スキルやユーザー独自スキルが消える。Codex では同梱のビルトイン
  （`~/.codex/skills/.system/`）が巻き添えになる。
- 代わりに **`skills/` 内の全ディレクトリを自動検出**し、1スキルずつ個別 symlink する。
- これにより、エージェント同梱のスキル・Herdr 管理のスキル・手動追加した独自スキルと
  安全に共存できる（**`skills/` 配下と同名でない限り**）。
- 将来スキルが増えても `deploy.sh` の修正は不要（自動検出のため）。スキルを削除・リネームした
  場合も、`deploy.sh` が古い symlink を自動的に掃除する。

**重要**: `skills/` 配下と同名のファイル／ディレクトリが既にエージェントのスキルディレクトリに
ある場合、そのエージェントの `skills-backup/` に退避されます。

```bash
# 退避からの復元は手動（例: Claude Code）
mv ~/.claude/skills-backup/<name>.<timestamp>.<pid> ~/.claude/skills/<name>
```

`uninstall.sh` は symlink を撤去したあと、この退避を自動で元の場所へ戻します。

## 4. スキルの追加

### 4.1 このリポジトリで管理するスキル

`skills/` にディレクトリを追加するだけで、次回 deploy 時に自動検出される。

```bash
mkdir -p skills/new-skill
# ... SKILL.md を作成 ...
cd ~/.dotfiles && ./deploy-all.sh --only skills  # 自動検出されて symlink が作られる
```

`SKILL.md` の frontmatter は3エージェント共通の `name` / `description` だけで足りる。
特定のエージェントでしか動かない書き方（そのエージェント固有のコマンドや画面表示への
依存）は避ける。配布側でエージェントを絞る仕組みは持たない方針のため
（ADR DOC-2608272128 §2.4）。

### 4.2 このリポジトリで管理しない独自スキル

エージェントのスキルディレクトリに手動でディレクトリを作り `SKILL.md` を置くだけでよい。
`deploy.sh` はリポジトリ管理下のスキルのみを symlink し、**同名衝突がない限り**手動追加した
スキルには触れない。

```bash
mkdir -p ~/.claude/skills/my-skill
cat > ~/.claude/skills/my-skill/SKILL.md << 'EOF'
---
name: my-skill
description: 自分のスキル
---
# My Skill
...
EOF
```

## 5. 配布先エージェントを増やす

`shared/helpers.sh` の `skill_agents()` に名前を足し、`skill_agent_home()` と
`skill_dir_for_agent()` に arm を追加する。そのエージェントの設定ディレクトリを
このリポジトリが作ってよい場合は `agent_home_mode()` にも arm を足す（足さなければ
「ディレクトリが実在するときだけ配る」という既定の扱いになる）。

`uninstall.sh` と `deploy-all.sh --status` はどちらも `skill_links()` を一次情報源に
しているので、この3〜4箇所を直せば撤去とリンク健全性スキャンも自動的に追随する。

## 6. Uninstall

```bash
cd ~/.dotfiles
./uninstall.sh --only skills            # 対話モード
./uninstall.sh --only skills --dry-run  # 何が起きるか確認
```

全エージェント分の symlink を撤去し、deploy 時に `skills-backup/` へ退避した元スキルが
あれば復元します。
