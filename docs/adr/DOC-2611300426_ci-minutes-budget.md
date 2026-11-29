# ADR: CI の雛形で回す量を減らし、GitHub Actions の無料枠に収める

## ステータス

決定（2026-11-30）。傘 `ci-minutes-budget`（計画書 DOC-2611300419）の孫1 で決めた。

対象は `templates/repo-baseline/` が撒く `.github/workflows/ci.yml` と、そこから呼ぶ
`.github/ci/decide-heavy-steps.sh`。**雛形の変更は既存のリポへ自動では届かない。** 非公開のリポ5つ
（リポA〜E）へは、同じ傘の別の PR で手で当てる。

## 1. 背景

持ち主の非公開リポ5つの GitHub Actions が、月の無料枠（GitHub Free の 2,000分）を使い切ってたびたび
止まっている。2026-10-01〜11-30 の全実行を GitHub API で数えた（ジョブごとに分単位で切り上げた推定。
ランナーは全部 `ubuntu-latest`）。

- 止まっていた期間は、10月が29〜31日、11月が9〜30日
- 止まった実行に各リポの平均所要を当てた本当の需要は、10月が約2,430分（回った 2,000分 + 約430分）、
  11月が約3,840分（回った 2,003分 + 約1,830分）。11月後半は PR の作成自体が減っていて、前半のペースが
  1か月続けば月約5,700分になる
- 11月の内訳（止まった分の推定を含む）は、傘ブランチ向けの PR 2,804分・main 向けの PR 740分・main への
  push 292分（10月は同じ順に 1,792分・440分・194分）
- PR 1本あたりの実行回数は平均2.9回、中央値2回、最大45回

## 2. 方針

持ち主の判断で、**回す量を減らして無料枠に収める**。次の案は採らない。

| 案 | 採らない理由 |
|---|---|
| 払う（GitHub Pro・支出上限の引き上げ） | 回す量を減らして無料枠に収める方を選んだ（超過分の料金は Linux 2コアで $0.006/分。減らさなければ月 $11〜22 相当） |
| 他の CI サービスへ移る | 同上 |
| 自分のマシンでランナーを動かす（self-hosted runner） | 同上 |
| 手元のテストをやめて全部 CI に任せる | 手元のテストは残す |

## 3. 決定: 雛形の CI の約束

見込みは、同じ傘の決定（本節と、リポ固有の絞り込み・PR を Draft で扱う運用）を全部入れて月1,000分
ちょっと。Ready のときだけ回すぶんは PR 1本あたり1〜2回で計算した。**実測ではない。**

### 3.1 Draft の間はジョブを回さない

`on.pull_request.types` を `[opened, synchronize, reopened, ready_for_review]` にし、ジョブに
`github.event_name != 'pull_request' || github.event.pull_request.draft == false` を付ける。
`ready_for_review` は既定の `types` に無いので、足さないと Ready にしても回らない。飛ばされたジョブは分数を
使わず、check は `skipping` として残る。

### 3.2 古い実行をキャンセルする

`concurrency` のグループは同じ PR（PR でなければ同じ ref）ごとで、`cancel-in-progress: true`。

### 3.3 `timeout-minutes` は雛形では 15分

付けないと既定の360分まで回り得て、1回で月の枠の18%を使う。雛形は撒く先の所要を知らないので、
pre-commit の初回（環境の構築を含む）や Ruby の依存の導入が収まる余裕を見た仮の値にする。各リポでは、
最近の成功した実行の所要より少し長い値へ調整する。

### 3.4 回す必要が無い実行は、ジョブを success で終わらせて重い手順だけを飛ばす

- ワークフローの `paths-ignore` で止めない。check が0件になり、「CI があるのに0件」（マージ前に止まる
  状況）や Draft で飛ばした実行と見分けにくくなる。この形なら「check が全部 `skipping` で `pass` が無い」が
  Draft で飛ばされた実行（まだ CI を通っていない）だと分かる
- 判定は重いジョブの先頭の手順で行い、判定だけのジョブに分けない。請求はジョブごとに分単位で切り上げる
  ので、分けると毎回1分増える
