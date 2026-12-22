# docs/ — 文書索引

`docs/` 配下の全設計文書・計画書・ADR・運用リファレンスのナビゲーションと索引です。

## クイックナビゲーション

目的別に、最初に読むべきファイルを案内します。

| 目的 | 最初に読むべきファイル | 備考 |
|---|---|---|
| このリポジトリのルールを知る | [../AGENTS.md](../AGENTS.md) | 最重要ルール・ディレクトリ構成・デプロイの仕組みなど |
| PR を出す前に読む | [design/DOC-2608020715_プルリクエストの作法.md](design/DOC-2608020715_プルリクエストの作法.md) | 説明文の構成・コメントのプレフィクス・ブランチ構成 |
| 文章（返事・指示・PR 本文・文書）を書く前に読む | [design/DOC-2611172307_AIが書く文章の言葉.md](design/DOC-2611172307_AIが書く文章の言葉.md) | 読み手の名前で書く・決まり文句の代わりに中身を書く・指摘を場面の話として受け取る |
| シェルを書く前に読む | [design/DOC-2608020715-a_シェルスクリプトコーディング方針.md](design/DOC-2608020715-a_シェルスクリプトコーディング方針.md) | POSIX sh / bash の使い分け、bashism の回避 |
| `AGENTS.md` の芯と詳細の分け方を知る（分けた詳細の置き場を知る） | [design/DOC-2610150522_AGENTS.mdの芯と詳細の分け方.md](design/DOC-2610150522_AGENTS.mdの芯と詳細の分け方.md) | 芯に残す基準・参照の書き方・他リポへの適用手順 |
| デプロイの仕組み（世代・状態ファイル・退避）を知る | [design/DOC-2610150520-b_デプロイの仕組み.md](design/DOC-2610150520-b_デプロイの仕組み.md) | `AGENTS.md` から移した詳細 |
| デプロイを検証する | [design/DOC-2608020715-b_テスト方針.md](design/DOC-2608020715-b_テスト方針.md) | 実 HOME を汚さずに検証する4層の方法 |
| なぜ配布方式を今の形にしたかを知る | [adr/DOC-2608040229_deploy-distribution-method.md](adr/DOC-2608040229_deploy-distribution-method.md) | 世代ディレクトリ + `current` を採用した理由と、却下した案 |
| デプロイの運用手順（世代確認・ロールバック・dev モード等）を調べる | [reference/DOC-2608040805_配布実体運用ガイド.md](reference/DOC-2608040805_配布実体運用ガイド.md) | canonical prefix の構造・manifest 全フィールド・移行手順 |
| なぜ `ocw` の命名・レイアウトを今の形にしたかを知る | [adr/DOC-2608062258_ocw-worktree-naming-and-layout.md](adr/DOC-2608062258_ocw-worktree-naming-and-layout.md) | `ai/` 接頭辞の廃止・ディレクトリのネスト・git config `ocw.*` によるレイアウト表現・squash マージ検出の決定と、却下した案 |
| なぜ `ocw-meter` をこの設計にしたかを知る | [adr/DOC-2608021229_llm-cost-observability-collection-method.md](adr/DOC-2608021229_llm-cost-observability-collection-method.md) | feasibility probe の実測結果に基づく収集方式の決定記録 |
| なぜ承認と CI を切り離し、CI をマージの前に司令官が見張るようにしたかを知る | [adr/DOC-2611151330_ci-wait-after-approval.md](adr/DOC-2611151330_ci-wait-after-approval.md) | `ci_gate` / `child_pr_ci` の宣言・マージ条件への CI の追加・依存の無い孫を先に進める歯止め・却下した案 |
| なぜ撒く CI で Draft・ドキュメントだけの変更・中身が同じ push の重い手順を飛ばすのかを知る | [adr/DOC-2611300426_ci-minutes-budget.md](adr/DOC-2611300426_ci-minutes-budget.md) | 無料枠を使い切っていた実測・採らなかった案（払う・移る・自前ランナー）・飛ばす条件と判定できないときは回すこと・受け入れる限界 |
| なぜ画面を触る PR の確認を汎用スキル `ui-review` にしたかを知る | [adr/DOC-2611040233_ui-review-skill.md](adr/DOC-2611040233_ui-review-skill.md) | 既存の画面レビューの下敷きと不採用の理由・リポ側の入口の形・レビュー役専用の確認役ペイン |
| なぜ `ocw-meter` の ingest を statusLine から自動で走らせるようにしたかを知る | [adr/DOC-2611010254_auto-ingest.md](adr/DOC-2611010254_auto-ingest.md) | statusLine 起点・間隔・ロック・`quota.sample` への影響の実測と、hook / OS のスケジューラを採らなかった理由 |
| なぜ AI の言葉の癖を、基準の文書・指示文・読まれる文書の書き直しで抑え、モデルの文脈判定で測るようにしたかを知る | [adr/DOC-2611172307-a_言葉の基準と計測の方法.md](adr/DOC-2611172307-a_言葉の基準と計測の方法.md) | 正規表現の hook・語のリスト・毎ターンの再注入を採らなかった理由、Codex・OpenCode に届く範囲、基準値の測り方 |
| なぜスキルを複数の AI エージェントへ配るようにしたかを知る | [adr/DOC-2608272128_skills-multi-agent-distribution.md](adr/DOC-2608272128_skills-multi-agent-distribution.md) | `skills/` の切り出し・配布先エージェントの決め方・却下した案 |
| なぜ Codex / OpenCode のグローバル指示を `claude/CLAUDE.md` から配るようにしたかを知る | [adr/DOC-2609072334_codex-opencode-global-instructions-distribution.md](adr/DOC-2609072334_codex-opencode-global-instructions-distribution.md) | `codex/` `opencode/` の新設・単一ソース symlink 方式・却下した案 |
| なぜ git 操作の許可ポリシーを今の形にしたかを知る | [adr/DOC-2609121719_git-operation-permission-policy.md](adr/DOC-2609121719_git-operation-permission-policy.md) | `main`/`master` へのマージだけを人間に残す線引きと、PreToolUse フックの担保範囲を `gh pr merge` の base 判定1点に絞った決定、却下した案 |
| なぜ `permissions.ask` / `deny` を配らず、`main`/`master` への push と秘密ファイルをフックで見るのかを知る | [adr/DOC-2612140118_permission-rules-to-hooks.md](adr/DOC-2612140118_permission-rules-to-hooks.md) | フックの `ask` と `allow` の実測、`allow` の範囲、`secret-guard.sh` の守る範囲、素通りする形 |
| なぜ人格のパーソナライズをマシンローカルな固定パスへ切り出したかを知る | [adr/DOC-2609162327_claude-md-machine-local-tone.md](adr/DOC-2609162327_claude-md-machine-local-tone.md) | `CLAUDE.machine.md` の固定パス実体・「定義元を指す」ベース文言・エージェント別の読み込み手段（Claude Code の `@import` / OpenCode の `instructions` / Codex の連結生成）の決定と、却下した案 |
| なぜ repo-baseline に Ruby の既定（RSpec・厳しめの RuboCop）を持たせたかを知る | [adr/DOC-2610110216_ruby-defaults-in-repo-baseline.md](adr/DOC-2610110216_ruby-defaults-in-repo-baseline.md) | Ruby のときだけ生成する質問の形（`language`）・`.rubocop.yml` を自己完結で持つ理由と写さなかったもの・`TargetRubyVersion` を `.ruby-version` から推定させる決定・lint/test フックの `files:`・既存ファイルを上書きしない扱い・道具のテストを minitest のままにする理由と、却下した案 |
| repo-baseline で `copier update` を使えるようにした理由と、旧形で撒いたリポジトリの移行（橋渡しのコミット）を知る | [adr/DOC-2610110435_copier-root-entry.md](adr/DOC-2610110435_copier-root-entry.md) | ルートの `copier.yml` + `_subdirectory`・撒く元の推奨・`_src_path` を伏せない理由・タグの扱い・確かめた結果 |
| `ocw -H` のワークスペースを Herdr のワークツリーグループに乗せる方式と、傘単位にまとめられない理由を知る | [adr/DOC-2610111932_herdr-worktree-group.md](adr/DOC-2610111932_herdr-worktree-group.md) | 使い捨ての別セッションでの実測（リンク済みワークツリーは親になれない・並びは作成順・`worktree remove` はチェックアウトを消す等）・方式 A〜D の比較・推奨と、孫3 での実装上の決定（§4.1） |
| 傘の司令官が自分自身の文脈を縮める手段（自ペインへの `/compact`・閾値の引き下げ・`/clear`）と、auto mode で人間が打つ必要がある理由を知る | [adr/DOC-2610130834_commander-self-compact.md](adr/DOC-2610130834_commander-self-compact.md) | 自セッションを被験体にした `/compact` の実測（コマンドとして実行される・cron は残る・文脈 10.5 万→会話 5.9k・約33秒・自動再開しない）、分類器の拒否2件、(b)(c) の比較、孫4 がスキルに書く要点 |
| 傘の司令官が区切りで自分を compact する仕組み（専用コマンド `ocw self-compact`・絞った allow ルール・毎回行い 150k 以下は除く判断）と、未検証の点・確かめ方を知りたい | [adr/DOC-2610130913_commander-auto-compact.md](adr/DOC-2610130913_commander-auto-compact.md) | 宛先を `$HERDR_PANE_ID` に固定した理由、ルールを `herdr agent prompt` 全般にしなかった理由、閾値の損益見積もり、ADR DOC-2610130834 との関係、マージ・デプロイ後に司令官が確かめる手順 |
| 司令官が自己 compact を見送ったあと、どう拾い直すか（保留の印の置き場・再判断の場所）を知りたい | [adr/DOC-2610140044_commander-compact-carryover.md](adr/DOC-2610140044_commander-compact-carryover.md) | 見送りが流れた2件の原因、印を計画書に書かない理由、再判断を cron の tick と人間の返答処理に絞った理由 |
| 実装の孫が区切り（レビューを依頼した直後）で自分を compact する条件（閾値 200k・復帰メモ・使えないときは何もしない）を知りたい | [adr/DOC-2610131214_implementer-compact.md](adr/DOC-2610131214_implementer-compact.md) | 区切りを2つに絞った理由、閾値を 200k にした試算の根拠、レビュワーを除く理由、復帰メモの中身、却下した案 |
| 実装の孫が実装の途中（検証が通ってコミットした直後）でも自分を compact する条件と、品質低下の測り方を知りたい | [adr/DOC-2610142337_implementer-midway-compact.md](adr/DOC-2610142337_implementer-midway-compact.md) | ADR DOC-2610131214 の「途中では行わない」を覆した範囲、区切り・回数上限・実装途中用の復帰メモ、レビューの投稿数・指摘数で測る方法と再考の目安、却下した案 |
| self-compact の閾値を claude-ds のときだけ 150k に下げ、回数の上限を増分制に置き換えた経緯と DeepSeek の実測を知りたい | [adr/DOC-2611032102_self-compact-rules-revision.md](adr/DOC-2611032102_self-compact-rules-revision.md) | 閾値別・回数の扱い別の費用の試算、ADR DOC-2610142337 の §2.2・§2.3 を置き換えた範囲、Claude の会話に効く範囲（増分制だけ）、却下した案 |
| `ocw -H` で起動する claude の会話タイトルを herdr のラベルと揃えた理由と名前の形を知る | [adr/DOC-2610111939_ocw-session-name.md](adr/DOC-2610111939_ocw-session-name.md) | `--label`・`"<ラベル> / <役割>"` の名前・claude のときだけ足す判定・日本語名での `SendMessage` と宛先解決の実測・却下した案 |
| `ocw -H` がエージェントを要るペインだけ起動する理由と、後から起動する `ocw agent` の方式を知る | [adr/DOC-2610112129_ocw-lazy-agents.md](adr/DOC-2610112129_ocw-lazy-agents.md) | ペインは全部作りエージェントの起動だけ遅らせる決定・起動行を git dir に残す方式と却下した案・pr-review-loop / `/finalize` の使い方・別セッションでの実測 |
| 旧形で撒いたリポジトリ（3リポ）を `copier update` できる形へ移す | [reference/DOC-2610110507_repo-baseline旧形からの移行手順.md](reference/DOC-2610110507_repo-baseline旧形からの移行手順.md) | 橋渡しのコミットの手順・リポジトリごとの撒いた版と `language` の答え方・衝突しやすいファイル・namecheck |
| なぜ他人の PR 群のレビューと自分の PR 群のレビュー依頼を今のスキル構成にしたかを知る | [adr/DOC-2609270420_multi-repo-pr-review-skills.md](adr/DOC-2609270420_multi-repo-pr-review-skills.md) | `pr-group-review`（レビュワー用）と `pr-group-request`（依頼者用）の線引き・レビュー状態の置き場所・自己完結 HTML のまとめ・COMMENT のみの投稿と権限に止められたときの振る舞いの決定と、却下した案 |
| なぜ複数リポにまたがる作業の入口と傘の進め方を今の形にしたかを知る | [adr/DOC-2610081412_cross-repo-task-intake.md](adr/DOC-2610081412_cross-repo-task-intake.md) | 入口スキル `task-intake` の判断の3軸と振り分け・司令官の置き場・リポ間の役割分担・軽いハンドオフ・複数リポの傘（他リポの孫は既定ブランチへ PR しマージは人間）の決定と、却下した案 |
| なぜ既定ブランチへのマージを、リポごとの宣言があるときだけ AI に任せるようにしたかを知る | [adr/DOC-2611261545_default-branch-merge-opt-in.md](adr/DOC-2611261545_default-branch-merge-opt-in.md) | 宣言（`.claude/pr-review.yml` の `default_branch_merge: auto`）の書き場所と読む版・自動マージの条件・マージする主体・フックの新しい判定表と `timeout` の配分・却下した案 |
| machine 設定の `hooks` が配布物の `hooks` にどう合わさるか（連結され、machine 設定からは外せない）とその理由を知る | [adr/DOC-2612102046_machine-hooks-concat.md](adr/DOC-2612102046_machine-hooks-concat.md) | 連結の規則（イベントごと・重複除去）、`git-guard.sh` が消えた不具合（issue #117）、却下した案 |
| なぜ孫の PR を承認後も孫がマージせず、傘の司令官がマージするようにしたかを知る | [adr/DOC-2610130212_commander-merges-grandchildren.md](adr/DOC-2610130212_commander-merges-grandchildren.md) | `pr-review-loop` がどの PR もマージしない形・司令官のマージ条件・巡回 cron を30分にした理由・ADR DOC-2609121719 との関係 |
| `ocw-meter` のイベントスキーマを調べる | [reference/DOC-2608021229-c_ocw-meterイベントスキーマ.md](reference/DOC-2608021229-c_ocw-meterイベントスキーマ.md) | 全 event_type・全フィールド・費用計算式の一次情報源 |
| iPhone から Herdr の会話を承認する環境の導入・停止・失くしたときの手順を知る | [reference/DOC-2612141353_iphone-access-setup.md](reference/DOC-2612141353_iphone-access-setup.md) | Tailscale・WSL の `sshd`・Heeler の手順 |
| iPhone からの経路を SSH と Heeler にする理由と試験の結果（未確定）を知る | [adr/DOC-2612141353-a_iphone-ssh-route.md](adr/DOC-2612141353-a_iphone-ssh-route.md) | 届く範囲・引き受けるリスク・未確認の範囲 |
| Herdr を更新する手順と、Muse の会話を開き直す手順を知る | [reference/DOC-2612220955_herdr更新とMuseの会話の復帰手順.md](reference/DOC-2612220955_herdr更新とMuseの会話の復帰手順.md) | 控え・更新・開き直し・元の版への戻し方 |
| 再起動のあとの Muse の会話の復帰を Herdr に任せる理由と試験の結果を知る | [adr/DOC-2612220956_muse-restore-after-reboot.md](adr/DOC-2612220956_muse-restore-after-reboot.md) | 必要な Herdr の版・戻らない場合・却下した案 |
| LLM費用のベースラインを測る手順を知る | [reference/DOC-2608021229-b_LLM費用観測ベースライン計測手順.md](reference/DOC-2608021229-b_LLM費用観測ベースライン計測手順.md) | 実PR 5〜10本での計測手順 |
| Claude の使用量を実ログから測る手順と、どこを削れるかの調査結果を知る | [reference/DOC-2610130216_使用量の測り方と削りどころの調査結果.md](reference/DOC-2610130216_使用量の測り方と削りどころの調査結果.md) | 集計スクリプト（`docs/adr/probes/usage-diet/`）の使い方・役割別の費用・キャッシュ切れ・文脈の太り方・compact の試算と、効かないとわかった案、施策の前後比較（2026-10-21 の再測定） |
| 実装の孫の文脈が何で膨らむか（ツール結果の内訳・出力トークンの寄与）と、大きい出力の作法の根拠・置き場を知る | [reference/DOC-2610142335_実装の孫の文脈の内訳調査.md](reference/DOC-2610142335_実装の孫の文脈の内訳調査.md) | 集計スクリプト（`docs/adr/probes/context-bloat/` の `tools.py` / `share.py`）・Bash の先頭語別とサイズ別の分布・作法の中身と置き場・入れなかった場所 |
| Figma プラグイン（`figma@synced`）をユーザー全体で止めてリポごとに有効にできるかの検証結果を知る | [reference/DOC-2610150527_Figmaプラグインの有効範囲の検証.md](reference/DOC-2610150527_Figmaプラグインの有効範囲の検証.md) | 設定の階層ごとの実測表・実 `$HOME` を触らない確かめ方・machine 設定のマージ結果・実機で止める順序 |
| AI の言葉の悪癖（正規表現で数えた、和語に開いた言い換えと全面禁止の宣言）の計測方法と現状の値、モデル判定の基準値と読まれる頻度、抑える仕組みの候補の比較（正規表現の hook の推奨は取り下げ）を知る | [reference/DOC-2611172119_言葉の悪癖を抑える仕組みの調査結果.md](reference/DOC-2611172119_言葉の悪癖を抑える仕組みの調査結果.md) | 集計スクリプト（`docs/adr/probes/wording-habits/wh.py`）の使い方・4週間の現状の値・hooks など候補ごとの効果と副作用・Stop hook 試作の試験結果・取り下げた推奨案・指示文で抑える外部の事例・再注入の試算・モデル判定の基準値（§9） |
| 傘ブランチの計画を確認する | [planning/](planning/) 配下の各計画書 | 進行中・完了した傘ブランチの計画書 |
| このリポジトリの AI 支援基盤を他のリポジトリへ配布する | [../templates/repo-baseline/README.md](../templates/repo-baseline/README.md) | copier テンプレート。dotfiles 本体とは独立・自己完結 |

