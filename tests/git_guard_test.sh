#!/usr/bin/env bash
#
# tests/git_guard_test.sh — claude/hooks/git-guard.sh のスタンドアロンテスト。
#
# 2つの観点を同じ重みで検証する（ADR
# docs/adr/DOC-2609121719_git-operation-permission-policy.md、claude/README.md §3.5）。
#
#   1. 判定表: `gh pr merge` の base が保護ブランチなら deny、保護ブランチへの
#      `git push` は ask / deny、傘のマージの手順の形だけ allow
#   2. **無音でなければならない操作**: autopilot（傘ブランチ方式の無人運転）が
#      日常的に行うコマンドが1つも承認ダイアログを出さない（= フックが何も言わない）
#
# 2 は PR #94 のレビューが見落とした観点であり、そのまま「`cd <repo> && git status`
# が全部 ask になる」回帰を通した直接の原因になった。**1 を足すときは必ず 2 も足す。**
#
# gh を PATH 先頭のスタブに差し替えるため、ネットワークにも実リポジトリの状態にも
# 依存しない。
#
# Usage:
#   tests/git_guard_test.sh
set -uo pipefail

# git のフック（pre-commit）から呼ばれると GIT_DIR などが引き継がれ、一時リポ向けの
# `git init` / `commit` / `push` が実物のリポを書き換える。最初に全部落とす。
while IFS= read -r name; do
  unset "$name"
done < <(git rev-parse --local-env-vars)

SCRIPT_DIR=$(
  cd "$(dirname "$0")" || exit 1
  pwd
)
REPO_ROOT=$(
  cd "$SCRIPT_DIR/.." || exit 1
  pwd
)
HOOK="$REPO_ROOT/claude/hooks/git-guard.sh"

FAIL=0
STUB_DIR=""

log() { printf '%s\n' "$*"; }
pass() { printf '  [PASS] %s\n' "$1"; }
fail() {
  printf '  [FAIL] %s\n' "$1" >&2
  FAIL=1
}

cleanup() {
  [ -n "$STUB_DIR" ] && rm -rf "$STUB_DIR"
}
trap cleanup EXIT

STUB_DIR="$(mktemp -d)"
GH_ARGS_FILE="$STUB_DIR/gh-args"

# gh スタブ: `gh [<グローバルオプション>] pr view [<target>] --json baseRefName,url -q ...`
# （base と PR の URL を1行ずつ返す）と、宣言の読み取り `gh api ... <path>` に応答する。
# 受け取った引数を $GH_ARGS_FILE に追記するので、フックが `-R <owner/repo>` を
# 引き継いだか・宣言を対象リポの base から読んだかを検証できる。
# GIT_GUARD_TEST_BASE_REF（export 必須）が空なら pr view は失敗する（base 解決不能を模擬）。
# 宣言（gh api）の応答は GIT_GUARD_TEST_DECL: 未設定=404 相当の失敗 / FAIL=失敗 /
# それ以外=ファイル本文として出力。
cat >"$STUB_DIR/gh" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_ARGS_FILE"
case " $* " in
  *" api "*)
    case "${GIT_GUARD_TEST_DECL:-FAIL}" in
      FAIL) exit 1 ;;
      *) printf '%s\n' "$GIT_GUARD_TEST_DECL" ;;
    esac
    exit 0
    ;;
esac
if [ -z "${GIT_GUARD_TEST_BASE_REF:-}" ]; then
  exit 1
fi
# 実物と同じく、PR 番号 / URL / ブランチ名として解決できない target では失敗する。
# （行コメントの `#` をマージ対象として渡してしまう回帰を、ここで初めて検出できる）
for arg in "$@"; do
  case "$arg" in
    '#'*) exit 1 ;;
  esac
done
# 対象リポは -R / --repo の値、無ければ cwd 相当の own/cwd-repo。
repo="own/cwd-repo"
prev=""
for arg in "$@"; do
  case "$prev" in
    -R | --repo) repo="$arg" ;;
  esac
  case "$arg" in
    --repo=*) repo="${arg#--repo=}" ;;
    -R?*) repo="${arg#-R}" ;;
  esac
  prev="$arg"
done
printf '%s\n' "$GIT_GUARD_TEST_BASE_REF"
printf 'https://github.com/%s/pull/7\n' "$repo"
exit 0
STUB
chmod +x "$STUB_DIR/gh"
export GH_ARGS_FILE

