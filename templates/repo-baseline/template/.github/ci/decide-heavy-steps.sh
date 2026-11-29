#!/usr/bin/env bash
# CI の重い手順を回すかを判定し、$GITHUB_OUTPUT に次を書く。
#   run_heavy=true|false
#   reason=docs-only|same-tree （run_heavy=false のときの理由。true なら空）
#
# 飛ばすのは次のどちらかを確かめられたときだけ。API の失敗や想定外の応答など、
# 確かめられないときは必ず run_heavy=true にする。
#   docs-only: 変更されたファイルが全部ドキュメント（DOCS_REGEX に一致する）。push では
#              加えて、直前のコミット（before）の push の実行が success で終わっている
#   same-tree: push されたコミットのツリーが、このブランチへマージされた PR の最後の
#              コミットのツリーと同じで、そのコミットの CI で HEAVY_STEPS の手順が
#              全部実際に走って成功している
#
# ci.yml から受け取る環境変数:
#   GH_TOKEN     contents・pull-requests・actions の read 権限を持つトークン
#   HEAVY_STEPS  重い手順の名前（改行区切り。ci.yml の name: と一致させる）
#   DOCS_REGEX   ドキュメントとみなすパスの正規表現（jq の test()。空なら docs-only は使わない）
#
# 各判定関数は if の条件として呼ぶ。その中では set -e が効かないので、
# 失敗しうるコマンドには必ず `|| return 1` を付ける。
set -uo pipefail

# $1: ファイルの配列（GitHub API の filename / previous_filename を持つ JSON）。
# 改名は元のパスもドキュメントでなければならない（コードを docs/ へ移す変更を飛ばさない）。
all_docs() {
  [ -n "${DOCS_REGEX:-}" ] || return 1
  jq -e --arg re "$DOCS_REGEX" '
    type == "array" and length > 0 and
    all(.[]; [.filename, (.previous_filename // empty)] | all(.[]; test($re)))
  ' <<<"$1" >/dev/null
}

# このワークフローのファイル名。
# "owner/repo/.github/workflows/ci.yml@refs/heads/main" -> "ci.yml"
workflow_file() {
  local path=${GITHUB_WORKFLOW_REF%%@*}
  printf '%s\n' "${path##*/}"
}

# $1: コミット。このブランチへのそのコミットの push の実行が success なら真。
# 実行中・キャンセル・失敗・実行が無い場合は偽。
push_run_succeeded() {
  local runs
  runs=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$(workflow_file)/runs?head_sha=$1&event=push&branch=$GITHUB_REF_NAME&per_page=100") || return 1
  jq -e 'any(.workflow_runs[]; .conclusion == "success")' <<<"$runs" >/dev/null
}

pr_is_docs_only() {
  local number expected pages files count
  number=$(jq -er '.pull_request.number' "$GITHUB_EVENT_PATH") || return 1
  expected=$(jq -er '.pull_request.changed_files' "$GITHUB_EVENT_PATH") || return 1
  pages=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls/$number/files?per_page=100") || return 1
  files=$(jq -s 'add' <<<"$pages") || return 1
  count=$(jq 'length' <<<"$files") || return 1
  # この API が返すのは 3000 件まで。全件を見られていなければ判定しない
  [ "$count" = "$expected" ] || return 1
  all_docs "$files"
}

push_is_docs_only() {
  local forced before compared files
  forced=$(jq -r '.forced' "$GITHUB_EVENT_PATH") || return 1
  [ "$forced" = "false" ] || return 1
  before=$(jq -er '.before' "$GITHUB_EVENT_PATH") || return 1
  # ブランチの新規作成は before が全部 0
  [[ ! $before =~ ^0+$ ]] || return 1
  compared=$(gh api "repos/$GITHUB_REPOSITORY/compare/$before...$GITHUB_SHA") || return 1
  [ "$(jq -r '.status' <<<"$compared")" = "ahead" ] || return 1
  files=$(jq -e '.files' <<<"$compared") || return 1
  # compare API が返すファイルは 300 件まで。上限に達していたら全件か分からない
  [ "$(jq 'length' <<<"$files")" -lt 300 ] || return 1
  all_docs "$files" || return 1
  # この差分より前が未検査のまま success に見えないようにする。concurrency は前の実行を
  # キャンセルするので、before の実行が success でなければ回す
  push_run_succeeded "$before"
}

tree_of() {
  local commit
  commit=$(gh api "repos/$GITHUB_REPOSITORY/git/commits/$1") || return 1
  jq -er '.tree.sha' <<<"$commit"
}

# $1: 実行の ID。HEAVY_STEPS の手順が全部あり、どれも success なら真。
# Draft で飛ばした実行（手順が無い）やドキュメントだけで飛ばした実行（skipped）は偽になる。
heavy_steps_succeeded() {
  local jobs
  jobs=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$1/jobs?per_page=100") || return 1
  jq -e --arg names "${HEAVY_STEPS:-}" '
    [.jobs[].steps[]?] as $steps
    | ($names | split("\n") | map(select(length > 0))) as $names
    | ($names | length) > 0 and all($names[]; . as $name
        | [$steps[] | select(.name == $name)]
        | length > 0 and all(.[]; .conclusion == "success"))
  ' <<<"$jobs" >/dev/null
}

push_is_same_tree() {
  local workflow pulls heads head pushed_tree head_tree runs run_ids run_id
  workflow=$(workflow_file)
  pulls=$(gh api "repos/$GITHUB_REPOSITORY/commits/$GITHUB_SHA/pulls?per_page=100") || return 1
  heads=$(jq -r --arg base "$GITHUB_REF_NAME" \
    '.[] | select(.merged_at != null and .base.ref == $base) | .head.sha' <<<"$pulls") || return 1
  pushed_tree=$(tree_of "$GITHUB_SHA") || return 1
  for head in $heads; do
    head_tree=$(tree_of "$head") || return 1
    [ "$head_tree" = "$pushed_tree" ] || continue
    runs=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs?head_sha=$head&event=pull_request&per_page=100") || return 1
    run_ids=$(jq -r '.workflow_runs[] | select(.conclusion == "success") | .id' <<<"$runs") || return 1
    for run_id in $run_ids; do
      if heavy_steps_succeeded "$run_id"; then
        echo "実行 $run_id（コミット $head）で重い手順が成功している"
        return 0
      fi
    done
  done
  return 1
}

run_heavy=true
reason=""
case "${GITHUB_EVENT_NAME:-}" in
  pull_request)
    if pr_is_docs_only; then
      reason=docs-only
    fi
    ;;
  push)
    if push_is_docs_only; then
      reason=docs-only
    elif push_is_same_tree; then
      reason=same-tree
    fi
    ;;
esac
if [ -n "$reason" ]; then
  run_heavy=false
fi

echo "run_heavy=$run_heavy reason=$reason"
printf 'run_heavy=%s\nreason=%s\n' "$run_heavy" "$reason" >>"$GITHUB_OUTPUT"