## フォルダ構成

| フォルダ | 役割 |
|---|---|
| `design/` | 設計書・仕様・規約。**実装の指針となる規範**（「〜する」「〜しない」）を記す現役の文書 |
| `adr/` | **Architecture Decision Record** — 実測・調査結果に基づいて確定した技術的決定の記録。一度確定した決定の経緯を後から追うための文書。原則変更しない（新しい決定は新しい ADR を追加する）。決定の根拠となった実測用スクリプト等は `adr/probes/` のようなサブディレクトリに置く |
| `reference/` | **運用中に繰り返し引く文書** — 一度作って終わりではなく、日々の運用・デバッグ・拡張のたびに開く文書（イベントスキーマ、計測手順等）。man page 的な位置づけ。確定した仕様の**事実の記録**（「〜である」）を記す調べ物用の文書で、design/ のような行動規範は含まない |
| `planning/` | **傘ブランチ計画書** — 傘ブランチ着手時に書く、目的・調査結果・設計・孫ブランチ分割・実装完了条件をまとめた文書。傘のマージが完了すると現役の指針ではなく歴史的記録になる（現在の実装がどうなっているかは常にコードと reference/ を見る） |
| `archive/` | 過去の経緯・履歴。現在の開発判断には使わない |

4つの現役フォルダの使い分け:

- **`design/` と `adr/` の違い**: どちらも「決定・規範」を記しますが、`design/` は今も従うべき**現在進行形のルール**（コードを書く・PR を出すときに参照し、変わりうる）です。`adr/` は**過去に確定した1回きりの技術選定の記録**（実測・調査結果に基づき、原則変更しない。新しい決定は新しい ADR を追加する）です
- **`design/` と `reference/` の違い**: `design/` はコードを書く・PR を出すときに**従うべきルール**を書く場所、`reference/` は「このコマンドのオプション一覧」「このイベントのフィールド一覧」のように、**すでに確定している仕様を調べるための記述**を書く場所です。迷ったら「読んだ人の行動を変えるか」を基準にし、変えるなら `design/`、変えず事実を確認するだけなら `reference/` に置きます
- **`adr/` と `reference/` の違い**: `adr/` は「なぜその方式に決めたか」という**決定の経緯**を記録し、`reference/` は「その結果として今の仕様がどうなっているか」という**現在の事実**を記録します。実装が変わっても ADR は書き換えず、reference/ を更新します
- **`planning/` と他フォルダの違い**: `planning/` は傘ブランチ単位の**計画と経緯**の記録です。傘の完了後は歴史的記録として残り、現在の設計判断の根拠が知りたい場合は `design/` や `adr/` を、現在の仕様を調べたい場合は `reference/` を見てください