# run_hook <command> [cwd]
# 最小限の PreToolUse JSON をフックへ流し込み、stdout を返す。
run_hook() {
  local command="$1" cwd="${2:-$REPO_ROOT}"
  local json
  json=$(python3 -c '
import json, sys
print(json.dumps({
    "session_id": "test",
    "cwd": sys.argv[1],
    "hook_event_name": "PreToolUse",
    "tool_name": "Bash",
    "tool_input": {"command": sys.argv[2]},
}))
' "$cwd" "$command")
  printf '%s' "$json" | PATH="$STUB_DIR:$PATH" "$HOOK"
}

# run_hook_raw <json>
# tool_name が Bash 以外のケースなど、JSON を直接組み立てたいときに使う。
run_hook_raw() {
  printf '%s' "$1" | PATH="$STUB_DIR:$PATH" "$HOOK"
}

# extract_decision
# フックの stdout（空、または hookSpecificOutput JSON）から permissionDecision
# を取り出す。出力が空なら "(none)" を返す（＝何も言わない）。
extract_decision() {
  python3 -c '
import json, sys
raw = sys.stdin.read().strip()
if not raw:
    print("(none)")
    sys.exit(0)
try:
    data = json.loads(raw)
except Exception:
    print("(invalid-json)")
    sys.exit(0)
print(data.get("hookSpecificOutput", {}).get("permissionDecision", "(no-decision)"))
'
}

assert_decision() {
  local label="$1" expected="$2" actual="$3"
  if [ "$actual" = "$expected" ]; then
    pass "$label (expected: $expected)"
  else
    fail "$label (expected: $expected, got: $actual)"
  fi
}

# assert_silent <label> <command>
# 「何も言わない」ことだけを主張する。無音一覧はこれで固定する。
assert_silent() {
  assert_decision "$1" "(none)" "$(run_hook "$2" | extract_decision)"
}

log "=== git-guard.sh テスト ==="

# ── 1. `gh pr merge` の判定表 ───────────────────────
log "--- gh pr merge の base 判定 ---"

export GIT_GUARD_TEST_BASE_REF="master"
assert_decision \
  "gh pr merge: base=master は deny" \
  "deny" "$(run_hook "gh pr merge 1 --squash --delete-branch" | extract_decision)"

assert_decision \
  "gh pr merge: 連結コマンドの中でも deny（連結で迂回できない）" \
  "deny" "$(run_hook "cd /tmp && gh pr merge 1 --squash" | extract_decision)"

assert_decision \
  "gh pr merge: --body の値をマージ対象と取り違えない" \
  "deny" "$(run_hook "gh pr merge --squash -b 'merge 済み' 42" | extract_decision)"

# Grok はシェル実行の tool_name が "Bash" ではない（実測した入力の形）。
assert_decision \
  "gh pr merge: Grok の tool_name でも base=master は deny" \
  "deny" "$(run_hook_raw "{\"hook_event_name\":\"PreToolUse\",\"cwd\":\"$REPO_ROOT\",\"tool_name\":\"run_terminal_command\",\"tool_input\":{\"command\":\"gh pr merge 1 --squash\"}}" | extract_decision)"

# コマンド位置の判定が「直前のトークン」だけを見ていると、区切りが消える形で
# 取りこぼす。shlex は改行を空白として捨て、`;` は前の語に密着したままになる。
# 無音一覧（ヒアドキュメント本文を deny しない）と対になる裏側であり、
# 片方だけ固定すると位置判定を触るたびに同じ穴が再生産される。
assert_decision \
  "gh pr merge: 改行区切りの2行目でも deny" \
  "deny" "$(run_hook "$(printf 'gh pr view 1 --json reviewDecision\ngh pr merge 1 --squash')" | extract_decision)"

assert_decision \
  "gh pr merge: ; が前の語に密着していても deny" \
  "deny" "$(run_hook "cd /tmp; gh pr merge 1 --squash" | extract_decision)"

# shlex.shlex は commenters='#' が既定（shlex.split と違って自動解除されない）。
# 有効なままだと行内の裸の # 以降が捨てられ、gh pr merge を取りこぼす。
assert_decision \
  "gh pr merge: 行内に裸の # があっても deny" \
  "deny" "$(run_hook "curl https://example.com/x#frag && gh pr merge 1 --squash" | extract_decision)"

# 逆に、語頭が # のトークン以降は行コメント。落とさないと PR 番号を省略した形で
# コメントがマージ対象として拾われ、gh pr view '#' が失敗して無音になる。
assert_decision \
  "gh pr merge: 末尾コメントをマージ対象と取り違えない（PR番号省略）" \
  "deny" "$(run_hook "gh pr merge --squash --delete-branch  # 承認済み" | extract_decision)"

# クォートされた # はコメント開始ではない。posix=True のトークン列だけで判定すると
# クォートが剥がれて区別できず、この行は # の位置で切られて gh pr merge が消える。
assert_decision \
  "gh pr merge: クォートされた # で行が切られない" \
  "deny" "$(run_hook "grep -n '#' conf && gh pr merge 1 --squash" | extract_decision)"

# herestring（<<<）と引用符の中の << をヒアドキュメント開始と誤認すると、
# 以降の行を全部捨てて次の行の gh pr merge を素通りさせる。
assert_decision \
  "gh pr merge: herestring の次の行でも deny" \
  "deny" "$(run_hook "$(printf 'grep foo <<<"本文"\ngh pr merge 1 --squash')" | extract_decision)"
assert_decision \
  "gh pr merge: 引用符の中の << の次の行でも deny" \
  "deny" "$(run_hook "$(printf 'echo "cat <<EOF"\ngh pr merge 1 --squash')" | extract_decision)"

# -R / --repo は対象リポジトリを cwd から動かすため、cwd 基準の base 解決は
# 成立しない。gh pr view 側へ引き継げているかを引数の実物で検証する。
# `--repo` は `gh pr` 配下の inherited flag であり、gh の直後だけでなく
# `pr merge` の後ろにも書ける。片側しか見ないと、その値をマージ対象と
# 取り違えて cwd 基準で解決し、別リポジトリの master へのマージを allow に
# 倒す（引き継ぎロジックが gh〜pr 間にしか無い状態では、この一覧のうち
# 最初の1件しか落ちない）。
assert_repo_forwarded() {
  local label="$1" command="$2" expect_arg="$3"
  : >"$GH_ARGS_FILE"
  assert_decision "$label: base=master なら deny" \
    "deny" "$(run_hook "$command" | extract_decision)"
  if grep -q -- "$expect_arg" "$GH_ARGS_FILE"; then
    pass "$label: リポジトリ指定が gh pr view へ引き継がれている"
  else
    fail "$label: リポジトリ指定が引き継がれていない (args: $(cat "$GH_ARGS_FILE"))"
  fi
}

assert_repo_forwarded "gh -R <owner/repo> pr merge <N>" \
  "gh -R other/repo pr merge 7 --squash" "-R other/repo"
assert_repo_forwarded "gh pr merge -R <owner/repo> <N>" \
  "gh pr merge -R other/repo 7 --squash" "-R other/repo"
assert_repo_forwarded "gh pr merge <N> --repo <owner/repo>" \
  "gh pr merge 7 --repo other/repo --squash" "--repo other/repo"
assert_repo_forwarded "gh pr merge --repo=<owner/repo> <N>" \
  "gh pr merge --repo=other/repo 7 --squash" "--repo=other/repo"
assert_repo_forwarded "gh pr merge -R<owner/repo>（密着形）<N>" \
  "gh pr merge -Rother/repo 7 --squash" "-Rother/repo"

export GIT_GUARD_TEST_BASE_REF="main"
assert_decision \
  "gh pr merge: base=main は deny" \
  "deny" "$(run_hook "gh pr merge --squash" | extract_decision)"

# 宣言（opt-in）。保護ブランチ向きでも、リモートの base 上の
# .claude/pr-review.yml に宣言があれば allow。宣言なし・確認の失敗は deny のまま
# （ADR DOC-2611261545 §2.5）。ここまでの deny テストは GIT_GUARD_TEST_DECL 未設定
# （= 宣言の読み取りが失敗）で走るので、確認失敗の deny も固定されている。
log "--- 保護ブランチ向きの宣言（opt-in） ---"
export GIT_GUARD_TEST_BASE_REF="master"
export GIT_GUARD_TEST_DECL="default_branch_merge: auto"
assert_decision \
  "宣言あり（base=master）は allow" \
  "allow" "$(run_hook "gh pr merge 1 --squash --delete-branch" | extract_decision)"
: >"$GH_ARGS_FILE"
run_hook "gh pr merge 1 --squash" >/dev/null
if grep -q 'repos/own/cwd-repo/contents/.claude/pr-review.yml?ref=master' "$GH_ARGS_FILE"; then
  pass "宣言は base（ref=master）のリモートの版から読まれる"
else
  fail "宣言の読み取り先が想定と違う (args: $(cat "$GH_ARGS_FILE"))"
fi
export GIT_GUARD_TEST_DECL="# コメント
other: 1
default_branch_merge: \"auto\"  # 全 PR 対象"
assert_decision \
  "宣言あり（引用符・行末コメント・他のキー同居）は allow" \
  "allow" "$(run_hook "gh pr merge 1 --squash" | extract_decision)"
# 設定ミスの形（値が `auto#disabled`・コロン直後に空白無し・閉じていない引用符・
# 対にならない引用符）が宣言として通ると、deny が設定ミスだけで外れる。
for decl in "default_branch_merge: manual" "  default_branch_merge: auto" \
  "other: 1" "default_branch_merge: automatic" \
  "default_branch_merge: auto#disabled" "default_branch_merge:auto" \
  "default_branch_merge: \"auto" "default_branch_merge: auto\"" \
  "default_branch_merge: \"auto'"; do
  export GIT_GUARD_TEST_DECL="$decl"
  assert_decision \
    "宣言なし扱い（${decl}）は deny" \
    "deny" "$(run_hook "gh pr merge 1 --squash" | extract_decision)"
done
export GIT_GUARD_TEST_DECL="FAIL"
assert_decision \
  "宣言の読み取りが失敗（404・gh 失敗・タイムアウト相当）は deny" \
  "deny" "$(run_hook "gh pr merge 1 --squash" | extract_decision)"
# -R で別リポの PR を指すとき、宣言は cwd のリポでなくそのリポから読む。
export GIT_GUARD_TEST_DECL="default_branch_merge: auto"
: >"$GH_ARGS_FILE"
assert_decision \
  "-R 指定の別リポの宣言ありは allow" \
  "allow" "$(run_hook "gh pr merge 7 -R other/repo --squash" | extract_decision)"
if grep -q 'repos/other/repo/contents/' "$GH_ARGS_FILE" &&
  ! grep -q 'repos/own/cwd-repo/' "$GH_ARGS_FILE"; then
  pass "-R 指定のとき宣言は対象リポから読まれる"
else
  fail "-R 指定の宣言の読み取り先が違う (args: $(cat "$GH_ARGS_FILE"))"
fi
unset GIT_GUARD_TEST_DECL

export GIT_GUARD_TEST_BASE_REF="git-guard-regressions"
assert_decision \
  "gh pr merge: base=傘ブランチは allow（孫→傘のマージは無音で通す）" \
  "allow" "$(run_hook "gh pr merge 12 --squash --delete-branch" | extract_decision)"
: >"$GH_ARGS_FILE"
run_hook "gh pr merge 12 --squash" >/dev/null
if grep -q ' api ' "$GH_ARGS_FILE"; then
  fail "非保護 base で宣言を読みに行っている（gh 呼び出しが増えている）"
else
  pass "非保護 base では宣言を読みに行かない"
fi
unset GIT_GUARD_TEST_BASE_REF

# GIT_GUARD_TEST_BASE_REF 未設定 → gh スタブが失敗 → base 解決不能。
# 初版は ask に倒していた。判定できないときは何も言わない（既存の permissions に委ねる）。
assert_silent \
  "gh pr merge: base 解決不能でも ask に倒さない" \
  "gh pr merge 999999 --squash"

assert_silent \
  "gh pr view（merge 以外のサブコマンド）は対象外" \
  "gh pr view 12 --json title"

assert_decision \
  "tool_name が Bash 以外なら何も言わない" \
  "(none)" "$(run_hook_raw '{"tool_name":"Read","tool_input":{"file_path":"gh pr merge"}}' | extract_decision)"

# ── 2. 無音でなければならない操作 ────────────────────────────────
# autopilot が日常的に行うコマンド。ここに1つでも ask が出ると無人ペインが
# 止まり、傘ブランチ方式が成立しない。フックは「何も言わない」こと。
log "--- 無音でなければならない操作 ---"

assert_silent "傘の上流追随: git fetch" "git fetch origin"
assert_silent "傘の上流追随: git merge origin/master" "git merge origin/master"
assert_silent "傘の rebase 追随" "git rebase origin/master"
assert_silent \
  "傘ブランチへの force-with-lease" \
  "git push --force-with-lease origin git-guard-regressions"
assert_silent \
  "孫ブランチへの force-with-lease（refspec 省略）" \
  "git push --force-with-lease"
assert_silent "孫ブランチの初回 push" "git push -u origin ph-01-foo"
assert_silent "読み取り専用の連結: cd && git status" "cd /home/x/repo && git status"
assert_silent \
  "読み取り専用の連結: ; 区切り" \
  "git log --oneline -1; git branch --show-current"
assert_silent "読み取り専用の連結: パイプ" "git log | head"
assert_silent "読み取り専用の連結: パイプ + grep" "git status | grep modified"
assert_silent "連結した書き込み操作: add && commit" 'git add -A && git commit -m "回帰を潰す"'
assert_silent "別ディレクトリ指定: git -C <dir> status" "git -C /home/x/other status"
assert_silent "別ディレクトリ指定: git -C <dir> log" "git -C /home/x/other log --oneline -1"
assert_silent "別ディレクトリ指定: git -C <dir> merge" "git -C /home/x/other merge origin/master"
assert_silent \
  "ループ内の cd && git（PR #94 で実際に最初に止まったコマンド）" \
  "for r in a b; do cd \$r && git config --get ocw.worktreeDir; done"
assert_silent "chmod +x" "chmod +x tools/doc-id/doc-id"
assert_silent "一時ディレクトリの後片付け" "rm -rf /tmp/tmp.AbCdEf"
assert_silent "コミットメッセージに merge を含む" 'git commit -m "merge 済み; 掃除も"'
assert_silent "トークン化できない入力（git）" 'git commit -m "unbalanced'
assert_silent "トークン化できない入力（gh pr merge）" 'gh pr merge "unbalanced'
# 実 PR 番号を含む文章をファイルへ書き込むだけのコマンド。shlex はヒア
# ドキュメントの本文も同じトークン列に混ぜるため、コマンド位置を見ないと
# 本文中の `gh pr merge <実PR番号>` を実コマンドと誤認して deny する
# （deny は bypassPermissions でも覆せないぶん ask より強く止まる）。
# 傘の commander が計画書や対応報告を書き込む経路そのもの。
# base を解決できると deny になる状況（gh スタブが master を返す）で試さないと、
# この経路は「gh が失敗したので無音」に化けて素通りする。
export GIT_GUARD_TEST_BASE_REF="master"
assert_silent "gh pr merge に言及するだけの文字列" 'grep -rn "gh pr merge 1" docs/'
assert_silent \
  "実 PR 番号を含むヒアドキュメントの書き込み" \
  "$(printf 'cat >> notes.md <<%sEOF%s\n承認されたら gh pr merge 1 --squash --delete-branch を実行する\nEOF' "'" "'")"
assert_silent "echo での言及（クォートなし）" "echo gh pr merge 1"
# delimiter が EOF 以外（ハイフン・ドットを含む形）でも本文が剥がれること。
# 文字クラスを狭めると本文が素のコマンド扱いになり deny へ倒れる。
assert_silent \
  "ヒアドキュメント: delimiter が EOF-1" \
  "$(printf 'cat >> notes.md <<%sEOF-1%s\ngh pr merge 1 --squash を実行する\nEOF-1' "'" "'")"
# 本文中にインデントされた終端語がある形（ヒアドキュメントの例を含む文章）。
# <<- と区別せず strip() で比較すると、ここで終端と誤判定して以降の本文が
# 素のコマンド扱いになる。
# 開始行にクォートされた # を含む別コマンドが同居する形。# の位置で行が切られると
# << トークンごと消え、本文が剥がれずに deny へ倒れる（ただのファイル追記が止まる）。
assert_silent \
  "ヒアドキュメント: 開始行にクォートされた # があっても本文が剥がれる" \
  "$(printf 'grep -v %s#%s conf > t; cat >> notes.md <<%sEOF%s\ngh pr merge 1 --squash を実行する\nEOF' "'" "'" "'" "'")"
assert_silent \
  "ヒアドキュメント: 本文中のインデントされた終端語で切れない" \
  "$(printf 'cat >> notes.md <<%sEOF%s\n例: cat <<X ... 本文 ...\n  EOF\ngh pr merge 1 --squash を実行する\nEOF' "'" "'")"
unset GIT_GUARD_TEST_BASE_REF

# ── 3. `git push` の判定 ─────────────────────────────────────────
log "--- main / master への push ---"

for cmd in \
  "git push origin master" \
  "git push -u origin HEAD:main" \
  "git push origin +master" \
  "git push origin x:refs/heads/master" \
  "git push origin --delete master" \
  "git push origin :main" \
  "cd /tmp && git -C repo push --force-with-lease origin master 2>&1 | tail -3" \
  "$(printf 'git push origin \\\n  master')"; do
  assert_decision "push: ask: $cmd" "ask" "$(run_hook "$cmd" | extract_decision)"
done

assert_decision \
  "push: Grok では deny" \
  "deny" "$(run_hook_raw "{\"hook_event_name\":\"PreToolUse\",\"cwd\":\"$REPO_ROOT\",\"tool_name\":\"run_terminal_command\",\"tool_input\":{\"command\":\"git push origin master\"}}" | extract_decision)"

heredoc_message=$(
  cat <<'CMD'
git commit -m "$(cat <<'EOF'
"引用符" を含む
git push origin master
EOF
)"
CMD
)
for cmd in \
  "git push -u origin prc-01-push-guard" \
  "git push --force-with-lease origin permission-rules-cleanup" \
  "git push origin --delete prc-01-push-guard" \
  "git push origin master:feature/main-menu" \
  "git push --dry-run origin master" \
  "git push origin \"\$BRANCH\"" \
  "git commit -m '手順: git push origin master は人間'" \
  "$(printf 'git commit -m "一行目\ngit push origin master\n三行目"')" \
  "$heredoc_message"; do
  assert_silent "push: 無音: $cmd" "$cmd"