- 判定は `ci.yml` に直書きせず `.github/ci/decide-heavy-steps.sh` に置く。判定を誤って「飛ばす」側へ倒すと
  未検査の変更が success に見えるので、`tests/ci_gate_test.sh` で固定する。置き場所が `tools/` でないのは、
  `use_doc_id=false` の撒き先では `tools/` を生成しないためで、`.github/` なら `use_ci` と一緒に出る

### 3.5 判定できないときは回す

API の失敗・想定外の応答・PR が見つからない・一覧が API の上限に達した、はすべて「回す」。判定の手順は
`continue-on-error: true` にし、後続の条件は `run_heavy != 'false'` にする。手順が途中で落ちて出力が空でも
回る。

### 3.6 中身が同じ既定ブランチへの push

既定ブランチの HEAD に積んだだけの PR をマージした場合、マージコミットでも squash でも、push されたコミットの
ツリーは PR の最後のコミットのツリーと同じになる（このリポの直近のマージで、2つのツリーの一致を API で
確かめた）。次を全部満たすとき飛ばす。

1. `GET /repos/{repo}/commits/{sha}/pulls` に、push 先ブランチへマージされた PR がある
2. `GET /repos/{repo}/git/commits/{sha}` で読むツリーが、push されたコミットと PR の head で同じ
3. その head に対する同じワークフローの `pull_request` の実行に、success で、かつ
   `GET /repos/{repo}/actions/runs/{id}/jobs` の手順のうち `HEAVY_STEPS` に挙げた名前が全部 `success` の
   ものがある

ツリーの一致だけでは足りない。Draft・ドキュメントだけ・条件付きの絞り込みで重い手順が飛んだ実行も
success になるので、手順の結果まで見る。重い手順を足して `HEAVY_STEPS` に足し忘れると、その手順を
飛ばした実行も数えてしまう。

必要な `permissions` は `contents: read`（checkout・コミット・compare）、`pull-requests: read`（PR の一覧と
ファイル）、`actions: read`（実行とジョブ）。`permissions` を書くと挙げない権限は無くなる。

### 3.7 ドキュメントだけの変更

雛形の既定は `docs/` 配下と `*.md`（`DOCS_REGEX`）。変更されたファイルが全部一致するときだけ飛ばし、改名は
元のパスも一致しなければならない。

- PR は最後の push の差分でなく **PR 全体の変更**（`pulls/{n}/files`）で見る。コードを含む PR に文書の
  コミットを積んでも回る。この API は 3000件までなので、取れた件数が PR の `changed_files` と違えば回す
- push は `before...sha` の compare で見る。force push・ブランチの新規作成・`status` が `ahead` でない・
  ファイルが上限の300件、は回す
- push では、**`before` の push の実行（同じワークフロー・同じブランチ）が success** であることも要る。
  差分は直前からの分しか見ないので、直前が未検査だと飛ばせない。`concurrency` は前の実行をキャンセル
  するため、コードの push の実行中にドキュメントだけの push が来る場合がこれに当たる。実行中・キャンセル・
  失敗・実行が無いときは回す。success の実行は重い手順が通ったか、同じ条件で飛ばしたものである

## 4. 受け入れる限界

- **ドキュメントだけの変更では、pre-commit のドキュメント向けの検査（`doc-id verify` など）も CI で走らない。**
  手元の pre-commit には残る。CI でも要るリポは `reason == 'docs-only'` で軽い検査だけを回すか、
  `DOCS_REGEX` を空にする
- **既定ブランチの実行が飛ぶと、pre-commit などのキャッシュが既定ブランチ側に作られにくくなる。** PR の
  実行が復元できるのは自分の ref・base ブランチ・既定ブランチのキャッシュで、PR の実行が作ったキャッシュは
  他の PR から使えない
  （[GitHub の文書](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching)）。
  新しい PR の最初の実行が長くなる可能性がある。影響の大きさは測っていない
- `pull_request` の CI が検査するのは head そのものでなく base と合わせた状態である。base が force push で
  巻き戻された場合や、実行の後で PR の base を付け替えた場合は、ツリーが一致しても
  検査した中身と違い得る