> **注**: `docs/` 直下には索引（本ファイル）のみを置き、それ以外の文書は `design/` `adr/` `reference/`
> `planning/` `archive/` のいずれかに配置します。`archive/` は現時点で対象文書が無く空のため、
> ディレクトリ自体は作っていません（git は空ディレクトリを追跡できません）。該当する文書ができた時点で
> 作成してください。

## 全 DOC-ID 索引

### design/ — 設計書・仕様・規約

| DOC-ID | ファイル | 概要 |
|---|---|---|
| DOC-2608020715 | [プルリクエストの作法.md](design/DOC-2608020715_プルリクエストの作法.md) | PR説明文の構成・コメントのプレフィクス・ブランチ構成の規約 |
| DOC-2608020715-a | [シェルスクリプトコーディング方針.md](design/DOC-2608020715-a_シェルスクリプトコーディング方針.md) | POSIX sh / bash の使い分け・bashism・エラーハンドリングの規約 |
| DOC-2608020715-b | [テスト方針.md](design/DOC-2608020715-b_テスト方針.md) | 実 HOME を汚さずにデプロイを検証する方法の定義 |
| DOC-2610150520 | [コミット前の必須ステップ.md](design/DOC-2610150520_コミット前の必須ステップ.md) | pre-commit フックの内訳・各スモークテストの対象と実行条件・DOC-ID 採番の手順 |
| DOC-2610150520-a | [テストを足す判断基準.md](design/DOC-2610150520-a_テストを足す判断基準.md) | テストを足す・直す・レビューするときの risk-based な判断基準 |
| DOC-2610150520-b | [デプロイの仕組み.md](design/DOC-2610150520-b_デプロイの仕組み.md) | 配布実体（世代 + `current`）・状態ファイル・symlink の退避・claude の例外・uninstall の後片付け |
| DOC-2610150520-c | [実装時の注意.md](design/DOC-2610150520-c_実装時の注意.md) | 新ツール・スキル・配布先の追加時の追従箇所・DOC-ID 言及の規約・テスト方針3箇所の関係 |
| DOC-2610150522 | [AGENTS.mdの芯と詳細の分け方.md](design/DOC-2610150522_AGENTS.mdの芯と詳細の分け方.md) | `AGENTS.md` を毎回要る芯と作業のときだけ読む詳細に分ける方針・他リポへの適用手順・効果の測り方 |

### adr/ — Architecture Decision Records