done

# refspec 無し / HEAD は、今のブランチの push 先で決まる。
PUSH_REPO="$STUB_DIR/push-repo"
git init -q --bare -b master "$STUB_DIR/remote.git"
git init -q -b master "$PUSH_REPO"
(
  cd "$PUSH_REPO" || exit 1
  git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m a
  git remote add origin "$STUB_DIR/remote.git"
  git push -q -u origin master
)
for cmd in "git push" "git push origin HEAD"; do
  assert_decision "push: master にいれば ask: $cmd" \
    "ask" "$(run_hook "$cmd" "$PUSH_REPO" | extract_decision)"
  assert_decision "push: 手前に checkout があれば無音: $cmd" \
    "(none)" "$(run_hook "git checkout -b x && $cmd" "$PUSH_REPO" | extract_decision)"
done
# コマンド置換の中の `cd` はサブシェルで実行され、外の場所は変わらない。
cd_in_substitution=$(
  cat <<'CMD'
R="$(cd .. && pwd)"
git push
CMD
)
assert_decision "push: 置換の中の cd の後でも ask" \
  "ask" "$(run_hook "$cd_in_substitution" "$PUSH_REPO" | extract_decision)"
git -C "$PUSH_REPO" switch -q -c topic
assert_decision "push: 作業ブランチの refspec 無しは無音" \
  "(none)" "$(run_hook "git push" "$PUSH_REPO" | extract_decision)"

