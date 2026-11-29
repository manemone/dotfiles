#!/usr/bin/env bash
# tests/ci_gate_test.sh — repo-baseline が撒く CI の判定
# （.github/ci/decide-heavy-steps.sh）が、重い手順を飛ばしてはいけない場面で
# 飛ばさないことを確かめる。gh は応答を差し替える偽物を PATH に置く。
# tests/template_smoke.sh からも呼ばれる。
set -u

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$REPO_ROOT/templates/repo-baseline/template/.github/ci/decide-heavy-steps.sh"
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
FAIL=0

mkdir -p "$WORK/bin"
# 偽の gh: API のパス（クエリを除き / を _ にした名前）のファイルを返す。無ければ API の失敗。
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
path=${!#}
path=${path%%\?*}
cat "$FIXTURES/${path//\//_}" 2>/dev/null
EOF
chmod +x "$WORK/bin/gh"

reset_fixtures() {
  rm -rf -- "$WORK/fx"
  mkdir -p "$WORK/fx"
}

# fixture <API のパス（repos/o/r/ より後）> <JSON>
fixture() {
  local name="repos/o/r/$1"
  printf '%s\n' "$2" >"$WORK/fx/${name//\//_}"
}

# expect <ラベル> <event 名> <event の JSON> <期待する run_heavy> <期待する reason> [DOCS_REGEX]
expect() {
  printf '%s\n' "$3" >"$WORK/event.json"
  : >"$WORK/output"
  PATH="$WORK/bin:$PATH" FIXTURES="$WORK/fx" \
    GITHUB_EVENT_NAME="$2" GITHUB_EVENT_PATH="$WORK/event.json" GITHUB_OUTPUT="$WORK/output" \
    GITHUB_REPOSITORY=o/r GITHUB_SHA=pushed GITHUB_REF_NAME=main \
    GITHUB_WORKFLOW_REF=o/r/.github/workflows/ci.yml@refs/heads/main \
    HEAVY_STEPS=$'Run pre-commit\nRun tests' DOCS_REGEX="${6-^docs/|\.md$}" \
    bash "$SCRIPT" >"$WORK/log" 2>&1
  local want
  want=$(printf 'run_heavy=%s\nreason=%s' "$4" "$5")
  if [ "$(cat "$WORK/output")" = "$want" ]; then
    printf '  [PASS] %s\n' "$1"
  else
    printf '  [FAIL] %s\n' "$1"
    cat "$WORK/output" "$WORK/log" >&2
    FAIL=1
  fi
}

pr_event() { printf '{"pull_request":{"number":1,"changed_files":%s}}' "$1"; }
PUSH='{"before":"abc","forced":false}'
DOC_FILES='[{"filename":"docs/a.txt"},{"filename":"README.md"}]'

echo "=== decide-heavy-steps: ドキュメントだけの変更（PR） ==="
reset_fixtures
fixture pulls/1/files "$DOC_FILES"
expect "全部ドキュメントなら飛ばす" pull_request "$(pr_event 2)" false docs-only
expect "件数が PR の変更数と合わなければ回す" pull_request "$(pr_event 3001)" true ""
expect "DOCS_REGEX が空なら回す" pull_request "$(pr_event 2)" true "" ""
fixture pulls/1/files '[{"filename":"docs/a.rb","previous_filename":"lib/a.rb"}]'
expect "コードを docs/ へ移す改名は回す" pull_request "$(pr_event 1)" true ""
# --paginate はページごとの配列を続けて出力する
fixture pulls/1/files '[{"filename":"docs/a.md"}]
[{"filename":"lib/a.rb"}]'
expect "2ページ目にコードがあれば回す" pull_request "$(pr_event 2)" true ""
reset_fixtures
expect "API が失敗したら回す" pull_request "$(pr_event 2)" true ""

echo "=== decide-heavy-steps: ドキュメントだけの変更（push） ==="
reset_fixtures
fixture compare/abc...pushed "{\"status\":\"ahead\",\"files\":$DOC_FILES}"
fixture actions/workflows/ci.yml/runs '{"workflow_runs":[{"id":6,"conclusion":"success"}]}'
expect "全部ドキュメントで直前の push が success なら飛ばす" push "$PUSH" false docs-only
fixture actions/workflows/ci.yml/runs '{"workflow_runs":[{"id":6,"conclusion":"cancelled"}]}'
expect "直前の push の実行がキャンセルされていれば回す" push "$PUSH" true ""
fixture actions/workflows/ci.yml/runs '{"workflow_runs":[{"id":6,"conclusion":"success"}]}'
expect "force push は回す" push '{"before":"abc","forced":true}' true ""
fixture compare/abc...pushed "$(jq -n '{status:"ahead",files:[range(300)|{filename:"docs/\(.).md"}]}')"
expect "ファイル一覧が上限の 300 件なら回す" push "$PUSH" true ""

echo "=== decide-heavy-steps: 中身が同じ push ==="
# same_tree_fixtures <PR head のツリー> <"Run tests" の conclusion>
same_tree_fixtures() {
  reset_fixtures
  fixture commits/pushed/pulls '[{"merged_at":"2026-01-01T00:00:00Z","base":{"ref":"main"},"head":{"sha":"head"}}]'
  fixture git/commits/pushed '{"tree":{"sha":"t1"}}'
  fixture git/commits/head "{\"tree\":{\"sha\":\"$1\"}}"
  fixture actions/workflows/ci.yml/runs '{"workflow_runs":[{"id":7,"conclusion":"success"}]}'
  fixture actions/runs/7/jobs "{\"jobs\":[{\"steps\":[{\"name\":\"Run pre-commit\",\"conclusion\":\"success\"},{\"name\":\"Run tests\",\"conclusion\":\"$2\"}]}]}"
}
same_tree_fixtures t1 success
expect "ツリーが同じで重い手順が成功していれば飛ばす" push "$PUSH" false same-tree
same_tree_fixtures t1 skipped
expect "重い手順の一部が飛ばされた実行は数えない" push "$PUSH" true ""
same_tree_fixtures t2 success
expect "ツリーが違えば回す" push "$PUSH" true ""
same_tree_fixtures t1 success
fixture actions/runs/7/jobs '{"jobs":[{"steps":[]}]}'
expect "Draft などで手順が走っていない実行は数えない" push "$PUSH" true ""
same_tree_fixtures t1 success
fixture commits/pushed/pulls '[{"merged_at":null,"base":{"ref":"main"},"head":{"sha":"head"}},{"merged_at":"2026-01-01T00:00:00Z","base":{"ref":"umbrella"},"head":{"sha":"head"}}]'
expect "このブランチへマージされた PR が無ければ回す" push "$PUSH" true ""
reset_fixtures
expect "API が失敗したら回す" push "$PUSH" true ""

[ "$FAIL" -eq 0 ]