| DOC-ID | ファイル | 概要 |
|---|---|---|
| DOC-2608021229 | [llm-cost-observability-collection-method.md](adr/DOC-2608021229_llm-cost-observability-collection-method.md) | LLM費用・Claude利用枠の収集方式決定。孫0のfeasibility probe実測結果（transcriptのmessage.id重複問題、statusLineのrate_limits取得可否、Herdrのrole↔session紐付け等）に基づき、「事後読み取り + 軽量イベント刻み」方式を確定した（旧ID: `ADR-001`） |
| DOC-2608040229 | [deploy-distribution-method.md](adr/DOC-2608040229_deploy-distribution-method.md) | dotfiles の配布方式の決定。作業ツリーへの直接 symlink をやめ、世代ディレクトリ + `current` シンボリックリンクによる配布実体を1段挟む方式を採用した。実体コピー配布・世代を持たない方式・警告のみの最小案などの却下理由も記録 |
| DOC-2608062258 | [ocw-worktree-naming-and-layout.md](adr/DOC-2608062258_ocw-worktree-naming-and-layout.md) | `ocw` のワークツリー命名とリポジトリレイアウトの外部化の決定。`ai/` 接頭辞の廃止、スラッシュ入りブランチ名のネストディレクトリ化、git config `ocw.*` によるフルパス雛形1本でのレイアウト表現、squash マージ検出を含むマージ済み判定の再定義を確定した。フラット化・enum によるレイアウト表現・`gh` 依存の判定などの却下理由も記録 |
| DOC-2608272128 | [skills-multi-agent-distribution.md](adr/DOC-2608272128_skills-multi-agent-distribution.md) | スキルの配布方式の決定。`claude/skills/` を `skills/` へ切り出して独立したツールとし、Claude Code だけでなく Codex・OpenCode のスキルディレクトリへも同じ実体を symlink する方式を採用した。3者が同じ SKILL.md 形式を読むという実機調査が根拠。`claude/deploy.sh` の拡張・スキルごとの配布先指定などの却下理由も記録 |
| DOC-2609072215 | [ai-to-ai-messaging-channel.md](adr/DOC-2609072215_ai-to-ai-messaging-channel.md) | AI間（司令官／実装AI／レビューAI）の受け渡しの決定。`herdr pane run` キーストローク注入一本から、相手が Claude Code だと判別できるときは `SendMessage` を使い、そうでなければ従来手順へ落ちる二段構えへ変更した。`herdr pane list` の `agent_session.value` から `~/.claude/sessions/` を引いて宛先セッション名を解決する橋渡し手順の実測と、ADR DOC-2608272128 §2.4（エージェント非依存の原則）に対する但し書きの位置づけを記録。2026-10-11 改訂で、フォールバックを herdr 0.9.0 の `herdr agent prompt` に置き換えた実測と、主経路へ昇格させなかった理由を追記 |
| DOC-2609072334 | [codex-opencode-global-instructions-distribution.md](adr/DOC-2609072334_codex-opencode-global-instructions-distribution.md) | Codex / OpenCode のグローバル指示ファイル配布方式の決定。新しいツールディレクトリ `codex/` `opencode/` を追加し、それぞれの `deploy.sh` が `claude/CLAUDE.md` を単一ソースとして symlink する方式を採用した。`~/.codex/AGENTS.md` が既に同一内容を手作業で複製していた事実を出発点に、内容の複製・ファイルの物理移動を却下した理由を記録 |
| DOC-2609121719 | [git-operation-permission-policy.md](adr/DOC-2609121719_git-operation-permission-policy.md) | git 操作の許可ポリシーの決定。PreToolUse フック（`claude/hooks/git-guard.sh`）が担保するのは「`gh pr merge` の base が `main`/`master` なら deny」の1点だけで、判定できない入力には何も言わない。base が PR 側の属性でコマンド文字列に現れずグロブで表現できないという実測結果、`main`/`master` への `git push` を `permissions.ask` のグロブへ寄せた理由、`chmod`/`rm -r` を狭い `permissions.allow` へ移した理由、`--dangerously-skip-permissions` 相当への逃げ道を却下した理由を記録。**2026-09-13 改訂**: 「判定できない入力は必ず `ask` に倒す」という初版（PR #94）の fail-safe が `cd <repo> && git status` のような読み取り専用コマンドまで止め、承認ダイアログを減らす目的と逆の結果を出したため破棄した経緯も記録。**DOC-2612140118 で一部置き換え**: `main`/`master` への `git push` は `permissions.ask` でなく `git-guard.sh` が判定する |
| DOC-2611261545 | [default-branch-merge-opt-in.md](adr/DOC-2611261545_default-branch-merge-opt-in.md) | 既定ブランチへのマージを、リポごとの宣言（opt-in）があるときだけ AI に任せる決定。DOC-2609121719 の §1 の線引きと §3.1 の保護ブランチの行を、宣言のあるリポに限って拡張。宣言は `.claude/pr-review.yml` の `default_branch_merge: auto` をリモートの base の版から読み、フックは保護ブランチ向きのとき宣言を確認して（失敗は deny）allow を返す。承認と CI はスキル側の責務のまま |
| DOC-2609162327 | [claude-md-machine-local-tone.md](adr/DOC-2609162327_claude-md-machine-local-tone.md) | 人格のパーソナライズ設定（口調など）のマシンローカル化の決定。`claude/CLAUDE.md` の直書き文言を、世代を経由しない固定パス実体 `CLAUDE.machine.md` へ切り出し、ベースは「定義元を指す」`@~/.claude/CLAUDE.machine.md` import だけを持つ形にした。OpenCode は `opencode.json` の `instructions` から同じ実体を直接参照し、Codex はファイル取り込み手段が無いため `claude/CLAUDE.md` + `CLAUDE.machine.md` を連結生成した実ファイル（`<prefix>/codex/AGENTS.md`）へ切り替えた。エージェントごとに異なる読み込み手段の実測、Claude Code の `@import` 実機解決が未検証である旨、`CLAUDE.local.md` 命名・相対 import・3エージェント共通の連結生成を却下した理由を記録 |
| DOC-2609270420 | [multi-repo-pr-review-skills.md](adr/DOC-2609270420_multi-repo-pr-review-skills.md) | 複数リポにまたがる PR 群のレビュー作法を2スキルに分ける決定。他人の PR 群をレビュワーとしてレビューする `pr-group-review`（修正・push・本文の書き換え・APPROVE / REQUEST_CHANGES をしない）と、自分の PR 群のレビュー依頼を準備する `pr-group-request` の線引き、`pr-review-loop` と別物にする理由、レビュー状態（仕事の記録）をどのリポにも置かず `PR_GROUP_REVIEW_DIR`（既定 `~/work/reviews`）配下に `git init` する置き場所、単体 PR を「1本だけの PR 群」として扱うこと、自己完結 HTML のまとめ、下書き→人間の確認→COMMENT 投稿（2段投稿・投稿直前の head / hunk 確認・権限に止められたら許可を得て AI が投稿）、blocking の表示と書式を投稿先ルールに委ねること、共通の参照文書の置き場所、手動起動の追いレビューを記録。9リポ18本のレビュー実測（列挙漏れ・重大指摘の大半が順序と手作業）と、artifact・自動追いレビュー・スクリプトを人間に渡す案などの却下理由も記録 |
| DOC-2610081412 | [cross-repo-task-intake.md](adr/DOC-2610081412_cross-repo-task-intake.md) | 製品リポと分析リポをまたぐ作業の入口と複数リポ対応の傘の決定。ワークフロー本体を dotfiles に置き分析リポには記録規約だけを置くこと、入口スキル `task-intake` の判断の3軸（またがるリポ・規模・司令官の置き場）と振り分け表、司令官を「問いと結論が載るほうのリポ」に置く規則、ツール本体／実行履歴／結論の置き場を分ける役割分担と双方向リンク、PR 1本規模の軽いハンドオフを `task-intake` に含めること、複数リポの傘（傘は司令官のリポにだけ立てる・他リポの孫は既定ブランチから切り既定ブランチへ PR しマージは人間・副傘は例外・進捗テーブルの「リポ」列と後方互換・他リポの孫の検証を司令官がしない理由）、`ocw` をカレントディレクトリ解決のまま変えない根拠、配布物 `claude/CLAUDE.md` の書き換えを人間の承認後にすることを記録。製品のモデル乗り換え評価の例を当てはめた検証と、分析リポに置く案・軽いハンドオフを別スキルや2本立てにする案・常に副傘を立てる案・`ocw -C` 案の却下理由も記録 |
| DOC-2610110216 | [ruby-defaults-in-repo-baseline.md](adr/DOC-2610110216_ruby-defaults-in-repo-baseline.md) | repo-baseline テンプレートに Ruby のリポジトリ向けの既定（RSpec・厳しめの RuboCop）を持たせた決定。質問 `language`・`.rubocop.yml` の自己完結・`TargetRubyVersion` の推定・フックの `files:`・`_skip_if_exists`・道具のテストを minitest のままにする理由と、却下した案を記録 |
| DOC-2610110435 | [copier-root-entry.md](adr/DOC-2610110435_copier-root-entry.md) | repo-baseline の `copier.yml` をリポジトリのルートに置き `copier update` を使えるようにした決定。撒く元の推奨・`_src_path` を伏せない・旧形からの移行（橋渡しのコミット）を記録 |
| DOC-2610111932 | [herdr-worktree-group.md](adr/DOC-2610111932_herdr-worktree-group.md) | `ocw -H` のワークスペースを Herdr のワークツリーグループに乗せる方式の決定。別セッションでの実測に基づき、傘単位（孫を傘の子にする）は Herdr の仕様上できないこと、リポ単位のグループ＋ラベルの工夫を推奨すること、ルートペインの環境変数（シェルへ `export`）・`already_open` で止める・`--trust-repository` を付けない決定、片付け・移行の扱いをまとめた（状態: 採用） |
| DOC-2610130834 | [commander-self-compact.md](adr/DOC-2610130834_commander-self-compact.md) | 傘の司令官が自分自身の文脈を縮める手段の調査。自ペインへの `/compact` は herdr 経由でもコマンドとして実行され cron も残るが、auto mode の分類器（`[Tmux Self Drive]`）により AI 自身は送れず人間が打つ形になること、自動 compact の閾値の調整、`/clear` の机上比較、孫4 がスキルに書く要点をまとめた（状態: 調査完了） |
| DOC-2610111939 | [ocw-session-name.md](adr/DOC-2610111939_ocw-session-name.md) | `ocw -H` が各ペインの claude を `--name "<ラベル> / <役割>"` で起動し Claude アプリの会話タイトルを herdr のラベルに揃えた決定。実測（日本語名の `SendMessage`・宛先解決）と却下した案を記録 |
| DOC-2610130212 | [commander-merges-grandchildren.md](adr/DOC-2610130212_commander-merges-grandchildren.md) | 孫の PR は承認されてもマージせず傘の司令官がマージする決定。`pr-review-loop` はどの PR もマージしない・司令官のマージ条件・巡回 cron 30分・ADR DOC-2609121719 との関係 |
| DOC-2610130913 | [commander-auto-compact.md](adr/DOC-2610130913_commander-auto-compact.md) | 傘の司令官が区切りで専用コマンド `ocw self-compact`（自ペイン固定で `/compact` を送り、compact の完了後に続きを促す1通をバックグラウンドの監視が送る）により自分を compact する決定。`Bash(ocw self-compact *)` だけを許す allow ルール、毎回行い 150k 以下は除く閾値の見積もり、ADR DOC-2610130834 との関係、ルールが分類器に勝つかは未検証・監視による復帰は実機で1回確認済みであることとマージ後の確かめ方を記録 |
| DOC-2610140044 | [commander-compact-carryover.md](adr/DOC-2610140044_commander-compact-carryover.md) | 司令官が自己 compact を見送ったとき、リポ外の保留の印を置いて cron の tick と人間の返答処理で再判断する決定。印を計画書に書かない理由と却下案を記録 |
| DOC-2610131214 | [implementer-compact.md](adr/DOC-2610131214_implementer-compact.md) | 実装の孫がレビューを依頼した直後の区切り（PR 提出後・再レビュー依頼後）で `ocw self-compact` により自分を compact する決定。閾値 200,000（試算で純削減が最大）、実装の途中・承認後・レビュワーでは行わない、復帰メモはレビュー待ち（Phase 3）に戻す、使えないときは提案もせず何もしない（状態: 決定） |
| DOC-2610142337 | [implementer-midway-compact.md](adr/DOC-2610142337_implementer-midway-compact.md) | 実装の孫が実装の途中（検証が通ってコミットした直後）でも、閾値 200,000 超なら自己 compact する決定。ADR DOC-2610131214 の「途中では行わない」のうち PR を出す前の実装だけを覆す。1 PR につき多くて 3 回、実装途中用の復帰メモ、レビューの投稿数・指摘数で品質低下を測る方法と再考の目安（状態: 決定） |
| DOC-2611032102 | [self-compact-rules-revision.md](adr/DOC-2611032102_self-compact-rules-revision.md) | self-compact の閾値を claude-ds のときだけ 200k から 150k に下げ、実装途中の回数の上限（1 PR につき多くて 3 回）を増分制（前回から +100k）に置き換える決定（増分制は Claude の会話にも効く）。ADR DOC-2610142337 の §2.2・§2.3 を置き換える。DeepSeek の実測、Claude の会話に効く範囲（増分制だけ）、却下した案（状態: 決定）。Claude 側の効きは未検証 |
| DOC-2611032100 | [claude-ds-autocompact-window.md](adr/DOC-2611032100_claude-ds-autocompact-window.md) | claude-ds の自動 compact の位置（`CLAUDE_CODE_AUTO_COMPACT_WINDOW`）を 786432 から 233000 へ下げた決定。DeepSeek の実測（費用の約8割が文脈 10万超の呼び出し）と、self-compact より後に来る安全網としての位置づけ、却下した案（状態: 決定） |
| DOC-2611032105 | [ui-checker-pane.md](adr/DOC-2611032105_ui-checker-pane.md) | UI の見た目の確認を、サブエージェントではなく別ペインの確認役に頼む `ocw checker` を足した決定。背景・渡すものを固定する理由・却下した案（状態: 決定） |
| DOC-2610142359 | [implementer-compact-reminder-hook.md](adr/DOC-2610142359_implementer-compact-reminder-hook.md) | 実装の孫の文脈が 200k を超えたら、区切りでの `ocw self-compact` の判断を促す一文を差し込む PostToolUse フック（`claude/hooks/compact-reminder.sh`）の決定。`OCW_ROLE=implementer` だけに効かせ、compact は打たず、transcript の末尾だけを読み、超えた最初の 1 回と 50k 増えるごとに間引く（のち区切りのツール呼び出しで1区切り1回の再掲を追記）。判定できないときは黙る。実機で `additionalContext` が届くかは未検証として記録 |
| DOC-2610200218 | [reviewer-fresh-each-round.md](adr/DOC-2610200218_reviewer-fresh-each-round.md) | 再レビューのたびにレビュワーの会話を新しくし、読み方の作法をレビュー指示に足す（`pr-review-loop`） |
| DOC-2610310237 | [quota-per-pct-estimate.md](adr/DOC-2610310237_quota-per-pct-estimate.md) | 週の上限の 1% あたりのトークンを推定する方法・「測れない」の基準・誤差の要因（`ocw-meter report --quota-per-pct`） |
| DOC-2611010251 | [transcript-retention-days.md](adr/DOC-2611010251_transcript-retention-days.md) | Claude Code の transcript の保持期間 `cleanupPeriodDays` を 90 日にした決定。ingest 前に transcript が消えた欠落の仕組み・自動の取り込みの「保険」である理由・ディスク使用量の実測と 30/90/180/365 の比較・`0` が検証エラーである出典・`settings.machine.json` での上書き |
| DOC-2612050828 | [windows-terminal-appearance.md](adr/DOC-2612050828_windows-terminal-appearance.md) | Windows Terminal の見た目を、`settings.json` の `profiles.defaults` と配色へのマージで配る決定。symlink・JSON フラグメント・手順のみを却下した理由、フォントのユーザー単位インストール、`HOME` を差し替えた実行でスキップする理由 |
| DOC-2612102046 | [machine-hooks-concat.md](adr/DOC-2612102046_machine-hooks-concat.md) | `settings.machine.json` の `hooks` を配布物の `hooks` にイベント名ごとに連結する決定（issue #117）。JSON として等しいエントリは重複させない・machine 設定から配布物のフックを外す手段は作らない・警告だけを出す案と無効化の一覧を用意する案の却下理由を記録 |
| DOC-2612130308 | [grok-muse-settings.md](adr/DOC-2612130308_grok-muse-settings.md) | Grok と Muse の既定の設定とマシン固有の設定を配る決定。Grok は `managed_config.toml` を印つきの実ファイルで書き出し、Muse は `settings.json` に重ねる。確かめた事実と未確認の点、却下した案を記録（§3.3 は DOC-2612171738 で置き換え） |
| DOC-2612130314 | [grok-muse-ingest.md](adr/DOC-2612130314_grok-muse-ingest.md) | `ocw-meter` が Grok と Muse の使用量を `ingest` で取り込み、利用枠を裏で取得する決定。読む場所と数える行、重複の避け方、枠の取得間隔、`report` / `dash` の表示を記録 |
| DOC-2612140118 | [permission-rules-to-hooks.md](adr/DOC-2612140118_permission-rules-to-hooks.md) | 配布する `permissions.ask` / `deny` を無くし、`main`/`master` への `git push` の判定を `git-guard.sh` に（Claude は `ask`、Grok は `deny`）、秘密ファイルの保護を `secret-guard.sh`（`deny`）に移す決定。`allow` を傘のマージの手順の形に限る理由、却下案、弱くなる点。DOC-2609121719 と DOC-2610310315 の一部を置き換える |
| DOC-2612171738 | [muse-personal-instructions.md](adr/DOC-2612171738_muse-personal-instructions.md) | Muse Code にも人格のパーソナライズを、`claude/CLAUDE.md` に `CLAUDE.machine.md` を埋め込んだ生成物（`~/.config/muse/AGENTS.md` からの symlink）で届ける決定。Muse 1.5.0 で確かめた読み込みの挙動（置き換え・`@` 非展開・追加の置き場なし）、Codex と同じ方式にした理由、却下案。DOC-2612130308 §3.3 を置き換える |
| DOC-2612141353-a | [iphone-ssh-route.md](adr/DOC-2612141353-a_iphone-ssh-route.md) | iPhone からの承認と状況確認を Tailscale 経由の SSH と Heeler で行う決定の案（未確定） |
| DOC-2612220956 | [muse-restore-after-reboot.md](adr/DOC-2612220956_muse-restore-after-reboot.md) | 再起動のあとの Muse の会話の復帰を Herdr 0.9.2 以降に任せ、dotfiles では作らない決定 |