# ── 4. allow はコマンド全体に効くので、傘のマージの手順の形に限る ──
log "--- gh pr merge の allow の範囲 ---"

export GIT_GUARD_TEST_BASE_REF="permission-rules-cleanup"
assert_decision \
  "allow: 傘のマージの手順の連結は allow" \
  "allow" "$(run_hook "cd /tmp && gh pr view 1 --json state 2>&1 | head -5 && gh pr merge 1 --squash --delete-branch && git fetch origin 2>/dev/null; git log --oneline -3" | extract_decision)"
assert_decision \
  "allow: master への push との連結は ask" \
  "ask" "$(run_hook "gh pr merge 1 --squash && git push origin master" | extract_decision)"
for cmd in \
  "gh pr merge 1 --squash && rm -rf ~/x" \
  "gh pr merge 1 --squash > ~/.zshrc" \
  "GH_REPO=o/r gh pr merge 1 --squash" \
  "gh pr merge 1 --squash && echo \$(rm -rf ~/x)" \
  "gh pr merge 1 --squash && git -c core.pager=x log"; do
  assert_silent "allow: 手順の外の形は無音: $cmd" "$cmd"
done
unset GIT_GUARD_TEST_BASE_REF

# ── 5. リダイレクト・引用符・コマンド置換の読み方 ────────────────
log "--- リダイレクト・引用符・コマンド置換 ---"