### planning/ — ロードマップ・計画

| DOC-ID | ファイル | 概要 |
|---|---|---|
| DOC-2607281430 | [ai-housekeeping_計画.md](planning/DOC-2607281430_ai-housekeeping_計画.md) | dotfiles リニューアル計画（傘 `ai/housekeeping`、全孫マージ済） |
| DOC-2607291400 | [ai-dotfiles-add-tools_計画.md](planning/DOC-2607291400_ai-dotfiles-add-tools_計画.md) | 自作ツールの dotfiles への移行計画（傘 `ai/dotfiles-add-tools`、全孫マージ済） |
| DOC-2608020558 | [repo-baseline_計画.md](planning/DOC-2608020558_repo-baseline_計画.md) | AI エージェント支援基盤の整備と汎用テンプレート化の傘ブランチ計画書（傘 `ai/repo-baseline`） |
| DOC-2608021229-a | [ai-llm-cost-observability_計画.md](planning/DOC-2608021229-a_ai-llm-cost-observability_計画.md) | LLM費用・Claude利用枠の観測基盤（`ocw-meter`）構築計画（傘 `ai/llm-cost-observability`、全孫マージ済。旧ID: `DOC-003`） |
| DOC-2608040234 | [ai-deploy-stability_計画.md](planning/DOC-2608040234_ai-deploy-stability_計画.md) | デプロイ配布方式の安定化の傘ブランチ計画書（傘 `ai/deploy-stability`）。ADR DOC-2608040229 で確定した配布実体方式を6本の孫へ分解したもの |
| DOC-2608062259 | [ai-ocw-naming-and-layout_計画.md](planning/DOC-2608062259_ai-ocw-naming-and-layout_計画.md) | `ocw` のワークツリー命名とリポジトリレイアウト外部化の傘ブランチ計画書（傘 `ai/ocw-naming-and-layout`）。ADR DOC-2608062258 で確定した方式を4本の孫へ分解したもの |
| DOC-2608081456 | [ocw-meter-accuracy_計画.md](planning/DOC-2608081456_ocw-meter-accuracy_計画.md) | `ocw-meter` の計測精度是正の傘ブランチ計画書（傘 `ocw-meter-accuracy`）。実ストア突合で判明した6件の計測ズレ（ingest 欠測・費用メトリクスの空洞化・帰属不能・テストによるストア汚染・価格表のズレ・退避キャッシュのプルーニング漏れ）を6本の孫へ分解したもの |
| DOC-2609031400 | [ocw-pane-roles-and-workspace-labels_計画.md](planning/DOC-2609031400_ocw-pane-roles-and-workspace-labels_計画.md) | `ocw -H` のペイン構成切り替えと Herdr ワークスペースラベル日本語化の傘ブランチ計画書（傘 `ai/ocw-pane-roles`）。commander を省いた2ペインモードの追加、`umbrella-orchestrator` の孫 spawn とラベル付けの更新、スキル文書に残る `ai/` 接頭辞前提の除去を2本の孫へ分解したもの |
| DOC-2609121700 | [autopilot-permissions_計画.md](planning/DOC-2609121700_autopilot-permissions_計画.md) | 傘 autopilot が承認ダイアログで止まる問題を解消する傘ブランチ計画書（傘 `autopilot-permissions`）。「`main`/`master` へのマージは人間、それ以外は AI」という線引きを、許可設定のガードフック・deploy による学習 allow の保全・`AGENTS.md` とテンプレートの文言・配布スキル、無人ペインを止める非 git 操作（`chmod +x` 等）、`settings.machine.json` の発見性の6本の孫へ分解したもの |
| DOC-2609162320 | [local-persona_計画.md](planning/DOC-2609162320_local-persona_計画.md) | 配布される人格のパーソナライズ設定をデプロイ先でローカルにカスタマイズ可能にする傘ブランチ計画書（傘 `local-persona`）。ADR DOC-2609162327 で確定した固定パス実体・「定義元を指す」ベース文言の方式を、Claude Code向けの土台・OpenCode対応・Codexとパーソナライズ編集コマンドの3本の孫へ分解したもの |
| DOC-2609200524 | [doc-id-link-integrity_計画.md](planning/DOC-2609200524_doc-id-link-integrity_計画.md) | `tools/doc-id` の参照書き換え・検証の不具合修正の傘ブランチ計画書（傘 `doc-id-link-integrity`）。未採番文書どうしのリンクを `assign` が壊し `verify` が見逃した不具合を、`assign` の自己参照限定・`docs/` 配下の `spec` 等の走査・`verify` のパス実在確認の3本の孫へ分解したもの |
| DOC-2609270342 | [multi-repo-pr-review_計画.md](planning/DOC-2609270342_multi-repo-pr-review_計画.md) | 複数リポにまたがる PR 群のレビュー作法の傘ブランチ計画書（傘 `multi-repo-pr-review`）。他人の PR 群をレビュワーとしてレビューする `pr-group-review` と、自分の PR 群のレビューを他人に頼む `pr-group-request` の2スキルを、ADR・レビュワー用スキル（共通の参照文書を含む）・依頼者用スキルと相互参照の3本の孫へ分解したもの |
| DOC-2610081409 | [cross-repo-workflow_計画.md](planning/DOC-2610081409_cross-repo-workflow_計画.md) | 製品リポと分析リポをまたぐ作業の入口と複数リポ対応の傘ブランチ計画書（傘 `cross-repo-workflow`）。入口スキル `task-intake`（軽いハンドオフを含む）・`umbrella-handoff` / `umbrella-orchestrator` の複数リポ対応・分析リポ側の記録規約・配布物 `claude/CLAUDE.md` の誘導更新を、ADR を含む5本の孫（うち1本は分析リポの孫）へ分解したもの |
| DOC-2610110122 | [herdr-09-cli-migration_計画.md](planning/DOC-2610110122_herdr-09-cli-migration_計画.md) | 配布スキルを herdr 0.9.0 の CLI へ追随させる傘ブランチ計画書（傘 `herdr-09-cli-migration`）。消えた `herdr wait agent-status` の `herdr agent wait` への置き換え、AI間送信のフォールバックの `herdr agent prompt` への移行、孫から司令官への完了通知、レビュワー再起動の `herdr agent start` への移行の4本の孫へ分解したもの |
| DOC-2610110211 | [ruby-defaults_計画.md](planning/DOC-2610110211_ruby-defaults_計画.md) | Ruby のリポジトリの既定（RSpec・厳しめの RuboCop）を repo-baseline テンプレートとスキルに持たせる傘ブランチ計画書（傘 `ruby-defaults`）。Ruby のときだけ生成する `.rubocop.yml`・RSpec の足場・`files:` 付きのフック、テンプレート自身の `tools/doc-id` を RuboCop に通すこと、道具のテストの形から規約を推測しないことを書くスキルの更新の3本の孫へ分解したもの |
| DOC-2610110426 | [copier-update_計画.md](planning/DOC-2610110426_copier-update_計画.md) | repo-baseline テンプレートで `copier update` を使えるようにする傘ブランチ計画書（傘 `copier-update`）。dotfiles のルートへ `copier.yml` を移して `_subdirectory` でテンプレートの中身を指す入口の移動、スキルの update の手順の書き直し、既に撒いたリポジトリ（3リポ）の移行の手順書の3本の孫へ分解したもの |
| DOC-2611032048 | [ds-cost-down_計画.md](planning/DOC-2611032048_ds-cost-down_計画.md) | claude-ds（DeepSeek）の費用を下げる傘ブランチ計画書（傘 `ds-cost-down`）。自動圧縮の位置の引き下げ・self-compact の規則の見直し・UI 確認役を別ペインにする仕組みと、他リポの孫 |
| DOC-2612130302 | [grok-muse-support_計画.md](planning/DOC-2612130302_grok-muse-support_計画.md) | Grok CLI と Muse Code の使用量を `ocw-meter` で記録し、設定を dotfiles で扱う傘ブランチ計画書（傘 `grok-muse-support`） |
| DOC-2612140110 | [permission-rules-cleanup_計画.md](planning/DOC-2612140110_permission-rules-cleanup_計画.md) | 権限の `ask` / `deny` ルールを配布物から無くし、`main` / `master` への push と秘密ファイルの保護をフックへ移す傘ブランチ計画書（傘 `permission-rules-cleanup`） |

### reference/ — 運用リファレンス

| DOC-ID | ファイル | 概要 |
|---|---|---|
| DOC-2608021229-b | [LLM費用観測ベースライン計測手順.md](reference/DOC-2608021229-b_LLM費用観測ベースライン計測手順.md) | `ocw-meter` 導入後、実PR 5〜10本でLLM費用・Claude利用枠のベースラインを計測する手順書（旧ID: `DOC-004`） |
| DOC-2608021229-c | [ocw-meterイベントスキーマ.md](reference/DOC-2608021229-c_ocw-meterイベントスキーマ.md) | `ocw-meter` が書く全イベント型の恒久リファレンス。共通エンベロープの全フィールド、全 `event_type`、`idempotency_key` の生成規則、費用計算式、`completeness` の判定基準を実データで検証した上でまとめたもの（旧ID: `DOC-005`） |
| DOC-2608040805 | [配布実体運用ガイド.md](reference/DOC-2608040805_配布実体運用ガイド.md) | 世代ディレクトリ + `current` 配布方式の日常運用手順。canonical prefix のディレクトリ構造・manifest の全フィールド・世代確認・ロールバック・dev モードの出入り・リンク切れ対処・旧方式からの移行手順 |
| DOC-2610110507 | [repo-baseline旧形からの移行手順.md](reference/DOC-2610110507_repo-baseline旧形からの移行手順.md) | 旧形（`_commit` 無し・`_src_path` 伏せ）で撒いたリポジトリを `copier update` できる形へ移す手順書。橋渡しのコミット経由の共通手順、3リポごとの撒いた版（V）と根拠・`language` の答え方・衝突しやすいファイル・namecheck・移行の時期、複製での模擬の結果、持ち主の判断を仰ぐ点 |
| DOC-2612141353 | [iphone-access-setup.md](reference/DOC-2612141353_iphone-access-setup.md) | iPhone からの操作の導入・停止・取り外し・端末を失くしたときの手順 |
| DOC-2612220955 | [herdr更新とMuseの会話の復帰手順.md](reference/DOC-2612220955_herdr更新とMuseの会話の復帰手順.md) | Herdr の更新と、Muse の会話の控え・開き直しの手順 |