# gh のスタブは対象によらず同じ base を返すので、PR 番号が `gh pr view` に
# 渡ったことまで見る（番号が fd と読まれて落ちると、別の PR を調べてしまう）。
export GIT_GUARD_TEST_BASE_REF="master"
for cmd in \
  "gh pr merge 5 >/dev/null" \
  "gh pr merge --squash 5 > /tmp/out.log" \
  "gh pr merge --squash --body 'X <x@example.com> -> y' 5" \
  "gh pr merge --squash -A a@example.com 5" \
  "gh pr merge -sb msg 5"; do
  : >"$GH_ARGS_FILE"
  assert_decision "読み方: deny: $cmd" "deny" "$(run_hook "$cmd" | extract_decision)"
  if grep -q '^pr view 5 ' "$GH_ARGS_FILE"; then
    pass "読み方: PR 番号が gh pr view に渡る: $cmd"
  else
    fail "読み方: PR 番号が落ちた: $cmd (args: $(cat "$GH_ARGS_FILE"))"
  fi
done

substitution_on_lines=$(
  cat <<'CMD'
out="$(
gh pr merge 5 --squash
)"
CMD
)
for cmd in "$substitution_on_lines" \
  "timeout -k 5 60 gh pr merge 5" \
  "env -u X gh pr merge 5"; do
  assert_decision "読み方: deny: $cmd" "deny" "$(run_hook "$cmd" | extract_decision)"