## 新規ファイル追加時のルール

`docs/` 配下に新しい `.md` ファイルを追加する際は、以下の3ステップを必ず実行してください。
いずれかを省略すると索引から漏れ、発見不能なファイルが生まれます。

1. **DOC-ID の割り当て**: `./tools/doc-id/doc-id assign docs/path/to/new_file.md` を実行する
   （`DOC-DOCID_PLACEHOLDER_<説明的ファイル名>.md` という名前で作成しておけば、
   このコマンドが実際のタイムスタンプへ置換し、リポジトリ内の参照も更新する。
   **プレースホルダを使わずに作ったファイルへ `assign` した場合、改名は行われるが
   既存の参照は更新されないため、`git grep` で旧ファイル名を検索して手作業で直すこと**）
2. **全 DOC-ID 索引への追記**: このファイル（`docs/README.md`）の該当フォルダの表に、
   DOC-ID・ファイル名・1行説明を追記する
3. **フォルダ README への追記**: ファイルを追加したフォルダに `README.md` が存在する場合は、
   その表にも同様に追記する（`design/README.md` など）。`adr/` `planning/` `reference/` には
   現時点で `README.md` を置いておらず、これらの索引はこのファイルの表のみで管理する
   （各フォルダの本数が少なく、専用の索引ファイルを設けるほどの規模になっていないため）

配置先は「フォルダ構成」節の使い分けを参照して `design/` / `adr/` / `planning/` / `reference/` /
`archive/` のいずれかから選んでください。`docs/` 直下には置きません。

### DOC-ID 命名規則

```
DOC-YYMMDDHHMM_<説明的ファイル名>.md
```

- `YYMMDDHHMM` はファイルの作成日時（git 履歴から自動取得される）
- DOC-ID は **不変**。ファイルの移動・リネームがあっても変更しない
- 衝突時は `DOC-YYMMDDHHMM-a`、`DOC-YYMMDDHHMM-b` のようにサフィックスが付与される
- 採番前のファイルは `DOC-DOCID_PLACEHOLDER_<説明的ファイル名>.md` という名前で作成してよい。
  採番ツールがプレースホルダをタイムスタンプに一括置換し、リポジトリ内の参照も同時に更新する
- ADR も含め、`docs/` 配下の全文書がこの形式に統一されています。「ADR であること」は
  `adr/` フォルダへの配置と文書内の見出しで表現し、`ADR-NNN` という別名前空間は使いません

### 検証コマンド

以下のコマンドで検証できます。

```bash
./tools/doc-id/doc-id check    # 命名規則違反を検出
./tools/doc-id/doc-id verify   # 全 DOC-ID 参照先の実在確認
```

> **注意**: `README.md` は `doc-id check` の対象外です。DOC-ID の割り当ては不要です。