done

shift_then_push=$(
  cat <<'CMD'
echo $((1 << n))
git push origin master
CMD
)
for cmd in "git push -o 'a>b' origin master" \
  "out=\"\$(git push origin master 2>&1)\"; echo \"\$out\"" \
  "echo \"\`git push origin master\`\"" \
  "$shift_then_push" \
  "timeout -k 5 60 git push origin master"; do
  assert_decision "読み方: ask: $cmd" "ask" "$(run_hook "$cmd" | extract_decision)"
done
assert_silent "読み方: 単引用符の中の置換は実行されない" "git commit -m 'x \$(git push origin master)'"

export GIT_GUARD_TEST_BASE_REF="permission-rules-cleanup"
assert_decision \
  "読み方: 引用符の中の < > があっても傘のマージは allow" \
  "allow" "$(run_hook "gh pr merge 12 --squash --body 'Co-Authored-By: X <x@example.com>' && git log --format='%h <%an>' -3" | extract_decision)"
hidden_by_ansi_quote=$(
  cat <<'CMD'
gh pr merge 12 --squash; echo $'a\'b' ; rm -rf ~/x ; echo '\'
CMD
)
assert_silent "読み方: \$'…' に続くコマンドに allow を返さない" "$hidden_by_ansi_quote"
hidden_by_pattern=$(
  cat <<'CMD'
gh pr merge 12 --squash; echo "${PATH%'"'}" ; rm -rf ~/x ; echo "${PATH%'"'}"
CMD
)
assert_silent "読み方: \"\${x%'…'}\" に続くコマンドに allow を返さない" "$hidden_by_pattern"
hidden_by_escaped_hash=$(
  cat <<'CMD'
gh pr merge 12 --squash -t Fix\ #12 && git push origin master
CMD
)
assert_silent "読み方: \\ # の後ろのコマンドに allow を返さない" "$hidden_by_escaped_hash"
hidden_by_paren_hash=$(
  cat <<'CMD'
gh pr merge 12 --squash -t Fix\ \(#12\) && git push origin master
CMD
)
assert_silent "読み方: \\(# の後ろのコマンドに allow を返さない" "$hidden_by_paren_hash"
assert_silent "読み方: (( … > file) …) に allow を返さない" 'gh pr merge 12 --squash && ((echo x > f1); echo y)'
unset GIT_GUARD_TEST_BASE_REF

log ""
if [ "$FAIL" -eq 0 ]; then
  log "=== git-guard.sh テスト: 全件成功 ==="
else
  log "=== git-guard.sh テスト: 失敗あり ===" >&2
fi

# 明示的な exit は使わない（tests/deploy_smoke.sh と同じ理由）。shellcheck は
# 「trap で登録した関数の後に exit があると、その関数への呼び出しが無い
# （SC2329）」と誤検知する既知の癖があるため、最後の式の終了コードを
# そのままスクリプトの終了コードにする。
[ "$FAIL" -eq 0 ]
