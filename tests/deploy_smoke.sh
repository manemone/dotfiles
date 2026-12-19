#!/usr/bin/env bash
#
# tests/deploy_smoke.sh — deploy-all.sh のサンドボックス実行スモークテスト。
# docs/design/DOC-2608020715-b_テスト方針.md の「サンドボックス実行」層を実装する。
#
# 対象は既定で bin,claude,skills,codex,opencode,grok,muse。副作用が $HOME 配下に閉じ、
# かつネットワーク不要なツールに限定している（AGENTS.md 最重要ルール・
# テスト方針を参照）。tmux はシステムへのパッケージインストール
# （apt/brew）を、zsh は Antidote の、nvim は lazy.nvim の git clone を
# 伴うため既定から外している。codex/opencode は claude と同じく symlink
# のみ（ネットワーク・パッケージインストール無し）なので既定に含めている。
# 引数で対象を上書きできるが、その場合ネットワークアクセスやシステムへの
# パッケージインストールが実際に発生しうることを呼び出し側が理解すること。
#
# Usage:
#   tests/deploy_smoke.sh              # 既定: bin,claude,skills,codex,opencode,grok,muse
#   tests/deploy_smoke.sh bin          # bin のみ
#
# set -e は使わない。1件のアサーション失敗で残りのチェックが埋もれるのを
# 避け、全チェックを走らせた上で最後にまとめて合否を報告するため
# （個別コマンドの終了コードを拾って集約する既存方針を踏襲）。
set -uo pipefail

SCRIPT_DIR=$(
  cd "$(dirname "$0")" || exit 1
  pwd
)
REPO_ROOT=$(
  cd "$SCRIPT_DIR/.." || exit 1
  pwd
)

TOOLS="${1:-bin,claude,skills,codex,opencode,grok,muse}"

FAIL=0
CREATED_DIRS=()

log() { printf '%s\n' "$*"; }
pass() { printf '  [PASS] %s\n' "$1"; }
fail() {
  printf '  [FAIL] %s\n' "$1" >&2
  FAIL=1
}

cleanup() {
  local d
  for d in "${CREATED_DIRS[@]:-}"; do
    [ -n "$d" ] && rm -rf "$d"
  done
}
trap cleanup EXIT

# new_sandbox
# mktemp -d でサンドボックス HOME を作り、実 $HOME と一致していないこと・
# 一時ディレクトリ配下であることを確認してから返す。ここが壊れると人間の
# 実 $HOME に対して deploy が走ってしまうため、この関数だけは慎重に扱う。
#
# 呼び出し規約: 結果は戻り値ではなくグローバル変数 SANDBOX_DIR に入れる。
# `sbx="$(new_sandbox)"` のようにコマンド置換で呼ぶと、この関数はサブ
# シェルで実行される。その結果 (1) 下のガードの `exit 1` がサブシェルしか
# 終了させずスクリプト本体が空の $sbx のまま処理を続けてしまう、
# (2) CREATED_DIRS+=(...) がサブシェル内の配列しか更新せず親シェルの
# CREATED_DIRS が空のままになり trap cleanup が何も消せない、という2つの
# 事故が起きる。実測でどちらも再現したため、通常呼び出し + グローバル変数
# 経由に変更した。呼び出し側は `new_sandbox; sbx="$SANDBOX_DIR"` とする。
SANDBOX_DIR=""

new_sandbox() {
  local dir
  dir="$(mktemp -d)" || {
    echo "エラー: mktemp -d に失敗しました" >&2
    exit 1
  }
  # mktemp が返した時点でディレクトリは既にファイルシステム上に存在する。
  # 下のガードで exit する経路でも trap cleanup が回収できるよう、ガードの
  # 前に登録する（登録するのは常に mktemp が返したパスそのものなので、
  # 「rm -rf の対象は自分が作ったものだけ」という不変条件は崩れない）。
  CREATED_DIRS+=("$dir")
  case "$dir" in
    /tmp/* | /var/folders/* | "${TMPDIR:-/nonexistent-tmpdir}"/*) ;;
    *)
      echo "エラー: サンドボックスが一時ディレクトリらしくありません: $dir" >&2
      exit 1
      ;;
  esac
  if [ -z "$dir" ] || [ "$dir" = "$HOME" ] || [ "$dir" = "/" ]; then
    echo "エラー: サンドボックスが実 HOME または '/' と同一です。中止します。" >&2
    exit 1
  fi
  SANDBOX_DIR="$dir"
}

# sandbox_env <sbx>
# サンドボックス配下を指す環境変数の一覧を SANDBOX_ENV 配列にセットする。
# run_deploy / run_uninstall の双方から使い、リストを1箇所に集約する
# （テスト方針 DOC-2608020715-b が要求する XDG_* / ANTIDOTE_HOME の差し替え
# が deploy 側にしか効いていないと、uninstall 側は実環境の値のままになり
# 実 $HOME 配下の設定を触りにいく経路が残ってしまう）。
#
# **配布先の解決に使われる環境変数は、$HOME 由来でないものも必ずここへ足す。**
# CODEX_HOME がその例で、shared/helpers.sh の skill_agent_home() が
# `${CODEX_HOME:-$HOME/.codex}` として読む。ここに無いと、CODEX_HOME を
# export している環境では deploy が実ユーザーの Codex 設定ディレクトリへ
# symlink を張り、uninstall がそれを撤去してしまう（HOME の差し替えでは
# 防げない経路）。
sandbox_env() {
  local sbx="$1"
  SANDBOX_ENV=(
    "HOME=$sbx"
    "XDG_CONFIG_HOME=$sbx/.config"
    "XDG_DATA_HOME=$sbx/.local/share"
    "XDG_CACHE_HOME=$sbx/.cache"
    "ANTIDOTE_HOME=$sbx/.antidote"
    "CODEX_HOME=$sbx/.codex"
    "GROK_HOME=$sbx/.grok"
    # 既定では存在しないパス（= Windows Terminal が無いマシン扱い）。
    "DOTFILES_WT_LOCALAPPDATA=$sbx/winlocal"
  )
}

# EXTRA_ENV
# run_deploy / run_deploy_from に渡す追加の環境変数。シナリオ関数が呼び出し
# 前にセットし、呼び出し後に空へ戻す運用とする（例: 世代のGCを検証するため
# DOTFILES_KEEP_GENERATIONS を上書きするシナリオ）。
EXTRA_ENV=()

# run_deploy_from <deploy_all.sh のパス> <sbx> [引数...]
# REPO_ROOT の deploy-all.sh 以外（使い捨てのコピーツリーなど）から
# サンドボックスへ deploy するためのバリエーション。
run_deploy_from() {
  local deploy_all="$1" sbx="$2"
  shift 2
  sandbox_env "$sbx"
  env "${SANDBOX_ENV[@]}" "${EXTRA_ENV[@]}" "$deploy_all" "$@"
}

run_deploy() {
  local sbx="$1"
  shift
  run_deploy_from "$REPO_ROOT/deploy-all.sh" "$sbx" "$@"
}

run_uninstall() {
  local sbx="$1"
  shift
  sandbox_env "$sbx"
  env "${SANDBOX_ENV[@]}" "$REPO_ROOT/uninstall.sh" "$@"
}

has_tool() {
  case ",$TOOLS," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

# dotfiles_prefix_for <sbx>
# shared/helpers.sh の dotfiles_prefix() と同じ計算をテスト側で再現する
# （XDG_DATA_HOME は sandbox_env が $sbx/.local/share に差し替える）。
dotfiles_prefix_for() {
  printf '%s/.local/share/dotfiles' "$1"
}

# current_target_for <sbx>
# サンドボックス内の current シンボリックリンクの読み取り先を返す。
current_target_for() {
  readlink "$(dotfiles_prefix_for "$1")/current" 2>/dev/null
}

# wait_for_next_second
# 世代IDは秒精度（<date +%Y%m%dT%H%M%S>-<sha>）なので、意図的に世代を
# 増やしたい再デプロイの間には最低1秒空ける必要がある。固定の `sleep 1`
# は「1回目の date 呼び出し直後」ではなく「テストコードがこの行に来た
# 時点」から数えるため、1回目のdeploy内の処理時間や実行環境の負荷次第
# では計算上ぎりぎり足りず、まれに同一秒に収まって世代ID衝突を起こす
# （衝突自体は仕様通り正しく拒否されるが、テストの意図は「増える」側の
# 検証なので偽陽性の失敗になる）。秒の値が実際に変わるまで待つことで、
# タイミングに依存せず確実に次の秒へ進める。
wait_for_next_second() {
  local start
  start="$(date +%s)"
  while [ "$(date +%s)" = "$start" ]; do
    sleep 0.1
  done
}

# copy_repo_snapshot <dest_dir>
# deploy-all.sh が世代へコピーする対象一式（全ツールディレクトリ + shared/）
# と deploy-all.sh 自身を dest_dir へコピーする。「ソースツリー消失耐性」
# 「編集分離」シナリオで、REPO_ROOT とは別の使い捨てツリーから deploy し、
# そのツリーを消す・書き換えるために使う。
copy_repo_snapshot() {
  local dest="$1" name
  mkdir -p "$dest"
  for name in zsh nvim tmux bin claude skills codex opencode grok muse windows-terminal shared; do
    cp -a "$REPO_ROOT/$name" "$dest/$name"
  done
  cp -a "$REPO_ROOT/deploy-all.sh" "$dest/deploy-all.sh"
}

# list_repo_skills
# skills/ 配下の実ディレクトリ名を列挙する（1行1件）。ハードコード
# すると、skills/repo-baseline/ 等が増えたときにテストが
# それを検証しないまま緑になり続けるため、skills/deploy.sh 自身と同じ
# 「ディレクトリを見て自動検出する」入力からテストの期待値を導く。
list_repo_skills() {
  local d
  for d in "$REPO_ROOT/skills"/*/; do
    [ -d "$d" ] || continue
    basename "$d"
  done
}

assert_symlink() {
  local path="$1" expected="$2"
  if [ -L "$path" ] && [ "$(readlink "$path")" = "$expected" ]; then
    pass "symlink: $path -> $expected"
  else
    fail "symlink: $path (expected -> $expected, got: $(readlink "$path" 2>/dev/null || echo 'not a symlink'))"
  fi
}

assert_real_file() {
  if [ -f "$1" ] && [ ! -L "$1" ]; then
    pass "実ファイル（symlinkでない）: $1"
  else
    fail "実ファイル（symlinkでない）: $1"
  fi
}

assert_exists() {
  if [ -e "$1" ] || [ -L "$1" ]; then
    pass "存在する: $1"
  else
    fail "存在する: $1"
  fi
}

assert_not_exists() {
  if [ ! -e "$1" ] && [ ! -L "$1" ]; then
    pass "存在しない: $1"
  else
    fail "存在しない（想定外に存在した）: $1"
  fi
}

# ── シナリオ1: 既存ファイルの退避 + symlink 生成 + 冪等性 + uninstall 復元 ──

scenario_backup_symlink_idempotent_uninstall() {
  log "=== シナリオ1: 退避 / symlink / 冪等性 / uninstall 復元 (対象: $TOOLS) ==="
  local sbx out rc existing_skill prefix
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  if has_tool bin; then
    mkdir -p "$sbx/bin"
    printf 'dummy-ocw\n' >"$sbx/bin/ocw"
    printf 'dummy-claude-ds\n' >"$sbx/bin/claude-ds"
  fi
  existing_skill=""
  if has_tool claude; then
    mkdir -p "$sbx/.claude"
    printf 'dummy-claude-md\n' >"$sbx/.claude/CLAUDE.md"
    printf '{"dummy": true}\n' >"$sbx/.claude/settings.json"
  fi
  if has_tool codex; then
    # ~/.codex/AGENTS.md は既に手作業で実ファイルとして存在するマシンが
    # 実在する（ADR DOC-2609072334 背景1）。symlink_backup の退避経路が
    # ここでも効くことを確認する。
    mkdir -p "$sbx/.codex"
    printf 'dummy-codex-agents-md\n' >"$sbx/.codex/AGENTS.md"
  fi
  if has_tool opencode; then
    # sandbox_env が XDG_CONFIG_HOME を $sbx/.config へ差し替えるので、
    # OpenCode のホームは $sbx/.config/opencode になる。
    mkdir -p "$sbx/.config/opencode"
    printf 'dummy-opencode-agents-md\n' >"$sbx/.config/opencode/AGENTS.md"
  fi
  if has_tool skills; then
    # skills/ の退避（symlink_backup を通らず <エージェントのホーム>/skills-backup/
    # に退避される例外パス）を通すため、実在するskill名の1つと衝突する
    # ディレクトリを事前に置いておく。~/.claude を作るのはこの mkdir -p 自身
    # なので、claude ツールが対象外でもこのブロックは単独で成立する
    # （skills/deploy.sh はエージェントのホームが実在する場合のみ配る）。
    existing_skill="$(list_repo_skills | head -n1)"
    if [ -n "$existing_skill" ]; then
      mkdir -p "$sbx/.claude/skills/$existing_skill"
      printf 'dummy-existing-skill\n' >"$sbx/.claude/skills/$existing_skill/DUMMY_MARKER"
    fi
  fi

  out="$(run_deploy "$sbx" --force --only "$TOOLS" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only $TOOLS が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  pass "deploy-all.sh --force --only $TOOLS が成功"

  if has_tool bin; then
    local gen_target

    # $HOME 側の symlink は current を経由する固定パスを指す（世代ディレク
    # トリを直接指さない）。current の付け替えだけで全リンクの向き先が
    # 一斉に切り替わる、という世代方式の要になっている（ADR §4.1）。
    assert_symlink "$sbx/bin/ocw" "$prefix/current/bin/ocw"
    assert_symlink "$sbx/bin/claude-ds" "$prefix/current/bin/claude-ds"
    assert_exists "$sbx/bin/ocw.backup"
    if [ "$(cat "$sbx/bin/ocw.backup" 2>/dev/null)" = "dummy-ocw" ]; then
      pass "既存ファイルの中身が退避先に保存されている: $sbx/bin/ocw.backup"
    else
      fail "既存ファイルの中身が退避先に保存されている: $sbx/bin/ocw.backup"
    fi

    if [ -L "$prefix/current" ]; then
      pass "current が symlink として存在する: $prefix/current"
    else
      fail "current が symlink として存在する: $prefix/current"
    fi
    gen_target="$(current_target_for "$sbx")"
    case "$gen_target" in
      "$prefix/generations/"*)
        pass "current が generations/ 配下を指している: $gen_target"
        ;;
      *)
        fail "current が generations/ 配下を指している (実際: $gen_target)"
        ;;
    esac
    assert_exists "$gen_target/.dotfiles-manifest"
    if grep -q '^mode: generation$' "$gen_target/.dotfiles-manifest" 2>/dev/null; then
      pass "manifest の mode が generation になっている"
    else
      fail "manifest の mode が generation になっている"
    fi
  fi

  if has_tool claude; then
    # $HOME 側の symlink は current を経由する固定パスを指す(作業ツリーを
    # 直接指さない)。孫2で claude も他ツールと同じ配布実体経由へ揃えた
    # (ADR §4.8 / DOC-2608040229)。
    assert_symlink "$sbx/.claude/CLAUDE.md" "$prefix/current/claude/CLAUDE.md"
    assert_exists "$sbx/.claude/CLAUDE.md.backup"
    assert_real_file "$sbx/.claude/settings.json"
    if grep -q '"dummy"' "$sbx/.claude/settings.json" 2>/dev/null; then
      fail "settings.json が実際に生成し直されている（ダミー内容のままになっている）"
    else
      pass "settings.json が実際に生成し直されている"
    fi
    # git-guard フック（PreToolUse）の symlink。links_for_tool() の claude
    # arm への追加漏れがあると、この symlink が張られないまま静かに
    # スキップされる（DOC-2610150520-c「実装時の注意」参照）。
    assert_symlink "$sbx/.claude/hooks/git-guard.sh" "$prefix/current/claude/hooks/git-guard.sh"
    assert_symlink "$sbx/.claude/hooks/secret-guard.sh" "$prefix/current/claude/hooks/secret-guard.sh"
    # symlink 経由で起動しても、配布実体にある共有の shell_lex.py を読めること。
    if printf '{"tool_name":"Bash","cwd":"%s","tool_input":{"command":"cat ~/.netrc"}}' "$sbx" |
      HOME="$sbx" "$sbx/.claude/hooks/secret-guard.sh" | grep -q '"deny"'; then
      pass "配布した secret-guard.sh が symlink 経由で共有ファイルを読んで拒否する"
    else
      fail "配布した secret-guard.sh が symlink 経由で共有ファイルを読んで拒否する"
    fi
    assert_symlink "$sbx/.claude/hooks/compact-reminder.sh" "$prefix/current/claude/hooks/compact-reminder.sh"
  fi

  if has_tool codex; then
    # 孫3（設計4・ADR DOC-2609162327 §6）: claude/CLAUDE.md への直接symlink
    # ではなく、claude/CLAUDE.md + CLAUDE.machine.md を連結生成した実ファイル
    # （世代を経由しない固定パス）を symlink する。symlink 先のパスで確認する。
    assert_symlink "$sbx/.codex/AGENTS.md" "$prefix/codex/AGENTS.md"
    assert_exists "$sbx/.codex/AGENTS.md.backup"
    if [ "$(cat "$sbx/.codex/AGENTS.md.backup" 2>/dev/null)" = "dummy-codex-agents-md" ]; then
      pass "既存の ~/.codex/AGENTS.md が退避先に保存されている"
    else
      fail "既存の ~/.codex/AGENTS.md が退避先に保存されている"
    fi
    if grep -q '傘ブランチへの引き継ぎ判断' "$prefix/codex/AGENTS.md" 2>/dev/null; then
      pass "生成物に claude/CLAUDE.md の内容が含まれている"
    else
      fail "生成物に claude/CLAUDE.md の内容が含まれている"
    fi
  fi

  if has_tool opencode; then
    assert_symlink "$sbx/.config/opencode/AGENTS.md" "$prefix/current/claude/CLAUDE.md"
    assert_exists "$sbx/.config/opencode/AGENTS.md.backup"
    if [ "$(cat "$sbx/.config/opencode/AGENTS.md.backup" 2>/dev/null)" = "dummy-opencode-agents-md" ]; then
      pass "既存の ~/.config/opencode/AGENTS.md が退避先に保存されている"
    else
      fail "既存の ~/.config/opencode/AGENTS.md が退避先に保存されている"
    fi
    # opencode.json（孫2・設計3、ADR DOC-2609162327 §5）。links_for_tool() の
    # opencode arm への追加漏れがあると、このsymlinkが張られないまま
    # 静かにスキップされる（DOC-2610150520-c「実装時の注意」と同種の regression）。
    assert_symlink "$sbx/.config/opencode/opencode.json" "$prefix/current/opencode/opencode.json"
  fi

  if has_tool skills; then
    local skill
    while IFS= read -r skill; do
      [ -n "$skill" ] || continue
      assert_symlink "$sbx/.claude/skills/$skill" "$prefix/current/skills/$skill"
    done <<EOF
$(list_repo_skills)
EOF

    # スキルの scripts/ の実行ファイル（ADR DOC-2612181735）が、配布先の symlink
    # 経由で辿れて、実行権限を保ったまま届くこと。世代の cp -a で権限が落ちると、
    # 本文から呼ぶ手順が配布後にだけ静かに壊れる。
    local script rel
    for script in "$REPO_ROOT"/skills/*/scripts/*; do
      [ -f "$script" ] || continue
      [ -x "$script" ] || continue
      rel="${script#"$REPO_ROOT"/skills/}"
      if [ -x "$sbx/.claude/skills/$rel" ]; then
        pass "スキルの実行ファイルが配布先から辿れて実行できる: $rel"
      else
        fail "スキルの実行ファイルが配布先から辿れて実行できる: $sbx/.claude/skills/$rel"
      fi
    done

    if [ -n "$existing_skill" ]; then
      local backup_match=""
      for cand in "$sbx/.claude/skills-backup/$existing_skill".*; do
        [ -e "$cand" ] && backup_match="$cand" && break
      done
      if [ -n "$backup_match" ] && [ -f "$backup_match/DUMMY_MARKER" ]; then
        pass "既存skillがsymlink_backupを通らずskills-backupへ退避された: $backup_match"
      else
        fail "既存skillがsymlink_backupを通らずskills-backupへ退避された: $sbx/.claude/skills-backup/$existing_skill.*"
      fi
    fi
  fi

  # --- 冪等性: 同じ内容で2回目を実行しても壊れない ---
  # 世代IDは秒精度（<date>-<sha>）なので、同一秒内の再デプロイは同じ内容
  # でも世代IDが衝突しうる（衝突時は上書きせずエラーにする仕様。指摘3）。
  # 秒が変わるまで待ってから2回目を実行する。
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only "$TOOLS" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "2回目の deploy-all.sh が失敗 (exit=$rc、冪等性なし)"
  else
    pass "2回目の deploy-all.sh も成功（冪等）"
  fi
  if has_tool bin; then
    assert_symlink "$sbx/bin/ocw" "$(dotfiles_prefix_for "$sbx")/current/bin/ocw"
  fi
  if has_tool claude; then
    if printf '%s' "$out" | grep -q "already up to date"; then
      pass "settings.json は2回目で再生成されない（already up to date）"
    else
      fail "settings.json が2回目でも再生成されている（冪等性が壊れている）"
    fi
  fi

  # --- uninstall: symlink 削除 + 退避ファイルの復元 ---
  out="$(run_uninstall "$sbx" --force --only "$TOOLS" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only $TOOLS が失敗 (exit=$rc)"
    log "$out"
  else
    pass "uninstall.sh --force --only $TOOLS が成功"
  fi
  if has_tool bin; then
    if [ -f "$sbx/bin/ocw" ] && [ ! -L "$sbx/bin/ocw" ] && [ "$(cat "$sbx/bin/ocw")" = "dummy-ocw" ]; then
      pass "uninstall で bin/ocw が元のファイルに復元された"
    else
      fail "uninstall で bin/ocw が元のファイルに復元された"
    fi
  fi
  if has_tool claude; then
    if [ -f "$sbx/.claude/CLAUDE.md" ] && [ ! -L "$sbx/.claude/CLAUDE.md" ] && [ "$(cat "$sbx/.claude/CLAUDE.md")" = "dummy-claude-md" ]; then
      pass "uninstall で claude/CLAUDE.md が元のファイルに復元された"
    else
      fail "uninstall で claude/CLAUDE.md が元のファイルに復元された"
    fi
    # git-guard.sh は元々ダミーファイルを置いていない新規 symlink なので、
    # 復元先ではなく「撤去されたこと」自体を確認する（links_for_tool() の
    # claude arm への追加漏れがあると symlink が残ったままになる）。
    assert_not_exists "$sbx/.claude/hooks/git-guard.sh"
    assert_not_exists "$sbx/.claude/hooks/secret-guard.sh"
    assert_not_exists "$sbx/.claude/hooks/compact-reminder.sh"
  fi
  if has_tool codex; then
    # 過去に ocw-meter が uninstall.sh から撤去漏れした不具合（ADR
    # DOC-2608040229 §2.6）と同種の regression。links_for_tool() へ arm を
    # 足し忘れると、ここが symlink のまま残る。
    if [ -f "$sbx/.codex/AGENTS.md" ] && [ ! -L "$sbx/.codex/AGENTS.md" ] && [ "$(cat "$sbx/.codex/AGENTS.md")" = "dummy-codex-agents-md" ]; then
      pass "uninstall で ~/.codex/AGENTS.md が元のファイルに復元された"
    else
      fail "uninstall で ~/.codex/AGENTS.md が元のファイルに復元された"
    fi
    # 生成物（世代を経由しない固定パス）は build artifact なので、
    # CLAUDE.machine.md/settings.machine.jsonとは違いuninstallの撤去対象
    # （ADR DOC-2609162327 §6.4）。
    assert_not_exists "$prefix/codex/AGENTS.md"
  fi
  if has_tool opencode; then
    if [ -f "$sbx/.config/opencode/AGENTS.md" ] && [ ! -L "$sbx/.config/opencode/AGENTS.md" ] && [ "$(cat "$sbx/.config/opencode/AGENTS.md")" = "dummy-opencode-agents-md" ]; then
      pass "uninstall で ~/.config/opencode/AGENTS.md が元のファイルに復元された"
    else
      fail "uninstall で ~/.config/opencode/AGENTS.md が元のファイルに復元された"
    fi
    # opencode.json は元々ダミーファイルを置いていない新規symlinkなので、
    # git-guard.sh と同じく「撤去されたこと」自体を確認する。
    assert_not_exists "$sbx/.config/opencode/opencode.json"
  fi
  if has_tool skills; then
    if [ -n "$existing_skill" ]; then
      # 孫3で uninstall.sh の由来判定が両対応になり、current 経由で張られた
      # 新方式の skill symlink も認識・撤去できるようになった(ADR §4.8/§4.10
      # / DOC-2608040229)。撤去後は deploy 時に skills-backup へ退避して
      # おいた元のスキルが復元される。
      if [ -d "$sbx/.claude/skills/$existing_skill" ] && [ ! -L "$sbx/.claude/skills/$existing_skill" ] && [ -f "$sbx/.claude/skills/$existing_skill/DUMMY_MARKER" ]; then
        pass "uninstallで新方式skillのsymlinkが撤去され、元skillが復元された: $sbx/.claude/skills/$existing_skill"
      else
        fail "uninstallで新方式skillのsymlinkが撤去され、元skillが復元された: $sbx/.claude/skills/$existing_skill"
      fi

      # 復元は「移動」であって「コピー」ではないので、skills-backup 配下に
      # 退避データが残っていないことも確認する(残っていれば復元処理の
      # 実装が mv ではなく cp 相当に退化している証拠になる)。
      local backup_match_after_uninstall=""
      for cand in "$sbx/.claude/skills-backup/$existing_skill".*; do
        [ -e "$cand" ] && backup_match_after_uninstall="$cand" && break
      done
      if [ -z "$backup_match_after_uninstall" ]; then
        pass "復元後、skills-backup配下の退避データは残っていない(復元先へ移動済み)"
      else
        fail "復元後、skills-backup配下の退避データは残っていない(復元先へ移動済み): $backup_match_after_uninstall が残存"
      fi
    fi
  fi
}

# ── シナリオ2: --no-backup 指定時は退避されず削除される ──────────────────

scenario_no_backup() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ2: --no-backup で退避されず削除される ==="
  local sbx out rc
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/bin"
  printf 'dummy-ocw\n' >"$sbx/bin/ocw"

  out="$(run_deploy "$sbx" --force --no-backup --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--no-backup 付き deploy-all.sh が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_symlink "$sbx/bin/ocw" "$(dotfiles_prefix_for "$sbx")/current/bin/ocw"
  assert_not_exists "$sbx/bin/ocw.backup"
}

# ── シナリオ3: --only フィルタで指定ツールのみがデプロイされる ───────────

scenario_only_filter() {
  log "=== シナリオ3: --only フィルタで指定ツール以外は触られない ==="
  local sbx gen_target tool
  new_sandbox
  sbx="$SANDBOX_DIR"
  run_deploy "$sbx" --force --only bin >/dev/null 2>&1

  if [ -L "$sbx/bin/ocw" ]; then
    pass "--only bin では bin/ocw がデプロイされる"
  else
    fail "--only bin では bin/ocw がデプロイされる"
  fi
  assert_not_exists "$sbx/.claude"

  # --only は $HOME 側のリンク対象を絞るだけで、世代の中身には影響しない
  # （ADR §4.3 / DOC-2608040229）。--only bin でも世代には全ツール分の
  # ディレクトリが入っていることを確認する。
  gen_target="$(current_target_for "$sbx")"
  for tool in zsh nvim tmux bin claude shared; do
    assert_exists "$gen_target/$tool"
  done
}

# ── シナリオ4: ソースツリー消失耐性 ────────────────────────────────────

scenario_source_tree_disappears() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ4: ソースツリー消失耐性 ==="
  local sbx copy_dir out rc content
  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "コピーからの deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  content="$(cat "$sbx/bin/ocw" 2>/dev/null)"
  if [ -z "$content" ]; then
    fail "deploy 直後に $sbx/bin/ocw が読めること"
    return
  fi
  pass "deploy 直後に $sbx/bin/ocw が読める"

  # ソースツリー（コピー）を削除する。世代は cp -a による実体コピーなので、
  # 消えたソースツリーに依存していなければ $HOME 側は引き続き読めるはず
  # （ADR 問題2の回帰テスト）。
  rm -rf "$copy_dir"

  if [ "$(cat "$sbx/bin/ocw" 2>/dev/null)" = "$content" ]; then
    pass "ソースツリー削除後も $sbx/bin/ocw が同じ内容で読める（消失耐性）"
  else
    fail "ソースツリー削除後も $sbx/bin/ocw が同じ内容で読める（消失耐性）"
  fi
}

# ── シナリオ5: 編集分離（deploy後のソースツリー編集は即反映されない） ────

scenario_edit_isolation() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ5: 編集分離 + 再デプロイでの反映 ==="
  local sbx copy_dir out rc original marker

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "コピーからの deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  original="$(cat "$sbx/bin/ocw" 2>/dev/null)"

  marker="# smoke-test marker $$"
  printf '%s\n' "$marker" >>"$copy_dir/bin/ocw"

  if [ "$(cat "$sbx/bin/ocw" 2>/dev/null)" = "$original" ]; then
    pass "deploy 後にソースツリーを書き換えても \$HOME 側の内容は変わらない（編集分離）"
  else
    fail "deploy 後にソースツリーを書き換えても \$HOME 側の内容は変わらない（編集分離）"
  fi

  # 世代IDは秒精度（<date>-<sha>）なので、同一秒内の再デプロイは世代が
  # 衝突しうる。秒が変わるまで待ってから再デプロイし、編集が反映される
  # ことを確認する。
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "2回目のコピーからの deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if cat "$sbx/bin/ocw" 2>/dev/null | grep -qF "$marker"; then
    pass "再デプロイでソースツリーの編集が反映される"
  else
    fail "再デプロイでソースツリーの編集が反映される"
  fi
}

# ── シナリオ6: 世代の増加とGC ──────────────────────────────────────────

scenario_generation_gc() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ6: 世代の増加とGC ==="
  local sbx copy_dir prefix gen_count keep i out rc first_target cur_target

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  prefix="$(dotfiles_prefix_for "$sbx")"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "1回目の deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  first_target="$(current_target_for "$sbx")"

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "2回目の deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  gen_count="$(find "$prefix/generations" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
  if [ "$gen_count" -eq 2 ]; then
    pass "再デプロイで世代が増える（既定の保持数では削除されない）: $gen_count 件"
  else
    fail "再デプロイで世代が増える（既定の保持数では削除されない）: 期待2件、実際 $gen_count 件"
  fi

  if [ -d "$first_target" ]; then
    pass "保持数を超えていない古い世代は削除されない: $first_target"
  else
    fail "保持数を超えていない古い世代は削除されない: $first_target"
  fi

  # --- 保持数を超えるとGCされ、current が指す世代は消えないこと ---
  keep=2
  EXTRA_ENV=("DOTFILES_KEEP_GENERATIONS=$keep")
  i=0
  while [ "$i" -lt 3 ]; do
    i=$((i + 1))
    wait_for_next_second
    out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      fail "GC検証用の再デプロイが失敗 (exit=$rc)"
      log "$out"
      EXTRA_ENV=()
      return
    fi
  done
  EXTRA_ENV=()

  gen_count="$(find "$prefix/generations" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
  if [ "$gen_count" -eq "$keep" ]; then
    pass "DOTFILES_KEEP_GENERATIONS=$keep を超えた古い世代がGCされる: $gen_count 件"
  else
    fail "DOTFILES_KEEP_GENERATIONS=$keep を超えた古い世代がGCされる: 期待${keep}件、実際 $gen_count 件"
  fi

  cur_target="$(current_target_for "$sbx")"
  if [ -d "$cur_target" ]; then
    pass "current が指す世代はGCされずに残っている: $cur_target"
  else
    fail "current が指す世代はGCされずに残っている: $cur_target"
  fi
}

# ── シナリオ7: 旧方式（直リンク）symlink の移行は退避されない ────────────

scenario_migration_no_backup_for_repo_owned_symlink() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ7: 旧方式(直リンク)symlinkの移行は退避されない ==="
  local sbx out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/bin"
  ln -s "$REPO_ROOT/bin/ocw" "$sbx/bin/ocw"

  out="$(run_deploy "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "旧方式リンクが存在する状態での deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_symlink "$sbx/bin/ocw" "$(dotfiles_prefix_for "$sbx")/current/bin/ocw"
  assert_not_exists "$sbx/bin/ocw.backup"
}

# ── シナリオ8: 由来判定の偽陽性防止 + 単体実行時のcurrent不在エラー ─────

scenario_symlink_ownership_and_standalone_deploy() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ8: 由来判定の偽陽性防止 + 単体実行時のcurrent不在エラー ==="
  local sbx out rc prefix

  # --- 偽陽性防止: リポジトリ外を指す symlink は退避される ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/bin"
  printf 'my-own-ocw\n' >"$sbx/my-own-ocw"
  ln -s "$sbx/my-own-ocw" "$sbx/bin/ocw"

  out="$(run_deploy "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "ユーザー所有symlinkが存在する状態での deploy-all.sh --only bin が失敗 (exit=$rc)"
    log "$out"
  else
    assert_exists "$sbx/bin/ocw.backup"
    if [ -L "$sbx/bin/ocw.backup" ] && [ "$(readlink "$sbx/bin/ocw.backup")" = "$sbx/my-own-ocw" ]; then
      pass "リポジトリ外を指すユーザー所有symlinkは退避される（偽陽性なし）: $sbx/bin/ocw.backup -> $sbx/my-own-ocw"
    else
      fail "リポジトリ外を指すユーザー所有symlinkは退避される（偽陽性なし）: $sbx/bin/ocw.backup -> $(readlink "$sbx/bin/ocw.backup" 2>/dev/null || echo '(symlinkでない)')"
    fi
    assert_symlink "$sbx/bin/ocw" "$(dotfiles_prefix_for "$sbx")/current/bin/ocw"
  fi

  # --- 単体実行: current が存在しない状態で bin/deploy.sh を直接実行するとエラー終了する ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  sandbox_env "$sbx"
  out="$(env "${SANDBOX_ENV[@]}" DRY_RUN=1 sh "$REPO_ROOT/bin/deploy.sh" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "current が無い状態での bin/deploy.sh 単体実行はエラー終了する (exit=$rc)"
  else
    fail "current が無い状態での bin/deploy.sh 単体実行はエラー終了する (exit=0 になってしまった)"
  fi
  if printf '%s' "$out" | grep -q "does not exist yet"; then
    pass "current 不在時のエラーメッセージが表示される"
  else
    fail "current 不在時のエラーメッセージが表示される"
  fi

  # --- 単体実行: current がリンク切れのときは別のメッセージになる ---
  prefix="$(dotfiles_prefix_for "$sbx")"
  mkdir -p "$prefix"
  ln -s "$prefix/generations/does-not-exist" "$prefix/current"
  out="$(env "${SANDBOX_ENV[@]}" DRY_RUN=1 sh "$REPO_ROOT/bin/deploy.sh" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "current がリンク切れの状態での bin/deploy.sh 単体実行はエラー終了する (exit=$rc)"
  else
    fail "current がリンク切れの状態での bin/deploy.sh 単体実行はエラー終了する (exit=0 になってしまった)"
  fi
  if printf '%s' "$out" | grep -q "broken symlink"; then
    pass "current がリンク切れのときは『存在しない』ではなく『リンク切れ』のメッセージになる"
  else
    fail "current がリンク切れのときは『存在しない』ではなく『リンク切れ』のメッセージになる"
  fi
}

# ── シナリオ9: ソースツリー消失耐性(claude版) ──────────────────────────

scenario_claude_source_tree_disappears() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ9: ソースツリー消失耐性(claude版) ==="
  local sbx copy_dir out rc claude_md_content skill only

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"

  # skill も消失耐性の検証対象なので、skills が対象に含まれるときだけ一緒に
  # デプロイする（skills は claude とは別ツールになった — ADR DOC-2608272128）。
  only="claude"
  if has_tool skills; then
    only="claude,skills"
  fi

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only "$only" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "コピーからの deploy-all.sh --only $only が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  claude_md_content="$(cat "$sbx/.claude/CLAUDE.md" 2>/dev/null)"
  if [ -z "$claude_md_content" ]; then
    fail "deploy 直後に $sbx/.claude/CLAUDE.md が読めること"
    return
  fi
  pass "deploy 直後に $sbx/.claude/CLAUDE.md が読める"

  # ソースツリー(コピー)を削除する。世代は cp -a による実体コピーなので、
  # 消えたソースツリーに依存していなければ $HOME 側は引き続き読めるはず
  # (ADR 問題2の回帰テスト。claude 側は孫1では未対応だったため孫2で追加)。
  rm -rf "$copy_dir"

  if [ "$(cat "$sbx/.claude/CLAUDE.md" 2>/dev/null)" = "$claude_md_content" ]; then
    pass "ソースツリー削除後も \$HOME/.claude/CLAUDE.md が同じ内容で読める(消失耐性)"
  else
    fail "ソースツリー削除後も \$HOME/.claude/CLAUDE.md が同じ内容で読める(消失耐性)"
  fi

  if has_tool skills; then
    while IFS= read -r skill; do
      [ -n "$skill" ] || continue
      if [ -d "$sbx/.claude/skills/$skill" ]; then
        pass "ソースツリー削除後も skill が読める: $skill"
      else
        fail "ソースツリー削除後も skill が読める: $skill"
      fi
    done <<EOF
$(list_repo_skills)
EOF
  fi
}

# ── シナリオ10: settings.machine.json が世代に入りマージが効く ───────────

scenario_claude_settings_machine_merge() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ10: settings.machine.json が固定パスへ移行されマージが効く ==="
  local sbx copy_dir out rc prefix fixed_path

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  fixed_path="$prefix/settings.machine.json"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"

  # 旧パス(ワークツリー相対の claude/settings.machine.json)に置く。
  # 固定パス(dotfiles_machine_json_path)にはまだ何も無いので、この
  # deploy は「移行してから同じ実行内でマージする」経路を通るはず
  # (設計6、計画書 DOC-2609121700)。
  cat >"$copy_dir/claude/settings.machine.json" <<'JSONEOF'
{
  "smokeTestMarker": "smoke-test-value",
  "autoMode": {
    "allow": ["smoke-machine-allow-sentence"]
  },
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "echo smoke-machine-hook"}]},
      {"matcher": "Bash", "hooks": [{"timeout": 25, "command": "\"$HOME/.claude/hooks/git-guard.sh\"", "type": "command"}]}
    ],
    "SessionStart": [
      {"matcher": "*", "hooks": [{"type": "command", "command": "echo smoke-session-start"}]}
    ],
    "Stop": null
  }
}
JSONEOF

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "settings.machine.json 付きの deploy-all.sh --only claude が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if grep -q "smokeTestMarker" "$sbx/.claude/settings.json" 2>/dev/null; then
    pass "旧パスの settings.machine.json が固定パスへ移行され、マージ結果が settings.json に反映される"
  else
    fail "旧パスの settings.machine.json が固定パスへ移行され、マージ結果が settings.json に反映される"
  fi

  # autoMode.allow は machine 側が配布物を置き換えず連結される。
  # 先頭の "$defaults"(既定の allow を残す印)が消えないことが要。
  if python3 - "$sbx/.claude/settings.json" <<'PYEOF'; then
import json, sys
a = json.load(open(sys.argv[1]))["autoMode"]["allow"]
sys.exit(0 if a[0] == "$defaults" and "smoke-machine-allow-sentence" in a and len(a) == 3 else 1)
PYEOF
    pass "machine 側の autoMode.allow が配布物の \$defaults 付き allow に連結される"
  else
    fail "machine 側の autoMode.allow が配布物の \$defaults 付き allow に連結される"
  fi

  # hooks はイベントごとに連結される(issue #117)。machine 側が PreToolUse を
  # 持っても配布物の git-guard.sh の登録が消えないことが要。machine 側には
  # 配布物と同じ git-guard.sh のエントリ(キーの順だけ違う)も入れてあり、
  # 1件に畳まれること・machine 側だけのイベントが足されること・machine 側が
  # 触れないイベントと、配列でない値(null)を書いたイベント(Stop)は配布物の
  # ままであることも同時に見る。
  if python3 - "$sbx/.claude/settings.json" "$copy_dir/claude/settings.json" <<'PYEOF'; then
import json, sys
got = json.load(open(sys.argv[1]))["hooks"]
base = json.load(open(sys.argv[2]))["hooks"]
pre = got["PreToolUse"]
guard = [e for e in pre if any("git-guard.sh" in h.get("command", "") for h in e["hooks"])]
ok = (
    pre[:len(base["PreToolUse"])] == base["PreToolUse"]
    and len(guard) == 1
    and pre[-1]["hooks"][0]["command"] == "echo smoke-machine-hook"
    and len(pre) == len(base["PreToolUse"]) + 1
    and got["SessionStart"][0]["hooks"][0]["command"] == "echo smoke-session-start"
    and all(got[ev] == base[ev] for ev in base if ev != "PreToolUse")
)
sys.exit(0 if ok else 1)
PYEOF
    pass "machine 側の hooks がイベントごとに連結され、配布物の git-guard.sh が残り重複しない"
  else
    fail "machine 側の hooks がイベントごとに連結され、配布物の git-guard.sh が残り重複しない"
  fi

  # smokeTestMarker の有無だけでは、settings.machine.json を「マージ」でなく
  # 「丸ごとコピー」する実装に退化しても緑のままになってしまう。ベース設定
  # (claude/settings.json)側にしかないキーも一緒に残っていることを確認し、
  # 両方が合成された結果であることを検証する。
  if grep -q '"permissions"' "$sbx/.claude/settings.json" 2>/dev/null; then
    pass "ベース設定(claude/settings.json)側のキーもマージ後に残っている(丸ごと上書きされていない)"
  else
    fail "ベース設定(claude/settings.json)側のキーもマージ後に残っている(丸ごと上書きされていない)"
  fi

  # 移行そのものの検証: 固定パスに実体が作られ、旧パスは消え、
  # ~/.claude/settings.machine.json はそこへの symlink になり、
  # ログに移行した旨が出ていること(案A却下理由そのものの回帰検知)。
  if grep -q "smokeTestMarker" "$fixed_path" 2>/dev/null; then
    pass "固定パス($fixed_path)に移行後の実体が存在する"
  else
    fail "固定パス($fixed_path)に移行後の実体が存在する"
  fi
  # 移行元は「実際に deploy.sh を呼び出したソースツリー」(copy_dir)自身
  # であって、そこから cp -a された世代(DOTFILES_DEPLOY_SRC)側のコピー
  # ではない。世代側のコピーに対して mv しても、copy_dir 自身の
  # settings.machine.json は移動されずに残ってしまい、次の deploy で
  # 新しい世代へ再度コピーされて移行を無限に繰り返す(固定パスは既に
  # 移行済みなので、2回目以降は必ず内容不一致でエラー停止する)。この
  # 退化を検知する。
  if [ -e "$copy_dir/claude/settings.machine.json" ]; then
    fail "移行元(ソースツリー)の settings.machine.json が実際に消える(残っている: $copy_dir/claude/settings.machine.json)"
  else
    pass "移行元(ソースツリー)の settings.machine.json が実際に消える"
  fi
  assert_symlink "$sbx/.claude/settings.machine.json" "$fixed_path"
  if printf '%s' "$out" | grep -qF "Migrated"; then
    pass "移行した旨がログに出る"
  else
    fail "移行した旨がログに出る"
  fi

  # 上記の退化(世代側コピーだけを消す)が起きると、移行後に人間が
  # ~/.claude/settings.machine.json(固定パスの実体)を編集するだけで、
  # 次のdeployが「固定パス/旧パスの内容が異なる」エラーで必ず止まる
  # (レビューで実際にサンドボックス実測した再現手順そのもの)。
  # ソースツリー側の残骸("smokeTestMarker")と食い違う内容に人間が
  # 編集したと見立てて、同じソースツリーからの2回目のdeployが
  # 何のエラーも無く成功することを直接確認する。
  printf '{"humanEditedMarker":"edited-after-migration"}\n' >"$fixed_path"
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "移行後に固定パスを編集した状態での同じソースツリーからの2回目deployが失敗しない(exit=$rc、移行の無限ループ退化)"
    log "$out"
  else
    pass "移行後に固定パスを編集した状態での同じソースツリーからの2回目deployが失敗しない(移行の無限ループ退化なし)"
  fi
  if grep -q "humanEditedMarker" "$sbx/.claude/settings.json" 2>/dev/null; then
    pass "2回目deploy後もsettings.jsonは人間が編集した固定パスの内容を反映している"
  else
    fail "2回目deploy後もsettings.jsonは人間が編集した固定パスの内容を反映している"
  fi
}

# ── シナリオ10b: 学習した allow が deploy 越しに保全される（孫2 設計3） ───

scenario_claude_allow_preservation() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ10b: 学習した allow が deploy 越しに保全される（孫2 設計3） ==="
  local sbx out rc copy_dir _count

  # --- ケースA: settings.machine.json 無しでも、既存生成物の allow が
  #     保全される。保全対象外の ask / deny（手で足された分。背景3-Aの再現）は
  #     引き継がれないこと。 ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude"
  cat >"$sbx/.claude/settings.json" <<'JSONEOF'
{
  "permissions": {
    "allow": ["Bash(git checkout *)", "Bash(smoke-learned-cmd *)"],
    "ask": ["Bash(git merge *)"],
    "deny": ["Read(./.env)"]
  }
}
JSONEOF

  out="$(run_deploy "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "machine.json無しでの学習allow保全deployが失敗 (exit=$rc)"
    log "$out"
  else
    if grep -qF '"Bash(smoke-learned-cmd *)"' "$sbx/.claude/settings.json"; then
      pass "machine.json無しでも既存の学習allowが保全される"
    else
      fail "machine.json無しでも既存の学習allowが保全される"
    fi
    if grep -qF '"Bash(git merge *)"' "$sbx/.claude/settings.json"; then
      fail "保全対象外のask(手動追加分)は引き継がれない(allowだけを保全するはずが ask も引きずっている)"
    else
      pass "保全対象外のask(手動追加分)は引き継がれない(allowだけを保全)"
    fi
    # ask / deny は1件でも残ると Grok の確認が残る（ADR DOC-2612140118）。
    if grep -qE '"(ask|deny)"' "$sbx/.claude/settings.json"; then
      fail "生成した settings.json に permissions.ask / deny が無い"
    else
      pass "生成した settings.json に permissions.ask / deny が無い"
    fi
  fi

  # --- 冪等性: 同じ状態で2回目を実行してもallowが増殖しない ---
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "学習allow保全ありでの2回目deployが失敗 (exit=$rc、冪等性なし)"
  else
    _count="$(grep -cF '"Bash(smoke-learned-cmd *)"' "$sbx/.claude/settings.json")"
    if [ "$_count" = "1" ]; then
      pass "2回目のdeployでもallowが重複しない(冪等)"
    else
      fail "2回目のdeployでallowが重複増殖した(件数=$_count)"
    fi
  fi

  # --- ケースB: 既存生成物が壊れたJSONでもdeployを失敗させない ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude"
  printf '{ this is not valid json' >"$sbx/.claude/settings.json"
  out="$(run_deploy "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "既存settings.jsonが壊れたJSONでもdeployは失敗しない (exit=$rc)"
    log "$out"
  else
    pass "既存settings.jsonが壊れたJSONでもdeployは失敗しない"
    if python3 -m json.tool "$sbx/.claude/settings.json" >/dev/null 2>&1; then
      pass "既存settings.jsonが壊れたJSONでも生成物自体はvalid JSONになる"
    else
      fail "既存settings.jsonが壊れたJSONでも生成物自体はvalid JSONになる"
    fi
  fi

  # --- ケースC: settings.machine.json あり + 既存allow ---
  # (両方のソース由来のallowが共存すること。machine.jsonのallow結合と
  #  孫2の既存allow保全は別経路なので、片方だけ効いていないかを検知する)
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude"
  cat >"$sbx/.claude/settings.json" <<'JSONEOF'
{
  "permissions": {
    "allow": ["Bash(smoke-learned-cmd-2 *)"]
  }
}
JSONEOF
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  cat >"$copy_dir/claude/settings.machine.json" <<'JSONEOF'
{
  "permissions": {
    "allow": ["Bash(git fetch *)"]
  }
}
JSONEOF
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "machine.jsonありでの学習allow保全deployが失敗 (exit=$rc)"
    log "$out"
  else
    if grep -qF '"Bash(smoke-learned-cmd-2 *)"' "$sbx/.claude/settings.json" &&
      grep -qF '"Bash(git fetch *)"' "$sbx/.claude/settings.json"; then
      pass "machine.jsonありでも既存の学習allowとmachine側allowの両方が残る"
    else
      fail "machine.jsonありでも既存の学習allowとmachine側allowの両方が残る"
    fi
  fi

  # --- ケースD: --dry-run は実ファイルを書き換えず、保全予定件数だけ報告する ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude"
  cat >"$sbx/.claude/settings.json" <<'JSONEOF'
{
  "permissions": {
    "allow": ["Bash(smoke-learned-cmd-3 *)"]
  }
}
JSONEOF
  out="$(run_deploy "$sbx" --dry-run --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "学習allowありでの--dry-runが失敗 (exit=$rc)"
    log "$out"
  else
    if printf '%s' "$out" | grep -qE "Would preserve 1 learned permissions.allow"; then
      pass "--dry-runで保全予定件数が報告される"
    else
      fail "--dry-runで保全予定件数が報告される"
    fi
    # 実際にマージが走っていればbase由来の"model"キーが書き込まれるはず。
    # それが無いことで「dry-runなのに実ファイルへ書いた」退化を検知する。
    if grep -q '"model"' "$sbx/.claude/settings.json" 2>/dev/null; then
      fail "--dry-runでも既存settings.jsonの内容は変更されない(実際に書き込まれた)"
    else
      pass "--dry-runでも既存settings.jsonの内容は変更されない"
    fi
  fi
}

# ── シナリオ10c: settings.machine.json の固定パス化（孫6・設計6）────────
# 案A（世代経由の状態ファイル方式）を却下した理由そのものの回帰検知:
# machine.json を持たないソースツリーから deploy しても、固定パスの
# 既存 machine 設定が失われないこと。加えて、初回deployでの空{}作成
# (--dry-runでは作らない)と、固定パス/旧パスの内容が食い違う場合に
# deployが自動でどちらかを採用せず停止することを検証する。

scenario_claude_machine_json_fixed_path() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ10c: settings.machine.json の固定パス化(孫6) ==="
  local sbx prefix fixed_path out rc copy_dir_a copy_dir_b

  # --- (1) 初回deploy: 固定パスに何も無ければ空の{}が作られる ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  fixed_path="$prefix/settings.machine.json"

  out="$(run_deploy "$sbx" --dry-run --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "machine.json無し状態でのdeploy-all.sh --dry-run --only claudeが失敗 (exit=$rc)"
    log "$out"
  else
    assert_not_exists "$fixed_path"
  fi

  out="$(run_deploy "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "machine.json無し状態でのdeploy-all.sh --force --only claudeが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if [ "$(cat "$fixed_path" 2>/dev/null)" = "{}" ]; then
    pass "固定パスに機械設定が無ければ空の{}が作られる"
  else
    fail "固定パスに機械設定が無ければ空の{}が作られる(内容: $(cat "$fixed_path" 2>/dev/null))"
  fi
  assert_symlink "$sbx/.claude/settings.machine.json" "$fixed_path"

  # --- (2) machine.json を持たないソースツリーから再deployしても、固定
  #     パスの既存内容(このケースでは人間が編集したと見立てた内容)は
  #     失われない。案A却下理由そのものの最重要回帰。 ---
  printf '{"humanEditedMarker":"kept-across-deploys"}\n' >"$fixed_path"

  copy_dir_a="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir_a")
  copy_repo_snapshot "$copy_dir_a"
  # このコピーは claude/settings.machine.json を持たない(=傘や孫の
  # ワークツリーを模している)。

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir_a/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "machine.jsonを持たないソースツリーからのdeployが失敗 (exit=$rc)"
    log "$out"
  else
    if grep -q "humanEditedMarker" "$fixed_path" 2>/dev/null; then
      pass "machine.jsonを持たないソースツリーからdeployしても固定パスの既存内容が失われない"
    else
      fail "machine.jsonを持たないソースツリーからdeployしても固定パスの既存内容が失われない"
    fi
    if grep -q "humanEditedMarker" "$sbx/.claude/settings.json" 2>/dev/null; then
      pass "固定パスの既存内容が生成物(settings.json)にも引き続きマージされる"
    else
      fail "固定パスの既存内容が生成物(settings.json)にも引き続きマージされる"
    fi
  fi

  # --- (3) 固定パスと旧パス(ソースツリー相対)の両方に存在し、内容が
  #     同じなら警告のみで続行する ---
  copy_dir_b="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir_b")
  copy_repo_snapshot "$copy_dir_b"
  printf '{"humanEditedMarker":"kept-across-deploys"}\n' >"$copy_dir_b/claude/settings.machine.json"

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir_b/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "固定パス/旧パスの内容が同じ場合のdeployが失敗 (exit=$rc)"
    log "$out"
  else
    pass "固定パス/旧パスの内容が同じ場合はdeployが続行する"
    if printf '%s' "$out" | grep -qF "superseded"; then
      pass "旧パスが無視される旨の警告が出る"
    else
      fail "旧パスが無視される旨の警告が出る"
    fi
  fi

  # --- (4) 固定パスと旧パスの内容が異なる場合は、どちらかを自動で採用
  #     せずエラーで停止する。settings.jsonは書き換えられない。 ---
  printf '{"conflictingMarker":"old-path-value"}\n' >"$copy_dir_b/claude/settings.machine.json"
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir_b/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    fail "固定パス/旧パスの内容が異なる場合、deployがエラーで停止する (exit=0のままだった)"
  else
    pass "固定パス/旧パスの内容が異なる場合、deployがエラーで停止する (exit=$rc)"
  fi
  if printf '%s' "$out" | grep -qF "DIFFERENT content"; then
    pass "内容が異なる旨のエラーメッセージが出る"
  else
    fail "内容が異なる旨のエラーメッセージが出る"
  fi
  if grep -q "humanEditedMarker" "$fixed_path" 2>/dev/null && ! grep -q "conflictingMarker" "$fixed_path" 2>/dev/null; then
    pass "衝突時、固定パスの内容は書き換えられない"
  else
    fail "衝突時、固定パスの内容は書き換えられない"
  fi
  if grep -q "conflictingMarker" "$copy_dir_b/claude/settings.machine.json" 2>/dev/null; then
    pass "衝突時、旧パスのファイルも移動・削除されない"
  else
    fail "衝突時、旧パスのファイルも移動・削除されない"
  fi
  if grep -q "conflictingMarker" "$sbx/.claude/settings.json" 2>/dev/null; then
    fail "衝突時、settings.jsonが誤った内容で書き換わっていない(書き換わってしまった)"
  else
    pass "衝突時、settings.jsonが誤った内容で書き換わっていない"
  fi
}

# ── シナリオ10d: CLAUDE.machine.md の固定パス化（孫1・設計1）────────────
# settings.machine.json（シナリオ10c）と同じ「世代を経由しない固定パス」
# パターンだが、こちらには移行元（旧・ソースツリー相対パス）が無い
# （計画書 DOC-2609162320 設計1）。回帰の核心は settings.machine.json と
# 同じ: 固定パスに実体が無ければ空ファイルが作られる（--dry-run では
# 作られない）ことと、CLAUDE.machine.md を持たないソースツリーから
# deploy しても、固定パスの既存内容（人間の人格のパーソナライズ設定）が失われないこと。

scenario_claude_machine_md_fixed_path() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ10d: CLAUDE.machine.md の固定パス化(孫1) ==="
  local sbx prefix fixed_path out rc copy_dir

  # --- (1) 初回deploy: 固定パスに何も無ければ空ファイルが作られる ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  fixed_path="$prefix/CLAUDE.machine.md"

  out="$(run_deploy "$sbx" --dry-run --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "CLAUDE.machine.md無し状態でのdeploy-all.sh --dry-run --only claudeが失敗 (exit=$rc)"
    log "$out"
  else
    assert_not_exists "$fixed_path"
  fi

  out="$(run_deploy "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "CLAUDE.machine.md無し状態でのdeploy-all.sh --force --only claudeが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if [ "$(cat "$fixed_path" 2>/dev/null)" = "" ]; then
    pass "固定パスにパーソナライズ設定が無ければ空ファイルが作られる"
  else
    fail "固定パスにパーソナライズ設定が無ければ空ファイルが作られる(内容: $(cat "$fixed_path" 2>/dev/null))"
  fi
  assert_symlink "$sbx/.claude/CLAUDE.machine.md" "$fixed_path"

  # --- (2) CLAUDE.machine.md を持たないソースツリーから再deployしても、
  #     固定パスの既存内容(人間が編集したと見立てた内容)は失われない。
  #     案A(世代経由の状態ファイル方式)を却下した理由そのものの回帰。 ---
  printf 'テスト用の口調の指定。\n' >"$fixed_path"

  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  # このコピーは claude/CLAUDE.machine.md を持たない（そもそもこの
  # ファイルはどのソースツリーにも存在し得ない — 固定パス専用の実体
  # であって配布物ではないため。傘や孫のワークツリーを模している）。

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "CLAUDE.machine.mdを持たないソースツリーからのdeployが失敗 (exit=$rc)"
    log "$out"
  else
    if grep -q "テスト用の口調の指定" "$fixed_path" 2>/dev/null; then
      pass "CLAUDE.machine.mdを持たないソースツリーからdeployしても固定パスの既存内容が失われない"
    else
      fail "CLAUDE.machine.mdを持たないソースツリーからdeployしても固定パスの既存内容が失われない"
    fi
  fi
  assert_symlink "$sbx/.claude/CLAUDE.machine.md" "$fixed_path"

  # --- (3) 固定パス(symlinkの向き先)への書き込みがdeployをまたいで残る
  #     こと（編集即反映の裏付け。symlink経由の書き込みは固定パスへ
  #     そのまま届くため、実際には(2)と同じ経路だが、$HOME側のsymlink
  #     経由で書いたことを明示的に確認する）。 ---
  printf 'マシンローカルに上書きした口調\n' >"$sbx/.claude/CLAUDE.machine.md"
  if [ "$(cat "$fixed_path" 2>/dev/null)" = "マシンローカルに上書きした口調" ]; then
    pass "\$HOME側のsymlink経由の書き込みが固定パスの実体へ届く"
  else
    fail "\$HOME側のsymlink経由の書き込みが固定パスの実体へ届く"
  fi
}

# ── シナリオ10e: opencode.json の instructions 経由での CLAUDE.machine.md 反映
#     （孫2・設計3、ADR DOC-2609162327 §5）─────────────────────────────────
# 案1（opencode.json 自身のディレクトリからの相対パス）は成立せず、
# `~/.claude/CLAUDE.machine.md`（$XDG_CONFIG_HOME に依存しないClaude Code側の
# 固定パスsymlink）を直接指す案2を採った、という決着そのものの回帰を守る:
# (1) claude も一緒にデプロイした場合、固定パスへの書き込みが
#     ~/.claude/CLAUDE.machine.md 経由で即座に読める(編集即反映)こと。
# (2) --only opencode のように claude を一度もデプロイしていない場合でも
#     opencode 自体のdeployは失敗せず、単に~/.claude/CLAUDE.machine.mdが
#     存在しないまま(グレースフルな劣化)になること。
# (3) uninstall --only opencode は opencode 側のsymlinkだけを撤去し、
#     固定パスの実体(CLAUDE.machine.md)には触れないこと。

scenario_opencode_machine_md_instructions() {
  if ! has_tool opencode; then
    return
  fi
  log "=== シナリオ10e: opencode.jsonのinstructions経由でのCLAUDE.machine.md反映(孫2) ==="
  local sbx prefix out rc fixed_path expected_jsonc

  # --- (1) claude も対象に含めてデプロイ: 編集即反映の確認 ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  fixed_path="$prefix/CLAUDE.machine.md"
  mkdir -p "$sbx/.config/opencode"

  if has_tool claude; then
    out="$(run_deploy "$sbx" --dry-run --only opencode,claude 2>&1)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      fail "opencode,claude の deploy-all.sh --dry-run が失敗 (exit=$rc)"
      log "$out"
    else
      assert_not_exists "$sbx/.config/opencode/opencode.json"
      assert_not_exists "$fixed_path"
    fi

    out="$(run_deploy "$sbx" --force --only opencode,claude 2>&1)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      fail "opencode,claude の deploy-all.sh --force が失敗 (exit=$rc)"
      log "$out"
      return
    fi
    assert_symlink "$sbx/.config/opencode/opencode.json" "$prefix/current/opencode/opencode.json"
    if grep -qF '.claude/CLAUDE.machine.md' "$sbx/.config/opencode/opencode.json" 2>/dev/null; then
      pass "opencode.json の instructions が ~/.claude/CLAUDE.machine.md を指している"
    else
      fail "opencode.json の instructions が ~/.claude/CLAUDE.machine.md を指している"
    fi

    printf 'OpenCodeからも読めるべき人格のパーソナライズ\n' >"$fixed_path"
    # OpenCode 自身の instructions 解決(~/ 展開 → glob) は再現せず、
    # opencode.json が指す先を辿った実体が固定パスと一致することだけを
    # 確認する(instruction.ts の glob ロジック自体はADRで読んだソースを
    # 根拠とし、ここでは配布側の配線だけを検証する)。
    if [ "$(cat "$sbx/.claude/CLAUDE.machine.md" 2>/dev/null)" = "OpenCodeからも読めるべき人格のパーソナライズ" ]; then
      pass "固定パスへの書き込みが ~/.claude/CLAUDE.machine.md(opencode.jsonの参照先)経由で即座に読める"
    else
      fail "固定パスへの書き込みが ~/.claude/CLAUDE.machine.md(opencode.jsonの参照先)経由で即座に読める"
    fi

    # --- (3) uninstall --only opencode: opencode側のsymlinkだけ撤去され、
    #     claudeのCLAUDE.machine.mdやその固定パス実体には触れない ---
    out="$(run_uninstall "$sbx" --force --only opencode 2>&1)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      fail "uninstall.sh --force --only opencode が失敗 (exit=$rc)"
      log "$out"
    else
      pass "uninstall.sh --force --only opencode が成功"
    fi
    assert_not_exists "$sbx/.config/opencode/opencode.json"
    assert_symlink "$sbx/.claude/CLAUDE.machine.md" "$fixed_path"
    if [ "$(cat "$fixed_path" 2>/dev/null)" = "OpenCodeからも読めるべき人格のパーソナライズ" ]; then
      pass "uninstall --only opencode の後も固定パスの実体(人格のパーソナライズ)が消えない"
    else
      fail "uninstall --only opencode の後も固定パスの実体(人格のパーソナライズ)が消えない"
    fi
  fi

  # --- (2) claude を一度もデプロイしないマシンでの劣化確認 ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  mkdir -p "$sbx/.config/opencode"

  out="$(run_deploy "$sbx" --force --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "claude抜きでの deploy-all.sh --force --only opencode が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  pass "claudeを一度もデプロイしていなくても opencode 単体のdeployは成功する"
  assert_symlink "$sbx/.config/opencode/opencode.json" "$prefix/current/opencode/opencode.json"
  # claudeを一度もデプロイしていないので ~/.claude 自体が無く、
  # opencode.json が参照する ~/.claude/CLAUDE.machine.md も存在しない
  # (エラーにはならず「パーソナライズ指定なし」に自然劣化する — ADR
  # DOC-2609162327 §5.2 のトレードオフそのものの回帰)。
  assert_not_exists "$sbx/.claude/CLAUDE.machine.md"

  out="$(run_uninstall "$sbx" --force --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "claude抜きでの uninstall.sh --force --only opencode が失敗 (exit=$rc)"
    log "$out"
  else
    pass "claude抜きでの uninstall.sh --force --only opencode が成功"
  fi
  assert_not_exists "$sbx/.config/opencode/opencode.json"

  # --- (4) 3ファイル(opencode.jsonc/opencode.json/config.json)とも無いマシン:
  #     OpenCode自身の設定UI書き込み(updateGlobal())が配布物のsymlinkへ
  #     向かわないよう、symlinkを張る前にマシンローカルなopencode.jsoncを
  #     実ファイルとして作る（レビュー指摘・ADR DOC-2609162327 §5.3.1。
  #     初版はstate_files_for_tool()に乗せて『検知して--adopt-stateで
  #     取り込む』設計にしたが、取り込み先がマシン固有設定・認証情報を
  #     含みうる全マシン共有の配布物になるため撤回し、書き戻し自体を
  #     防ぐ設計にした）---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.config/opencode"

  out="$(run_deploy "$sbx" --dry-run --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "3ファイルとも無い状態でのdeploy-all.sh --dry-run --only opencodeが失敗 (exit=$rc)"
    log "$out"
  else
    assert_not_exists "$sbx/.config/opencode/opencode.jsonc"
  fi

  out="$(run_deploy "$sbx" --force --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "3ファイルとも無い状態でのdeploy-all.sh --force --only opencodeが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if [ -f "$sbx/.config/opencode/opencode.jsonc" ] && [ ! -L "$sbx/.config/opencode/opencode.jsonc" ]; then
    pass "opencode.jsoncが実ファイル(symlinkでない)として作られる"
  else
    fail "opencode.jsoncが実ファイル(symlinkでない)として作られる"
  fi
  # ヒアドキュメントの区切り文字を引用符で囲むことで $schema をシェル展開の
  # 対象外にする(printf引数の単一引用符リテラルよりshellcheck SC2016を
  # 誘発しない)。opencode/deploy.shが実際に書き込む中身と同じ構成。
  expected_jsonc="$(
    cat <<'JSONC_EOF'
{"$schema": "https://opencode.ai/config.json"}
JSONC_EOF
  )"
  if [ "$(cat "$sbx/.config/opencode/opencode.jsonc" 2>/dev/null)" = "$expected_jsonc" ]; then
    pass "opencode.jsoncの中身がschemaのみ(instructionsを含まない)"
  else
    fail "opencode.jsoncの中身がschemaのみ(instructionsを含まない): $(cat "$sbx/.config/opencode/opencode.jsonc" 2>/dev/null)"
  fi
  # instructionsキーが無いため5.3.2の警告は出ない。「Created ... opencode.jsonc」
  # という成功ログ自体もファイル名を含むため、grepは警告メッセージ特有の
  # 文言で絞る(単なるファイル名一致だと上のCreatedログに誤ヒットする)。
  if printf '%s' "$out" | grep -qF "declares its own"; then
    fail "instructionsの無いopencode.jsoncでは警告が出ない(deployが作った直後のschema-onlyな状態)"
  else
    pass "instructionsの無いopencode.jsoncでは警告が出ない(deployが作った直後のschema-onlyな状態)"
  fi

  # opencode.jsoncがstate file扱いされていないこと(state_files_for_tool()に
  # opencode armが無いこと)の回帰確認: 世代側のopencode.jsonを書き換えて
  # 再deployしても、状態ファイル書き戻しとして検知されない(検知されるなら
  # 「Plugin/state lockfile changed since last deploy」で停止するはず)。
  # このサンドボックスにはTTYが無いため、--forceを付けない限り
  # deploy-all.shは(検知の有無によらず)最終的に「stdin is not a
  # terminal」で失敗する(exit=1は両ケースで共通なので判定に使えない)。
  # シナリオ27(nvim/lazy-lock.json)と同じ書き換え方。
  wait_for_next_second
  printf '{"tampered": true}\n' >"$(current_target_for "$sbx")/opencode/opencode.json"
  out="$(run_deploy "$sbx" --only opencode </dev/null 2>&1)"
  if printf '%s' "$out" | grep -qF "Plugin/state lockfile changed"; then
    fail "opencode.jsonの世代側改変は状態ファイル書き戻しとして検知されない(state_files_for_tool()にopencode armが無い)"
    log "$out"
  else
    pass "opencode.jsonの世代側改変は状態ファイル書き戻しとして検知されない(state_files_for_tool()にopencode armが無い)"
  fi

  # --- (4') 既存の実ファイルopencode.jsonだけがある(opencode.jsoncは無い)
  #     状態でのdeploy: それでもopencode.jsoncが実ファイルとして作られる
  #     こと（レビュー再指摘。ADR DOC-2609162327 §5.3.1第2版の回帰確認。
  #     「3ファイルとも無い場合だけ作る」という条件では、既存の
  #     opencode.jsonがsymlink_backupで退避された後に候補がsymlinkだけに
  #     なり、この確認が取りこぼされていた）---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.config/opencode"
  printf '{"provider": {"custom": {"baseURL": "https://example.com"}}}\n' >"$sbx/.config/opencode/opencode.json"

  out="$(run_deploy "$sbx" --force --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "既存の実ファイルopencode.jsonだけがある状態でのdeployが失敗 (exit=$rc)"
    log "$out"
  else
    if [ -f "$sbx/.config/opencode/opencode.jsonc" ] && [ ! -L "$sbx/.config/opencode/opencode.jsonc" ]; then
      pass "既存の実ファイルopencode.jsonだけがある状態でもopencode.jsoncが実ファイルとして作られる"
    else
      fail "既存の実ファイルopencode.jsonだけがある状態でもopencode.jsoncが実ファイルとして作られる"
    fi
    # opencode.json(既存の実ファイル)自体はsymlink_backupで退避されて
    # symlinkに置き換わる(既存の挙動どおり)。
    assert_symlink "$sbx/.config/opencode/opencode.json" "$(dotfiles_prefix_for "$sbx")/current/opencode/opencode.json"
    assert_exists "$sbx/.config/opencode/opencode.json.backup"
  fi

  # --- (5) 既存opencode.jsonc(instructionsなし)がある場合: 上書きされず、
  #     警告も出ない ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.config/opencode"
  printf '{"provider": {"custom": {"baseURL": "https://example.com"}}}\n' >"$sbx/.config/opencode/opencode.jsonc"

  out="$(run_deploy "$sbx" --force --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "instructionsの無い既存opencode.jsoncがある状態でのdeployが失敗 (exit=$rc)"
    log "$out"
  else
    if [ "$(cat "$sbx/.config/opencode/opencode.jsonc" 2>/dev/null)" = '{"provider": {"custom": {"baseURL": "https://example.com"}}}' ]; then
      pass "instructionsの無い既存opencode.jsoncはdeployで上書きされない"
    else
      fail "instructionsの無い既存opencode.jsoncはdeployで上書きされない"
    fi
    if printf '%s' "$out" | grep -qF "opencode.jsonc"; then
      fail "instructionsの無い既存opencode.jsoncでは警告が出ない"
    else
      pass "instructionsの無い既存opencode.jsoncでは警告が出ない"
    fi
  fi

  # --- (6) 既存opencode.jsonc(instructionsあり)が併存する場合: 上書きされず、
  #     instructionsがjsonc側で黙って上書きされる旨の警告が出る
  #     （レビュー指摘・ADR DOC-2609162327 §5.3.2）---
  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.config/opencode"
  printf '{"instructions": ["独自のルール.md"]}\n' >"$sbx/.config/opencode/opencode.jsonc"

  out="$(run_deploy "$sbx" --force --only opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "opencode.jsonc併存下でのdeploy-all.sh --force --only opencodeが失敗 (exit=$rc)"
    log "$out"
  else
    if printf '%s' "$out" | grep -qF "opencode.jsonc"; then
      pass "instructionsのあるopencode.jsonc併存時にdeployが警告を出す"
    else
      fail "instructionsのあるopencode.jsonc併存時にdeployが警告を出す"
    fi
  fi
  # jsonc自体は既存の実ファイルなのでsymlink_backupの対象ではない
  # (opencode.jsonという別名にだけ配る)。deployで書き換わっていないことも
  # 確認する。
  if [ "$(cat "$sbx/.config/opencode/opencode.jsonc" 2>/dev/null)" = '{"instructions": ["独自のルール.md"]}' ]; then
    pass "instructionsのあるopencode.jsonc自体はdeployで書き換わらない"
  else
    fail "instructionsのあるopencode.jsonc自体はdeployで書き換わらない"
  fi
}

# ── シナリオ10f: Codex 向け連結生成物の固定パス化（孫3・設計4、ADR
#     DOC-2609162327 §6）─────────────────────────────────────────────────
# Codex には @include 相当の追加読み込み手段が無い（AGENTS.override.md は
# 存在しても置き換えであって追加読み込みではないことを確認済み — ADR §6.1）
# ため、claude/CLAUDE.md + CLAUDE.machine.md を連結生成した実ファイルを
# 世代を経由しない固定パスに置く、という決着そのものの回帰を守る:
# (1) 生成物が claude/CLAUDE.md の内容と CLAUDE.machine.md の内容を両方含み、
#     CLAUDE.machine.md を書き換えて再deployすると反映されること。
# (2) 生成物が世代ディレクトリ・current 配下ではなく、prefix 直下の固定
#     パスに置かれること（dev モードでソースツリーを汚さないための核心）。
# (3) --dry-run では生成物が作られないこと。
# (4) CLAUDE.machine.md が空/存在しなくても生成が壊れないこと。
# (5) uninstall で生成物は撤去されるが、CLAUDE.machine.md の実体は消えないこと。

scenario_codex_generated_agents_md() {
  if ! has_tool codex; then
    return
  fi
  log "=== シナリオ10f: Codex向け連結生成物の固定パス化(孫3) ==="
  local sbx prefix out rc generated fixed_machine_md

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  generated="$prefix/codex/AGENTS.md"
  fixed_machine_md="$prefix/CLAUDE.machine.md"
  mkdir -p "$sbx/.codex"

  # --- (3) --dry-run では生成しない ---
  out="$(run_deploy "$sbx" --dry-run --only codex 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "codex単体のdeploy-all.sh --dry-runが失敗 (exit=$rc)"
    log "$out"
  else
    assert_not_exists "$generated"
  fi

  # --- (4) CLAUDE.machine.md が存在しない状態でも生成が壊れない ---
  out="$(run_deploy "$sbx" --force --only codex 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "CLAUDE.machine.md無し状態でのdeploy-all.sh --force --only codexが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_exists "$generated"
  if grep -q '傘ブランチへの引き継ぎ判断' "$generated" 2>/dev/null; then
    pass "CLAUDE.machine.md無しでも生成物にclaude/CLAUDE.mdの内容が含まれる"
  else
    fail "CLAUDE.machine.md無しでも生成物にclaude/CLAUDE.mdの内容が含まれる"
  fi
  assert_symlink "$sbx/.codex/AGENTS.md" "$generated"

  # --- (2) 生成物が世代/currentの外、prefix直下の固定パスにあること ---
  case "$generated" in
    "$prefix/generations/"* | "$prefix/current/"*)
      fail "生成物が世代/current配下ではなく固定パスに置かれている (実際: $generated)"
      ;;
    "$prefix/"*)
      pass "生成物が世代/current配下ではなく固定パスに置かれている"
      ;;
    *)
      fail "生成物が世代/current配下ではなく固定パスに置かれている (実際: $generated)"
      ;;
  esac

  # --- (1) CLAUDE.machine.md を書き換えて再deployすると反映される ---
  printf 'テスト用の口調の指定。\n' >"$fixed_machine_md"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only codex 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "CLAUDE.machine.md書き換え後のdeploy-all.sh --force --only codexが失敗 (exit=$rc)"
    log "$out"
  else
    if grep -q 'テスト用の口調の指定' "$generated" 2>/dev/null; then
      pass "CLAUDE.machine.mdの書き換えが再deployで生成物へ反映される"
    else
      fail "CLAUDE.machine.mdの書き換えが再deployで生成物へ反映される"
    fi
    if grep -q '傘ブランチへの引き継ぎ判断' "$generated" 2>/dev/null; then
      pass "再生成後も生成物にclaude/CLAUDE.mdの内容が含まれる"
    else
      fail "再生成後も生成物にclaude/CLAUDE.mdの内容が含まれる"
    fi
  fi

  # --- (5) uninstall: 生成物は撤去されるが、CLAUDE.machine.mdの実体は残る ---
  out="$(run_uninstall "$sbx" --force --only codex 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only codexが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$sbx/.codex/AGENTS.md"
  assert_not_exists "$generated"
  if [ "$(cat "$fixed_machine_md" 2>/dev/null)" = "テスト用の口調の指定。" ]; then
    pass "uninstall --only codex の後もCLAUDE.machine.mdの実体は消えない"
  else
    fail "uninstall --only codex の後もCLAUDE.machine.mdの実体は消えない"
  fi
}

# ── シナリオ10g: persona CLI（bin/persona。孫3・設計4の未解決論点3）────────
# 連結生成ロジック自体（generate_codex_agents_md）の回帰はシナリオ10fが
# codex/deploy.sh 経由で守っている。ここで確認するのは persona 固有の配線:
# (1) --regen は $EDITOR を起動しない。
# (2) デフォルト（引数無し）は $EDITOR を起動してCLAUDE.machine.mdを編集させ、
#     閉じたら自動でCodex向け生成物を再生成する。
# (3) Codexがこのマシンに未導入なら、再生成をスキップして正常終了する
#     （codex/deploy.sh と同じ判断基準）。

scenario_persona_cli() {
  if ! has_tool bin || ! has_tool codex; then
    return
  fi
  log "=== シナリオ10g: persona CLI(bin/persona) ==="
  local sbx prefix out rc generated editor_marker editor_script

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  generated="$prefix/codex/AGENTS.md"
  mkdir -p "$sbx/.codex"

  # persona は resolve_deploy_src 経由で current を要求するため、先に
  # 通常のdeployを1回通しておく（codex単体で十分）。
  out="$(run_deploy "$sbx" --force --only codex 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "persona検証の前提となるdeploy-all.sh --force --only codexが失敗 (exit=$rc)"
    log "$out"
    return
  fi

  editor_marker="$sbx/editor-invoked"
  editor_script="$sbx/fake-editor.sh"
  cat >"$editor_script" <<'EOF'
#!/bin/sh
# 呼び出し元が $EDITOR="fake-editor.sh --flag" のように引数付きで渡す
# ケース（例: 実際の `code --wait`）も想定し、末尾の引数だけを編集対象パスとして扱う。
while [ "$#" -gt 1 ]; do
  shift
done
touch "$EDITOR_MARKER"
printf '偽エディタで書いた人格のパーソナライズ\n' >"$1"
EOF
  chmod +x "$editor_script"

  # --- (1) --regen は $EDITOR を起動しない ---
  rm -f "$editor_marker"
  sandbox_env "$sbx"
  out="$(env "${SANDBOX_ENV[@]}" EDITOR="$editor_script" EDITOR_MARKER="$editor_marker" "$REPO_ROOT/bin/persona" --regen 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "persona --regen が失敗 (exit=$rc)"
    log "$out"
  else
    pass "persona --regen が成功"
  fi
  assert_not_exists "$editor_marker"
  assert_exists "$generated"

  # --- (2) デフォルト（引数無し）は $EDITOR を起動し、閉じたら再生成する ---
  # $EDITOR に引数付き（`code --wait` 等を模した `fake-editor.sh --flag`）を
  # 設定しても起動できることも同時に確認する。
  rm -f "$editor_marker"
  sandbox_env "$sbx"
  out="$(env "${SANDBOX_ENV[@]}" EDITOR="$editor_script --flag" EDITOR_MARKER="$editor_marker" "$REPO_ROOT/bin/persona" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "persona(デフォルト)が失敗 (exit=$rc)"
    log "$out"
  else
    pass "persona(デフォルト)が成功"
  fi
  assert_exists "$editor_marker"
  if [ "$(cat "$prefix/CLAUDE.machine.md" 2>/dev/null)" = "偽エディタで書いた人格のパーソナライズ" ]; then
    pass "persona(デフォルト)が\$EDITORでCLAUDE.machine.mdを編集させた"
  else
    fail "persona(デフォルト)が\$EDITORでCLAUDE.machine.mdを編集させた"
  fi
  if grep -q '偽エディタで書いた人格のパーソナライズ' "$generated" 2>/dev/null; then
    pass "persona(デフォルト)が編集後に自動でCodex向け生成物を再生成した"
  else
    fail "persona(デフォルト)が編集後に自動でCodex向け生成物を再生成した"
  fi

  # --- (3) Codex未導入マシンでは再生成をスキップし、正常終了する ---
  rm -rf "$sbx/.codex"
  rm -f "$editor_marker"
  sandbox_env "$sbx"
  out="$(env "${SANDBOX_ENV[@]}" EDITOR="$editor_script" EDITOR_MARKER="$editor_marker" "$REPO_ROOT/bin/persona" --regen 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "Codex未導入マシンでのpersona --regenが失敗 (exit=$rc)"
    log "$out"
  else
    pass "Codex未導入マシンでのpersona --regenは正常終了する"
  fi
  if printf '%s' "$out" | grep -q "skipping regeneration"; then
    pass "Codex未導入マシンでは再生成をスキップする旨が報告される"
  else
    fail "Codex未導入マシンでは再生成をスキップする旨が報告される"
  fi
}

# ── シナリオ11: 旧方式(直リンク)skill symlinkの移行 + stale掃除 ──────────

scenario_skill_migration() {
  if ! has_tool skills; then
    return
  fi
  log "=== シナリオ11: 旧方式(直リンク)skill symlinkの移行 + stale掃除 ==="
  local sbx out rc skill_name prefix

  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude/skills"

  skill_name="$(list_repo_skills | head -n1)"
  if [ -z "$skill_name" ]; then
    log "  (skills/ 配下にスキルが無いためスキップ)"
    return
  fi

  # 旧方式(作業ツリー直リンク)の skill symlink を再現する。current 経由へ
  # 配布元が変わったことで、skills/deploy.sh の「Already correct symlink?」
  # の判定に一致しなくなり、バックアップ処理へ落ちる経路を通る(ADR §4.10)。
  ln -s "$REPO_ROOT/skills/$skill_name" "$sbx/.claude/skills/$skill_name"
  # 存在しないスキルを指す旧方式リンク(stale)も再現する。
  ln -s "$REPO_ROOT/skills/smoke-test-gone-skill" "$sbx/.claude/skills/smoke-test-gone-skill"
  # 分割前(claude/skills/)の綴りで作られた stale リンクも掃除対象である
  # こと。skills/ が独立ツールになる前にデプロイしたマシンには、この綴りの
  # リンクだけが残っている(ADR DOC-2608272128 §4.3)。
  ln -s "$REPO_ROOT/claude/skills/smoke-test-presplit-skill" "$sbx/.claude/skills/smoke-test-presplit-skill"

  out="$(run_deploy "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "旧方式skillリンクが存在する状態での deploy-all.sh --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  prefix="$(dotfiles_prefix_for "$sbx")"
  assert_symlink "$sbx/.claude/skills/$skill_name" "$prefix/current/skills/$skill_name"
  assert_not_exists "$sbx/.claude/skills-backup"

  if [ -L "$sbx/.claude/skills/smoke-test-gone-skill" ] || [ -e "$sbx/.claude/skills/smoke-test-gone-skill" ]; then
    fail "存在しないスキルを指す旧方式リンクが掃除される: $sbx/.claude/skills/smoke-test-gone-skill"
  else
    pass "存在しないスキルを指す旧方式リンクが掃除される"
  fi

  if [ -L "$sbx/.claude/skills/smoke-test-presplit-skill" ] || [ -e "$sbx/.claude/skills/smoke-test-presplit-skill" ]; then
    fail "分割前(claude/skills/)綴りのstaleリンクが掃除される: $sbx/.claude/skills/smoke-test-presplit-skill"
  else
    pass "分割前(claude/skills/)綴りのstaleリンクが掃除される"
  fi
}

# ── シナリオ11b: スキルが全エージェントへ配られ、未導入のエージェントは
#     スキップされる ────────────────────────────────────────────────────

scenario_skill_multi_agent_distribution() {
  if ! has_tool skills; then
    return
  fi
  log "=== シナリオ11b: skillが導入済み全エージェントへ配られ、未導入エージェントはスキップされる ==="
  local sbx prefix out rc skill_name codex_dir opencode_dir claude_dir

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  skill_name="$(list_repo_skills | head -n1)"
  if [ -z "$skill_name" ]; then
    log "  (skills/ 配下にスキルが無いためスキップ)"
    return
  fi

  # エージェントのホームが実在するかどうかだけが配布の条件（ADR
  # DOC-2608272128 §2.3）。claude と codex のホームだけ作り、opencode は
  # 作らない。sandbox_env が XDG_CONFIG_HOME を $sbx/.config へ差し替える
  # ので、opencode のホームは $sbx/.config/opencode になる。
  claude_dir="$sbx/.claude/skills"
  codex_dir="$sbx/.codex/skills"
  opencode_dir="$sbx/.config/opencode/skills"
  mkdir -p "$sbx/.claude" "$sbx/.codex"

  out="$(run_deploy "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_symlink "$claude_dir/$skill_name" "$prefix/current/skills/$skill_name"
  assert_symlink "$codex_dir/$skill_name" "$prefix/current/skills/$skill_name"
  # ホームが無いエージェントには何も作らない。skills ディレクトリごと
  # 生えていないことまで確認する（親を勝手に掘っていない証拠）。
  assert_not_exists "$opencode_dir"

  if printf '%s' "$out" | grep -q "Skipping opencode"; then
    pass "未導入エージェントはスキップされた旨が報告される"
  else
    fail "未導入エージェントはスキップされた旨が報告される"
  fi

  # --status のリンク健全性スキャンが、claude 以外のエージェント配下の
  # スキルリンクも見ていること。skill_links() が全エージェントを走査して
  # いなければ、ここが静かに抜け落ちる。
  out="$(run_deploy "$sbx" --status 2>&1)"
  if printf '%s' "$out" | grep -qF "$codex_dir/$skill_name"; then
    pass "--status のリンク健全性スキャンがcodex配下のskillリンクも列挙する"
  else
    fail "--status のリンク健全性スキャンがcodex配下のskillリンクも列挙する"
  fi

  # uninstall も全エージェント分を撤去すること。
  out="$(run_uninstall "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$claude_dir/$skill_name"
  assert_not_exists "$codex_dir/$skill_name"

  # どのエージェントからも参照が消えたので、配布実体まで片付いていること
  # （skills 以外のツールはこのサンドボックスに配っていない）。
  assert_not_exists "$prefix/generations"
  assert_not_exists "$prefix/current"
}

# ── シナリオ11c: codex/opencodeは導入済みエージェントだけにsymlinkされる ──

scenario_agent_instructions_not_installed_skip() {
  log "=== シナリオ11c: codex/opencodeは導入済みエージェントだけにsymlinkされる ==="
  local sbx prefix out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  # エージェントのホームが実在するかどうかだけが配布の条件（ADR
  # DOC-2608272128 §2.3、ADR DOC-2609072334）。codex だけホームを作り、
  # opencode は作らない。claude/deploy.sh はこのシナリオでは呼ばないが、
  # 世代には常に全ツール分がコピーされるので symlink 元の claude/CLAUDE.md
  # は存在する（DOC-2610150520-b「デプロイの仕組み」の --only の注記どおり）。
  mkdir -p "$sbx/.codex"

  out="$(run_deploy "$sbx" --force --only codex,opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only codex,opencode が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_symlink "$sbx/.codex/AGENTS.md" "$prefix/codex/AGENTS.md"
  # ホームが無いエージェントには何も作らない。opencode ディレクトリごと
  # 生えていないことまで確認する（親を勝手に掘っていない証拠）。
  assert_not_exists "$sbx/.config/opencode"

  if printf '%s' "$out" | grep -q "Skipping opencode"; then
    pass "未導入のopencodeはスキップされた旨が報告される"
  else
    fail "未導入のopencodeはスキップされた旨が報告される"
  fi

  # --status のリンク健全性スキャンは AVAILABLE_TOOLS を総なめする
  # (links_for_tool() 経由)。ここへ arm を足し忘れると codex/opencode は
  # 一覧から静かに抜け落ちる（uninstall.sh の「No link list defined」と
  # 同種の見落としがdeploy-all.sh --statusにも起こりうる、という懸念への
  # regression テスト）。
  out="$(run_deploy "$sbx" --status 2>&1)"
  if printf '%s' "$out" | grep -qF "$sbx/.codex/AGENTS.md"; then
    pass "--statusのリンク健全性スキャンが~/.codex/AGENTS.mdを列挙する"
  else
    fail "--statusのリンク健全性スキャンが~/.codex/AGENTS.mdを列挙する"
  fi
  if printf '%s' "$out" | grep -qF "$sbx/.config/opencode/AGENTS.md"; then
    pass "--statusのリンク健全性スキャンが未導入のopencode分も(MISSINGとして)列挙する"
  else
    fail "--statusのリンク健全性スキャンが未導入のopencode分も(MISSINGとして)列挙する"
  fi

  # uninstall はcodexだけ撤去する。導入済みかどうかを問わずAVAILABLE_TOOLS
  # を総なめするので、opencode(未導入)を含んでいても失敗しないことも確認。
  out="$(run_uninstall "$sbx" --force --only codex,opencode 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only codex,opencode が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$sbx/.codex/AGENTS.md"
  assert_not_exists "$prefix/codex/AGENTS.md"

  # grok も同じ条件: ホームが無ければ作らず、あれば rules/ へ固定パスの
  # CLAUDE.machine.md を指す symlink を張り、uninstall で外す。
  # 世代 ID は秒単位なので、直前のデプロイと同じ秒にならないよう待つ。
  sleep 1
  out="$(run_deploy "$sbx" --force --only grok 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "未導入の状態の deploy-all.sh --force --only grok が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$sbx/.grok"
  mkdir -p "$sbx/.grok"
  sleep 1
  out="$(run_deploy "$sbx" --force --only grok 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only grok が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_symlink "$sbx/.grok/rules/CLAUDE.machine.md" "$prefix/CLAUDE.machine.md"
  out="$(run_uninstall "$sbx" --force --only grok 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only grok が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$sbx/.grok/rules/CLAUDE.machine.md"
}

# ── シナリオ: Muse の settings.json への重ね合わせ ───────────────────────
# settings.json は Muse 自身も書く実ファイル（既読・同意・mcpServers）なので、
# 配る側が持たない項目を消さないこと、読めないときに壊さないことを固定する。
scenario_muse_settings() {
  if ! has_tool muse; then
    return
  fi
  log "── シナリオ: muse の settings.json の重ね合わせ"
  local sbx prefix dst before out rc
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  dst="$sbx/.config/muse/settings.json"

  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "未導入の状態の deploy-all.sh --force --only muse が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$sbx/.config/muse"

  mkdir -p "$sbx/.config/muse"
  printf '%s\n' '{"schema_version":2,"tui":{"theme":"old","notice_shown":true},"mcpServers":{"a":{"token":"dummy"}},"mine":1}' >"$dst"
  chmod 640 "$dst"
  # マシン固有の設定が無い状態で、既定が既存の値に勝つことを確かめる。
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  if grep -q '"theme": "dracula"' "$dst"; then
    pass "muse: 既定は既存の値に勝つ"
  else
    fail "muse: 既定が適用されていない"
    log "$out"
  fi

  printf '%s\n' '{"tui":{"theme":"machine"},"mine":2}' >"$prefix/muse-settings.machine.json"
  before="$(cat "$dst")"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only muse --dry-run 2>&1)"
  if [ "$(cat "$dst")" = "$before" ]; then
    pass "muse: --dry-run では書かない"
  else
    fail "muse: --dry-run で settings.json が書き換わった"
  fi

  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ] && python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
assert d == {"schema_version": 2, "tui": {"theme": "machine", "notice_shown": True},
             "mcpServers": {"a": {"token": "dummy"}}, "mine": 2}
' "$dst" && [ "$(find "$dst" -perm 640)" = "$dst" ]; then
    pass "muse: マシン固有 > 既定 > 既存 で重ね、他の項目と権限を残す"
  else
    fail "muse: 重ねた結果か権限が想定と違う (exit=$rc)"
    log "$out"
  fi

  # 中身が変わらなければ書かない（inode が変わらない）。
  before="$(find "$dst" -printf '%i' 2>/dev/null || stat -f %i "$dst")"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  if [ "$(find "$dst" -printf '%i' 2>/dev/null || stat -f %i "$dst")" = "$before" ]; then
    pass "muse: 2回目のデプロイは書かない"
  else
    fail "muse: 中身が同じなのに書き直した"
  fi

  printf '%s\n' '{broken' >"$dst"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ] && [ "$(cat "$dst")" = '{broken' ]; then
    pass "muse: 読めない settings.json は失敗として残す"
  else
    fail "muse: 読めない settings.json を扱えていない (exit=$rc)"
    log "$out"
  fi

  # 無かったファイルは、Muse が起動に要る schema_version を持って作る。
  rm "$dst" "$prefix/muse-settings.machine.json"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  if grep -q '"schema_version": 1' "$dst" 2>/dev/null; then
    pass "muse: 新規の settings.json に schema_version がある"
  else
    fail "muse: 新規の settings.json に schema_version が無い"
    log "$out"
  fi

  # 個人指示: ~/.config/muse/AGENTS.md は、claude/CLAUDE.md に CLAUDE.machine.md を
  # 埋め込んだ生成物への symlink になり、uninstall で生成物ごと消える。
  printf 'dummy-machine-line\n' >"$prefix/CLAUDE.machine.md"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only muse 2>&1)"
  assert_symlink "$sbx/.config/muse/AGENTS.md" "$prefix/muse/AGENTS.md"
  if grep -qx 'dummy-machine-line' "$prefix/muse/AGENTS.md" 2>/dev/null &&
    ! grep -q '^@~/.claude/CLAUDE.machine.md' "$prefix/muse/AGENTS.md" 2>/dev/null; then
    pass "muse: AGENTS.md に CLAUDE.machine.md が埋め込まれている"
  else
    fail "muse: 生成した AGENTS.md の中身が想定と違う"
    log "$out"
  fi

  out="$(run_uninstall "$sbx" --force --only muse 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    assert_real_file "$dst"
    assert_not_exists "$sbx/.config/muse/AGENTS.md"
    assert_not_exists "$prefix/muse"
  else
    fail "uninstall.sh --force --only muse が失敗 (exit=$rc)"
    log "$out"
  fi
}

# ── シナリオ: Grok の managed_config.toml ────────────────────────────────
# Grok 自身も組織の設定を同じパスへ同期するため、dotfiles の印が無いものは
# 配布でも uninstall でも触らないことを固定する。
scenario_grok_managed_config() {
  if ! has_tool grok; then
    return
  fi
  log "── シナリオ: grok の managed_config.toml"
  local sbx dst src out rc
  new_sandbox
  sbx="$SANDBOX_DIR"
  dst="$sbx/.grok/managed_config.toml"
  src="$REPO_ROOT/grok/managed_config.toml"
  mkdir -p "$sbx/.grok"

  out="$(run_deploy "$sbx" --force --only grok --dry-run 2>&1)"
  assert_not_exists "$dst"
  out="$(run_deploy "$sbx" --force --only grok 2>&1)"
  assert_real_file "$dst"
  if cmp -s "$src" "$dst"; then
    pass "grok: 配布元と同じ内容を書く"
  else
    fail "grok: managed_config.toml が配布元と違う"
    log "$out"
  fi

  rm "$dst"
  out="$(run_deploy "$sbx" --status 2>&1)"
  if printf '%s' "$out" | grep -q 'managed_config.toml is missing'; then
    pass "grok: --status が消えたことを出す"
  else
    fail "grok: --status が消えたことを出さない"
    log "$out"
  fi

  # 印の無いファイルと symlink は、配布も uninstall も触らない。
  local kind
  for kind in file symlink; do
    rm -f "$dst"
    printf '%s\n' '[ui]' >"$sbx/org.toml"
    if [ "$kind" = file ]; then
      cp "$sbx/org.toml" "$dst"
    else
      cp "$src" "$sbx/org.toml"
      ln -s "$sbx/org.toml" "$dst"
    fi
    cp "$sbx/org.toml" "$sbx/org.orig"
    wait_for_next_second
    out="$(run_deploy "$sbx" --force --only grok 2>&1)"
    rc=$?
    out="$out$(run_uninstall "$sbx" --force --only grok 2>&1)"
    if [ "$rc" -eq 0 ] && cmp -s "$sbx/org.orig" "$dst" &&
      { [ "$kind" = file ] || [ -L "$dst" ]; }; then
      pass "grok: dotfiles のものでない $kind は残す"
    else
      fail "grok: dotfiles のものでない $kind を書き換えた (exit=$rc)"
      log "$out"
    fi
  done

  rm -f "$dst"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only grok 2>&1)"
  out="$(run_uninstall "$sbx" --force --only grok 2>&1)"
  assert_not_exists "$dst"
}

# ── シナリオ12: デプロイ済み状態でのdry-runが作業ツリーへのリンクを提案しない ──

scenario_claude_dry_run_matches_deployed_state() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ12: デプロイ済み状態でのdry-runが作業ツリーへのリンクを提案しない ==="
  local sbx out rc only

  new_sandbox
  sbx="$SANDBOX_DIR"

  # skills も一緒に配る。SKILLS_DEPLOY_DIR と SKILLS_SRC_DIR の取り違えは
  # 「デプロイ済み状態への dry-run」でしか表に出ない(ADR DOC-2608272128)。
  only="claude"
  if has_tool skills; then
    only="claude,skills"
  fi

  out="$(run_deploy "$sbx" --force --only "$only" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "$only の初回 deploy-all.sh --force が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  # 世代IDは秒精度なので、直後の --dry-run が同一秒に収まると世代ID衝突で
  # 意図と無関係に失敗する。秒が変わるまで待ってから実行する。
  wait_for_next_second

  # デプロイ済みの状態に対して --dry-run を実行する。既に
  # current 経由で正しくリンクされているはずなので、計画には何も変更が
  # 無いはず。出力に作業ツリー(REPO_ROOT)のパスが混ざっていたら、dry-run
  # が「作業ツリーへ張り替える」という誤った計画を出している証拠になる
  # (このPRが廃止しようとしている直リンク方式そのもの)。
  out="$(run_deploy "$sbx" --dry-run --only "$only" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "デプロイ済み状態での deploy-all.sh --dry-run --only $only が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  # 出力全体には create_generation の DRY-RUN 計画(cp -a REPO_ROOT/<tool> ...)
  # が含まれ、これは作業ツリーのパスを含んでいて正常なので、出力全体に対して
  # grep すると必ず誤検知する。見るべきは symlink の向き先を報告する行だけ。
  if printf '%s' "$out" | grep -E "Would (symlink|replace)|Already linked" | grep -qF "$REPO_ROOT"; then
    fail "デプロイ済み状態でのdry-run計画のsymlink向き先に作業ツリーのパスが現れない"
    log "$out"
  else
    pass "デプロイ済み状態でのdry-run計画のsymlink向き先に作業ツリーのパスが現れない"
  fi

  if printf '%s' "$out" | grep -q "Already linked"; then
    pass "デプロイ済み状態でのdry-runは『既にリンク済み』と判定する(変更を提案しない)"
  else
    fail "デプロイ済み状態でのdry-runは『既にリンク済み』と判定する(変更を提案しない)"
  fi
}

# ── シナリオ13: current不在状態でのdry-runが配布実体の中身を計画できる ──

scenario_claude_dry_run_before_first_deploy() {
  if ! has_tool claude; then
    return
  fi
  log "=== シナリオ13: current不在状態でのdry-runが配布実体の中身を計画できる ==="
  local sbx copy_dir out rc skill prefix only

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"

  # settings.machine.json を置いた状態で、まだ一度も deploy していない
  # (current が存在しない)サンドボックスに対して --dry-run を実行する。
  # ここが指摘1・6のバグが実際に発現していた条件そのもの: current が
  # 無い状態では配布実体がまだ存在しないため、-f/-d による実在性判定を
  # 素朴に配布実体へ向けると「マージ対象なし」「スキルなし」に見えて
  # しまう(指摘1)。逆にその回避として列挙元を作業ツリーに振ったせいで
  # リンクの向き先まで作業ツリーになってしまったのが指摘6。シナリオ12
  # は「デプロイ済み」状態しか見ないためこの分岐を一度も通らず、この
  # シナリオを置き換えではなく追加する。
  cat >"$copy_dir/claude/settings.machine.json" <<'JSONEOF'
{
  "smokeTestMarker": "smoke-test-value"
}
JSONEOF

  only="claude"
  if has_tool skills; then
    only="claude,skills"
  fi

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --dry-run --only "$only" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "current不在状態での deploy-all.sh --dry-run --only $only が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if printf '%s' "$out" | grep -q "Would merge settings.json + settings.machine.json"; then
    pass "current不在でもsettings.machine.jsonありなら『マージ』の計画になる(コピーに退化しない)"
  else
    fail "current不在でもsettings.machine.jsonありなら『マージ』の計画になる(コピーに退化しない)"
  fi

  if has_tool skills; then
    while IFS= read -r skill; do
      [ -n "$skill" ] || continue
      if printf '%s' "$out" | grep -qF "Would symlink: $sbx/.claude/skills/$skill"; then
        pass "current不在でも配布対象のskillが計画に列挙される: $skill"
      else
        fail "current不在でも配布対象のskillが計画に列挙される: $skill"
      fi
    done <<EOF
$(list_repo_skills)
EOF

    # リンクの向き先は常に配布実体(current経由)でなければならない(指摘6の
    # 回帰)。列挙元だけ直っていてリンク先が作業ツリーのままの退化を検知
    # するため、Would symlink の行を配布実体prefixで確認する。
    prefix="$(dotfiles_prefix_for "$sbx")"
    if printf '%s' "$out" | grep "Would symlink:" | grep -qF "$prefix/current/skills/"; then
      pass "current不在でもskillのリンク先は配布実体(current経由)になる"
    else
      fail "current不在でもskillのリンク先は配布実体(current経由)になる"
    fi
  fi
}

# ── シナリオ14: 配布実体(generations/current)の後片付け ─────────────────

scenario_distribution_artifact_cleanup() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ14: uninstallで配布実体(generations/current)が片付く ==="
  local sbx prefix out rc deploy_tools with_claude=0

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  # claude が対象に含まれる実行では、settings.machine.json（固定パスの
  # 実体。dotfiles_machine_json_path、shared/helpers.sh）も一緒に作らせて
  # 「prefix直下のこのファイルはuninstallで消えない」ところまで検証する
  # （設計6、計画書 DOC-2609121700）。含まれない実行（例:
  # tests/deploy_smoke.sh bin）では従来どおり bin のみで cleanup を見る。
  deploy_tools="bin"
  if has_tool claude; then
    deploy_tools="bin,claude"
    with_claude=1
  fi

  out="$(run_deploy "$sbx" --force --only "$deploy_tools" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only $deploy_tools が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if [ -d "$prefix/generations" ] && [ -L "$prefix/current" ]; then
    pass "deploy 直後は generations/ と current が存在する"
  else
    fail "deploy 直後は generations/ と current が存在する"
    return
  fi

  if [ "$with_claude" -eq 1 ]; then
    assert_exists "$prefix/settings.machine.json"
    assert_symlink "$sbx/.claude/settings.machine.json" "$prefix/settings.machine.json"
    # CLAUDE.machine.md（固定パスの実体。dotfiles_machine_md_path、
    # shared/helpers.sh）も settings.machine.json と同じ保護を受けること
    # （孫1、計画書 DOC-2609162320 設計1）。
    assert_exists "$prefix/CLAUDE.machine.md"
    assert_symlink "$sbx/.claude/CLAUDE.machine.md" "$prefix/CLAUDE.machine.md"
  fi

  out="$(run_uninstall "$sbx" --force --only "$deploy_tools" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only $deploy_tools が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_not_exists "$prefix/generations"
  assert_not_exists "$prefix/current"
  assert_not_exists "$prefix/.tmp"

  if [ "$with_claude" -eq 1 ]; then
    # settings.machine.json は人間のマシン設定であり、この repo の配布物
    # ではないため uninstall は symlink だけを撤去し実体は消さない
    # （DOC-2610150520-b「claude の例外」）。したがって generations/current/.tmp
    # がすべて片付いても prefix 自体は空にならず残り続ける — これは
    # バグではなく設計6の意図した挙動。
    assert_not_exists "$sbx/.claude/settings.machine.json"
    assert_exists "$prefix"
    assert_exists "$prefix/settings.machine.json"
    # CLAUDE.machine.md も同じ理由（人間のマシン設定であり配布物ではない）
    # で symlink だけが撤去され実体は残る。
    assert_not_exists "$sbx/.claude/CLAUDE.machine.md"
    assert_exists "$prefix/CLAUDE.machine.md"
  else
    # generations/ と current だけでなく、prefix自体(.tmp/を含む)も片付く
    # ことを確認する。create_generation はビルド用scratchを
    # <prefix>/.tmp/ に作り(shared/helpers.sh)、成功時にgenerations/へ
    # mvするが .tmp ディレクトリ自体は残り続けるため、これを消し忘れると
    # prefixがいつまでも空にならない(rmdirが常に失敗する)。claude を
    # 対象に含めない場合、settings.machine.json は一切作られないため
    # prefix は完全に消えるのが正しい。
    assert_not_exists "$prefix"
  fi
}

# ── シナリオ15: devモード(currentがソースツリーを指す)でのソースツリー保護 ──

scenario_dev_mode_source_tree_protection() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ15: devモードでのuninstallはcurrentが指すソースツリーを削除しない ==="
  local sbx dev_src prefix marker out rc copy_dir

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  # 先に世代モードで一度 deploy し、generations/ に実体を作っておく。
  # 実運用でありうる「世代モードで運用したあと dev モードへ切り替えて
  # uninstall する」経路を再現する。dev モードの current は実運用でも
  # generations/ を経由しないので、この generations/ は dev モードに
  # 切り替えたあとに uninstall で消えるべき「片付け対象」であり、
  # 「消してはいけないソースツリー」とは別物であることを検証する。
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "事前準備(世代モードでのdeploy-all.sh --force --only bin)が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if [ ! -d "$prefix/generations" ]; then
    fail "事前準備: generations/ が作られている"
    return
  fi
  pass "事前準備: 世代モードでdeployし、generations/ が存在する"

  dev_src="$(mktemp -d)"
  CREATED_DIRS+=("$dev_src")
  marker="dev-source-tree-marker-$$"
  printf '%s\n' "$marker" >"$dev_src/MARKER"

  # 孫4の --dev はまだ無いので、current を手でソースツリーへ向けて dev
  # モードを再現する(計画書 DOC-2608040234 孫3「dev モードの検証はサンド
  # ボックス内で current を手でソースツリーへ向ければよい」を参照)。
  ln -sfn "$dev_src" "$prefix/current"

  out="$(run_uninstall "$sbx" --force 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "devモード状態での uninstall.sh --force が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if [ -d "$dev_src" ] && [ -f "$dev_src/MARKER" ] && [ "$(cat "$dev_src/MARKER")" = "$marker" ]; then
    pass "devモードのソースツリーはuninstallで削除されない(実体は無傷)"
  else
    fail "devモードのソースツリーはuninstallで削除されない(実体は無傷)"
  fi

  # ソースツリー自体は無傷である一方、current というリンク自体と
  # generations/ (dev モードのcurrentが指す先ではない、別に存在していた
  # 実体)は片付けられることを確認する。
  assert_not_exists "$prefix/current"
  assert_not_exists "$prefix/generations"
}

# ── シナリオ16: uninstall で ~/bin/ocw-meter が撤去される ────────────────

scenario_ocw_meter_removed_on_uninstall() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ16: uninstall で ~/bin/ocw-meter が撤去される ==="
  local sbx out rc

  new_sandbox
  sbx="$SANDBOX_DIR"

  out="$(run_deploy "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_symlink "$sbx/bin/ocw-meter" "$(dotfiles_prefix_for "$sbx")/current/bin/ocw-meter"

  out="$(run_uninstall "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_not_exists "$sbx/bin/ocw-meter"
}

# ── シナリオ17: 新方式skillの撤去とskills-backupからの復元 ───────────────

scenario_new_scheme_skill_removed_and_restored() {
  if ! has_tool skills; then
    return
  fi
  log "=== シナリオ17: 新方式skillのsymlinkが撤去され、元skillがskills-backupから復元される ==="
  local sbx prefix skill_name out rc backup_match

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  skill_name="$(list_repo_skills | head -n1)"
  if [ -z "$skill_name" ]; then
    log "  (skills/ 配下にスキルが無いためスキップ)"
    return
  fi

  mkdir -p "$sbx/.claude/skills/$skill_name"
  printf 'dummy-existing-skill\n' >"$sbx/.claude/skills/$skill_name/DUMMY_MARKER"

  out="$(run_deploy "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_symlink "$sbx/.claude/skills/$skill_name" "$prefix/current/skills/$skill_name"

  out="$(run_uninstall "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if [ -d "$sbx/.claude/skills/$skill_name" ] && [ ! -L "$sbx/.claude/skills/$skill_name" ] && [ -f "$sbx/.claude/skills/$skill_name/DUMMY_MARKER" ]; then
    pass "新方式skillのsymlinkが撤去され、元skillがskills-backupから復元された: $sbx/.claude/skills/$skill_name"
  else
    fail "新方式skillのsymlinkが撤去され、元skillがskills-backupから復元された: $sbx/.claude/skills/$skill_name"
  fi

  backup_match=""
  for cand in "$sbx/.claude/skills-backup/$skill_name".*; do
    [ -e "$cand" ] && backup_match="$cand" && break
  done
  if [ -z "$backup_match" ]; then
    pass "復元後、skills-backup配下の退避データは残っていない(復元先へ移動済み)"
  else
    fail "復元後、skills-backup配下の退避データは残っていない(復元先へ移動済み): $backup_match が残存"
  fi

  # 退避データそのものだけでなく、空になった skills-backup ディレクトリ
  # 自体も片付くことを確認する。
  assert_not_exists "$sbx/.claude/skills-backup"
}

# ── シナリオ18: deployを介さない旧方式skillリンクもuninstallが撤去する ────

scenario_old_scheme_skill_removed_by_uninstall() {
  if ! has_tool skills; then
    return
  fi
  log "=== シナリオ18: deployを介さない旧方式skillリンクもuninstallが撤去する ==="
  local sbx skill_name out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude/skills"

  skill_name="$(list_repo_skills | head -n1)"
  if [ -z "$skill_name" ]; then
    log "  (skills/ 配下にスキルが無いためスキップ)"
    return
  fi

  # deploy.sh を一度も実行していない(=新方式へ移行する前の)状態を再現する。
  # 作業ツリーを直接指す旧方式のskillリンクを手で張る。
  ln -s "$REPO_ROOT/skills/$skill_name" "$sbx/.claude/skills/$skill_name"

  out="$(run_uninstall "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "旧方式skillリンクのみが存在する状態での uninstall.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_not_exists "$sbx/.claude/skills/$skill_name"
}

# ── シナリオ18b: リポジトリ内だがskills/配下ではない先を指す
#     ユーザー自作skillリンクはuninstallの対象にならない ──────────────

scenario_user_skill_pointing_elsewhere_in_repo_not_swept() {
  if ! has_tool skills; then
    return
  fi
  log "=== シナリオ18b: repo_root配下だがskills/外を指すユーザー自作skillリンクは撤去されない ==="
  local sbx out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  mkdir -p "$sbx/.claude/skills"

  # skill_links() の repo_root チェックは「repo_root/skills/配下」
  # だけを配布物とみなす必要がある。REPO_ROOT配下の別ディレクトリ(例えば
  # このテストファイル自身が置かれているtests/)を指すリンクまで拾ってしまうと、
  # ユーザーがリポジトリ内の何かにリンクしているだけのskillをuninstallが
  # 誤って削除してしまう(レビュー指摘: repo_root全体に対する前方一致は広すぎる)。
  ln -s "$REPO_ROOT/tests" "$sbx/.claude/skills/my-own-skill"

  out="$(run_uninstall "$sbx" --dry-run --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --dry-run --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if printf '%s' "$out" | grep -q "my-own-skill"; then
    fail "skills/外を指すユーザー自作skillリンクはuninstallの対象にならない（dry-runで言及されてしまった）"
  else
    pass "skills/外を指すユーザー自作skillリンクはuninstallの対象にならない（dry-run）"
  fi

  out="$(run_uninstall "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  assert_symlink "$sbx/.claude/skills/my-own-skill" "$REPO_ROOT/tests"
}

# ── シナリオ19: スコープ外ツールが参照している間は配布実体の後片付けをスキップする ──

scenario_cleanup_skipped_while_other_tool_in_scope() {
  if ! has_tool bin || ! has_tool claude || ! has_tool skills; then
    return
  fi
  log "=== シナリオ19: bin,claude,skillsをdeployし、binだけuninstallしても配布実体は残る(claude/skillsがまだ参照している) ==="
  local sbx prefix out rc skill_name

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  skill_name="$(list_repo_skills | head -n1)"

  out="$(run_deploy "$sbx" --force --only bin,claude,skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only bin,claude,skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  out="$(run_uninstall "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_not_exists "$sbx/bin/ocw"
  if [ -d "$prefix/generations" ] && [ -L "$prefix/current" ]; then
    pass "claude/skillsがまだ配布実体を参照しているため、bin単独のuninstallでは配布実体が残る"
  else
    fail "claude/skillsがまだ配布実体を参照しているため、bin単独のuninstallでは配布実体が残る"
  fi
  if [ -n "$skill_name" ]; then
    assert_symlink "$sbx/.claude/skills/$skill_name" "$prefix/current/skills/$skill_name"
  fi

  # skills だけ uninstall しても、claude の CLAUDE.md がまだ配布実体を指して
  # いるので後片付けは走らない。skills が独立ツールになったことで、この
  # 「スコープ外の1ツールが参照を握っている」状態がスキル側からも作れる。
  out="$(run_uninstall "$sbx" --force --only skills 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only skills が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if [ -d "$prefix/generations" ] && [ -L "$prefix/current" ]; then
    pass "claudeがまだ配布実体を参照しているため、skills単独のuninstallでも配布実体が残る"
  else
    fail "claudeがまだ配布実体を参照しているため、skills単独のuninstallでも配布実体が残る"
  fi

  # claude も uninstall してはじめて、どのツールも配布実体を参照しなくなり
  # 後片付けが実行される。
  out="$(run_uninstall "$sbx" --force --only claude 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force --only claude が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_not_exists "$prefix/generations"
  assert_not_exists "$prefix/current"
}

# ── シナリオ20: symlink撤去に失敗した場合は配布実体を残す ────────────────

scenario_cleanup_skipped_when_symlink_removal_fails() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ20: symlinkの撤去に失敗した場合、配布実体を消さず生き残ったリンクをリンク切れにしない ==="
  local sbx prefix out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  out="$(run_deploy "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  # ~/bin を書き込み不可にして、symlinkの削除(rm)自体を失敗させる。
  chmod 555 "$sbx/bin"

  out="$(run_uninstall "$sbx" --force --only bin 2>&1)"
  rc=$?

  # trap cleanup がサンドボックスを削除できるよう、権限を元に戻す。
  chmod 755 "$sbx/bin"

  if [ "$rc" -eq 0 ]; then
    fail "symlink削除に失敗する状況でuninstall.shがエラー終了する (exit=0になってしまった)"
    log "$out"
    return
  fi
  pass "symlink削除に失敗する状況でuninstall.shがエラー終了する (exit=$rc)"

  if [ -L "$sbx/bin/ocw" ]; then
    pass "削除に失敗したsymlinkは(壊れずに)残っている"
  else
    fail "削除に失敗したsymlinkは(壊れずに)残っている"
  fi

  if [ -d "$prefix/generations" ] && [ -L "$prefix/current" ]; then
    pass "symlinkの撤去に失敗した場合、配布実体は消されずに残る(生き残ったリンクをリンク切れにしない)"
  else
    fail "symlinkの撤去に失敗した場合、配布実体は消されずに残る(生き残ったリンクをリンク切れにしない)"
  fi
}

# ── シナリオ21: 配布実体後片付けのdry-run出力が実際の挙動と一致する ────────

scenario_cleanup_dry_run_matches_reality() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ21: 配布実体後片付けのdry-run出力が実際の挙動と一致する ==="
  local sbx prefix out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  out="$(run_deploy "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  out="$(run_uninstall "$sbx" --dry-run --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --dry-run --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  if [ -d "$prefix/generations" ] && [ -L "$prefix/current" ]; then
    pass "--dry-runでは配布実体が実際には消えない"
  else
    fail "--dry-runでは配布実体が実際には消えない"
  fi

  if printf '%s' "$out" | grep -qF "[DRY-RUN] rm -rf $prefix/generations"; then
    pass "dry-run出力にgenerationsの削除計画が含まれる"
  else
    fail "dry-run出力にgenerationsの削除計画が含まれる"
    log "$out"
  fi

  # --- generations が(何らかの理由で)symlinkだった場合、dry-runでも
  #     実行時と同じ拒否になること(create_generationのid衝突チェックが
  #     dry-runでも実行時と同じ失敗を報告する方針に揃える) ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  out="$(run_deploy "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "2回目のdeploy-all.sh --force --only bin が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  rm -rf "$prefix/generations"
  ln -s "$sbx" "$prefix/generations"

  out="$(run_uninstall "$sbx" --dry-run --only bin 2>&1)"
  if printf '%s' "$out" | grep -q "Refusing to remove a symlink"; then
    pass "generationsがsymlinkの場合、dry-runでも実行時と同じ拒否メッセージになる"
  else
    fail "generationsがsymlinkの場合、dry-runでも実行時と同じ拒否メッセージになる"
    log "$out"
  fi
  rm -f "$prefix/generations"
}

# ── シナリオ22: generations/もcurrentも無くscratchだけが残っていても片付く ──

scenario_cleanup_removes_orphaned_scratch_without_generation() {
  log "=== シナリオ22: generations/もcurrentも無く.tmp/のscratchだけが残っている状態でもuninstallで片付く ==="
  local sbx prefix out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  # 初回deployがコピー中に中断された状態を再現する: create_generation
  # (shared/helpers.sh)のscratch(.tmp/gen.XXXXXX)だけが残り、コピー完了後に
  # mvされるはずの generations/ も switch_current が作る current も
  # まだ存在しない。
  mkdir -p "$prefix/.tmp/gen.CRASH1/bin"
  printf 'dummy\n' >"$prefix/.tmp/gen.CRASH1/bin/ocw"

  # settings.machine.json（固定パスの実体）は世代/current のライフサイクル
  # と無関係にprefix直下へ置かれるマシン設定なので、世代すら存在しない
  # このクラッシュ状態でも生き残るべきことを確認する（uninstallの
  # 後片付けが「prefix配下を無差別に一掃する」実装に戻っていないことの
  # 回帰検知。設計6、計画書 DOC-2609121700）。
  printf '{"dummy-machine-setting":true}\n' >"$prefix/settings.machine.json"

  # CLAUDE.machine.md（固定パスの実体。dotfiles_machine_md_path）も同じ
  # 理由（世代/currentのライフサイクルと無関係にprefix直下へ置かれる
  # マシン設定）で生き残るべきことを確認する。
  printf 'クラッシュ後も生き残るべき口調設定\n' >"$prefix/CLAUDE.machine.md"

  out="$(run_uninstall "$sbx" --force 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "uninstall.sh --force が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  assert_not_exists "$prefix/.tmp"
  assert_exists "$prefix"
  assert_exists "$prefix/settings.machine.json"
  if [ "$(cat "$prefix/settings.machine.json" 2>/dev/null)" = '{"dummy-machine-setting":true}' ]; then
    pass "settings.machine.json の内容が uninstall で書き換わっていない"
  else
    fail "settings.machine.json の内容が uninstall で書き換わっていない"
  fi
  assert_exists "$prefix/CLAUDE.machine.md"
  if [ "$(cat "$prefix/CLAUDE.machine.md" 2>/dev/null)" = "クラッシュ後も生き残るべき口調設定" ]; then
    pass "CLAUDE.machine.md の内容が uninstall で書き換わっていない"
  else
    fail "CLAUDE.machine.md の内容が uninstall で書き換わっていない"
  fi
}

# ── シナリオ23: --status ────────────────────────────────────────────────

scenario_status() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ23: --status ==="
  local sbx prefix out rc skill_name skill_link

  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"

  # $TOOLS を deploy する（既定は bin,claude）。claude が対象に含まれるときだけ
  # 下の「スキルリンクのリンク切れ検出」を検証できるようにするため、
  # bin 固定ではなく実行時の対象ツールに合わせる。
  out="$(run_deploy "$sbx" --force --only "$TOOLS" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "deploy-all.sh --force --only $TOOLS が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  out="$(run_deploy "$sbx" --status 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--status が成功終了する (exit=$rc)"
    log "$out"
  else
    pass "--status が成功終了する"
  fi

  if printf '%s' "$out" | grep -q "Mode: generation"; then
    pass "--status がgenerationモードを表示する"
  else
    fail "--status がgenerationモードを表示する"
  fi

  if printf '%s' "$out" | grep -q "^  commit_sha: "; then
    pass "--status がmanifestのcommit_shaを表示する"
  else
    fail "--status がmanifestのcommit_shaを表示する"
  fi

  if printf '%s' "$out" | grep -q "(current)"; then
    pass "--status が世代一覧でcurrentを明示する"
  else
    fail "--status が世代一覧でcurrentを明示する"
  fi

  if has_tool claude; then
    # settings.machine.json（固定パスの実体）の場所と有無を人間がドキュメント
    # を読まずに知れること（背景3-I の要求そのもの。必須項目）。
    if printf '%s' "$out" | grep -qF "Machine settings: $prefix/settings.machine.json (exists)"; then
      pass "--status がmachine.jsonの固定パスと存在を報告する"
    else
      fail "--status がmachine.jsonの固定パスと存在を報告する"
    fi
    if printf '%s' "$out" | grep -qF "Machine personalization (CLAUDE.machine.md): $prefix/CLAUDE.machine.md (exists)"; then
      pass "--status がCLAUDE.machine.mdの固定パスと存在を報告する"
    else
      fail "--status がCLAUDE.machine.mdの固定パスと存在を報告する"
    fi
  fi

  if has_tool codex; then
    # このシナリオのサンドボックスは $sbx/.codex を作っていないため、codex/
    # deploy.sh は早期returnし生成物は作られていない（"not created yet"側の
    # 文言になる）。孫3・ADR DOC-2609162327 §6.4 の --status 追随そのものの
    # 回帰（生成物ありのケースはシナリオ10fで確認済み）。
    if printf '%s' "$out" | grep -qF "Codex generated AGENTS.md: $prefix/codex/AGENTS.md (not created yet"; then
      pass "--status がCodex生成物の固定パスと状態を報告する"
    else
      fail "--status がCodex生成物の固定パスと状態を報告する"
    fi
  fi

  if printf '%s' "$out" | grep -qE "\[OK\][[:space:]]+$sbx/bin/ocw$"; then
    pass "--status がリンク健全性をOKと報告する"
  else
    fail "--status がリンク健全性をOKと報告する"
  fi

  # --- リンク切れを作ると検出されること ---
  rm -f "$sbx/bin/ocw-meter"
  ln -s "$prefix/current/bin/does-not-exist" "$sbx/bin/ocw-meter"

  out="$(run_deploy "$sbx" --status 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "リンク切れがあると--statusが非0で終了する (exit=$rc)"
  else
    fail "リンク切れがあると--statusが非0で終了する (exit=0のままだった)"
  fi
  if printf '%s' "$out" | grep -qE "\[BROKEN\][[:space:]]+$sbx/bin/ocw-meter"; then
    pass "--status がリンク切れを検出する"
  else
    fail "--status がリンク切れを検出する"
  fi

  # --- skillsも対象のとき、スキルリンクのリンク切れも検出されること ---
  # 配布 symlink のうち本数が最も多い集合（ADR §1.1）が、links_for_tool()
  # には載らずskill_links()経由でしか拾えないため、bin側の壊れた
  # symlinkだけでは検証できない。実際にskillを1本壊して確認する。
  if has_tool skills; then
    skill_name="$(list_repo_skills | head -n1)"
    if [ -n "$skill_name" ]; then
      skill_link="$sbx/.claude/skills/$skill_name"
      rm -f "$skill_link"
      ln -s "$prefix/current/skills/does-not-exist" "$skill_link"

      out="$(run_deploy "$sbx" --status 2>&1)"
      rc=$?
      if [ "$rc" -ne 0 ]; then
        pass "スキルリンクのリンク切れがあると--statusが非0で終了する (exit=$rc)"
      else
        fail "スキルリンクのリンク切れがあると--statusが非0で終了する (exit=0のままだった)"
      fi
      if printf '%s' "$out" | grep -qE "\[BROKEN\][[:space:]]+$skill_link"; then
        pass "--status がスキルリンクのリンク切れを検出する"
      else
        fail "--status がスキルリンクのリンク切れを検出する"
      fi
    else
      fail "スキルリンクのリンク切れ検出テストの前提（skillが1つ以上存在すること）"
    fi
  fi

  # --- devモードでは Mode: DEV と表示され、manifestの代わりにgit状態が出る ---
  out="$(run_deploy "$sbx" --dev 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--dev が失敗 (exit=$rc)"
    log "$out"
  fi
  out="$(run_deploy "$sbx" --status 2>&1)"
  if printf '%s' "$out" | grep -q "Mode: DEV"; then
    pass "devモードの--statusはMode: DEVを表示する"
  else
    fail "devモードの--statusはMode: DEVを表示する"
  fi
  if printf '%s' "$out" | grep -q "Live source tree state"; then
    pass "devモードの--statusはmanifestの代わりに実ソースツリーのgit状態を表示する"
  else
    fail "devモードの--statusはmanifestの代わりに実ソースツリーのgit状態を表示する"
  fi

  # --- 何もdeployしていない(currentが存在しない)状態は異常ではなく0で終了する ---
  new_sandbox
  sbx="$SANDBOX_DIR"

  out="$(run_deploy "$sbx" --status 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    pass "未デプロイ状態の--statusは0で終了する(currentが無いこと自体は異常ではない)"
  else
    fail "未デプロイ状態の--statusは0で終了する (exit=$rc になった)"
    log "$out"
  fi
  if printf '%s' "$out" | grep -q "current does not exist yet"; then
    pass "未デプロイ状態の--statusはその旨を表示する"
  else
    fail "未デプロイ状態の--statusはその旨を表示する"
  fi

  # --- currentが消えた世代を指しているとエラーとして報告される ---
  new_sandbox
  sbx="$SANDBOX_DIR"
  prefix="$(dotfiles_prefix_for "$sbx")"
  mkdir -p "$prefix"
  ln -sfn "$prefix/generations/does-not-exist" "$prefix/current"

  out="$(run_deploy "$sbx" --status 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "currentが消えた世代を指すとき--statusが非0で終了する (exit=$rc)"
  else
    fail "currentが消えた世代を指すとき--statusが非0で終了する (exit=0のままだった)"
  fi
  if printf '%s' "$out" | grep -q "current points at a generation directory that no longer exists"; then
    pass "currentが消えた世代を指すときの--statusエラーメッセージが表示される"
  else
    fail "currentが消えた世代を指すときの--statusエラーメッセージが表示される"
  fi

  # --- --status/--rollback/--devは互いに組み合わせられない ---
  out="$(run_deploy "$sbx" --status --dev 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "--status --dev はモード衝突としてエラーになる (exit=$rc)"
  else
    fail "--status --dev はモード衝突としてエラーになる (exit=0になってしまった)"
  fi
  if printf '%s' "$out" | grep -qi "cannot combine"; then
    pass "モード衝突のエラーメッセージが表示される"
  else
    fail "モード衝突のエラーメッセージが表示される"
  fi
}

# ── シナリオ24: --rollback ──────────────────────────────────────────────

scenario_rollback() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ24: --rollback ==="
  local sbx copy_dir prefix out rc gen1_content gen2_content gen1_target gen2_target gen1_name gen2_name marker skill_name codex_marker gen2_codex_content

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  prefix="$(dotfiles_prefix_for "$sbx")"

  if has_tool codex; then
    mkdir -p "$sbx/.codex"
  fi

  # $TOOLS を deploy する（既定は bin,claude）。claude が対象に含まれるときは
  # 2回目のdeployでskillを1つ追加し、rollbackで巻き戻ったあとにそのskillの
  # symlinkがリンク切れとして扱われることも検証する。
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only "$TOOLS" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "1回目の deploy-all.sh --only $TOOLS が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  gen1_content="$(cat "$sbx/bin/ocw" 2>/dev/null)"
  gen1_target="$(current_target_for "$sbx")"
  gen1_name="$(basename "$gen1_target")"

  marker="# smoke-test rollback marker $$"
  printf '%s\n' "$marker" >>"$copy_dir/bin/ocw"

  if has_tool codex; then
    # レビュー指摘（PR #100）: ~/.codex/AGENTS.md は世代を経由しない固定パスの
    # 生成物を指すため、--rollback は current を切り替えるだけでは追随しない
    # （ADR DOC-2609162327 §6.2 の既知のトレードオフ）。gen2側でclaude/CLAUDE.md
    # にマーカーを追記し、gen1へrollbackしても生成物がgen2のマーカーを持った
    # ままであること（＝更新されないこと）を後段で確認する。
    codex_marker="# smoke-test codex marker $$"
    printf '%s\n' "$codex_marker" >>"$copy_dir/claude/CLAUDE.md"
  fi

  if has_tool skills; then
    skill_name="added-later"
    mkdir -p "$copy_dir/skills/$skill_name"
    printf '# smoke-test skill added in gen2\n' >"$copy_dir/skills/$skill_name/SKILL.md"
  fi

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only "$TOOLS" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "2回目の deploy-all.sh --only $TOOLS が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  gen2_content="$(cat "$sbx/bin/ocw" 2>/dev/null)"
  gen2_target="$(current_target_for "$sbx")"
  gen2_name="$(basename "$gen2_target")"

  if has_tool skills; then
    assert_symlink "$sbx/.claude/skills/$skill_name" "$prefix/current/skills/$skill_name"
  fi

  if has_tool codex; then
    gen2_codex_content="$(cat "$prefix/codex/AGENTS.md" 2>/dev/null)"
    if printf '%s' "$gen2_codex_content" | grep -qF "$codex_marker"; then
      pass "2回目のdeployでCodex向け生成物にもソースツリーの編集内容が反映されている（rollback検証の前提）"
    else
      fail "2回目のdeployでCodex向け生成物にもソースツリーの編集内容が反映されている（rollback検証の前提）"
    fi
  fi

  if printf '%s' "$gen2_content" | grep -qF "$marker"; then
    pass "2回目のdeployでソースツリーの編集内容が反映されている（rollback検証の前提）"
  else
    fail "2回目のdeployでソースツリーの編集内容が反映されている（rollback検証の前提）"
    return
  fi

  # --- 明示的な世代ID指定: gen2 -> gen1 -> gen2 と往復して、
  #     引数なし(直前の世代)とは別のコードパスを通ることを確認する ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback "$gen1_name" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--rollback <世代ID>(明示指定)が失敗 (exit=$rc)"
    log "$out"
  else
    pass "--rollback <世代ID>(明示指定)が成功する"
  fi
  if [ "$(current_target_for "$sbx")" = "$gen1_target" ] && [ "$(cat "$sbx/bin/ocw" 2>/dev/null)" = "$gen1_content" ]; then
    pass "--rollback <世代ID>で指定した世代へ切り替わる"
  else
    fail "--rollback <世代ID>で指定した世代へ切り替わる"
  fi

  if has_tool codex; then
    # レビュー指摘（PR #100）の回帰テスト: rollbackはcurrentを切り替えるだけなので、
    # 世代の外にある固定パスのCodex生成物は追随せず、gen2の内容(codex_marker)を
    # 持ったままになる（ADR DOC-2609162327 §6.2 の既知のトレードオフ）。
    if [ "$(cat "$prefix/codex/AGENTS.md" 2>/dev/null)" = "$gen2_codex_content" ]; then
      pass "--rollback してもCodex向け生成物は追随しない（既知のトレードオフの回帰）"
    else
      fail "--rollback してもCodex向け生成物は追随しない（既知のトレードオフの回帰）"
    fi
    if printf '%s' "$out" | grep -qF "AGENTS.md is a symlink, but to a generated file"; then
      pass "--rollback がCodex生成物は追随しない旨を案内する"
    else
      fail "--rollback がCodex生成物は追随しない旨を案内する"
    fi
  fi

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback "$gen2_name" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--rollback <世代ID>(gen2へ明示指定で戻す)が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if [ "$(current_target_for "$sbx")" = "$gen2_target" ]; then
    pass "--rollback <世代ID>でgen2へ戻せる(以降のテストの前提を復元)"
  else
    fail "--rollback <世代ID>でgen2へ戻せる(以降のテストの前提を復元)"
    return
  fi

  # --- パストラバーサルを狙った世代IDは拒否される ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback ../../etc 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "--rollback ../../etc は拒否される (exit=$rc)"
  else
    fail "--rollback ../../etc は拒否される (exit=0になってしまった)"
  fi
  if printf '%s' "$out" | grep -q "Invalid generation id"; then
    pass "パストラバーサルの拒否メッセージが表示される"
  else
    fail "パストラバーサルの拒否メッセージが表示される"
  fi
  if [ "$(current_target_for "$sbx")" = "$gen2_target" ]; then
    pass "パストラバーサル入力を拒否してもcurrentは変更されない"
  else
    fail "パストラバーサル入力を拒否してもcurrentは変更されない"
  fi

  # --- -h は世代IDとして食われず、ヘルプ表示になる ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback -h 2>&1)"
  rc=$?
  if printf '%s' "$out" | grep -q "^Usage:"; then
    pass "--rollback -h は世代IDとして消費されずヘルプが表示される"
  else
    fail "--rollback -h は世代IDとして消費されずヘルプが表示される"
  fi
  if printf '%s' "$out" | grep -q "Unknown generation: -h"; then
    fail "--rollback -h が誤って世代IDとして扱われている"
  else
    pass "--rollback -h が世代IDとして誤消費されていない"
  fi

  # --- --dry-run は current を実際には変更しない ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback --dry-run 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--rollback --dry-run が失敗 (exit=$rc)"
    log "$out"
  elif printf '%s' "$out" | grep -q '\[DRY-RUN\]'; then
    pass "--rollback --dry-run はDRY-RUN出力になる"
  else
    fail "--rollback --dry-run はDRY-RUN出力になる"
  fi
  if [ "$(current_target_for "$sbx")" = "$gen2_target" ]; then
    pass "--rollback --dry-run はcurrentを実際には変更しない"
  else
    fail "--rollback --dry-run はcurrentを実際には変更しない"
  fi

  # --- 実際にrollbackする ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--rollback が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  pass "--rollback が成功する"

  if [ "$(cat "$sbx/bin/ocw" 2>/dev/null)" = "$gen1_content" ]; then
    pass "rollbackで\$HOME側から読める内容が前の世代のものに戻る（symlinkは張り直さない）"
  else
    fail "rollbackで\$HOME側から読める内容が前の世代のものに戻る（symlinkは張り直さない）"
  fi

  # $HOME 側の symlink 自体は current という固定パスを指したまま変わらない
  # ことも確認する（current の付け替えだけで向き先が変わる、が世代方式の要）。
  assert_symlink "$sbx/bin/ocw" "$prefix/current/bin/ocw"

  # --- gen1にはまだ無いskill(gen2で追加)のsymlinkは、rollback後に
  #     current経由で解決できなくなりリンク切れとして残る。--rollback自身は
  #     世代間差分を検出しない設計（指摘2への回答）なので、--statusがそれを
  #     検出できることをここで固定する。 ---
  if has_tool skills; then
    out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --status 2>&1)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      pass "rollbackでgen1に無いskillがリンク切れになると--statusが非0で終了する (exit=$rc)"
    else
      fail "rollbackでgen1に無いskillがリンク切れになると--statusが非0で終了する (exit=0のままだった)"
    fi
    if printf '%s' "$out" | grep -qE "\[BROKEN\][[:space:]]+$sbx/\.claude/skills/$skill_name"; then
      pass "rollback後、gen2で追加されたskillのリンク切れを--statusが検出する"
    else
      fail "rollback後、gen2で追加されたskillのリンク切れを--statusが検出する"
    fi
  fi

  # --- これ以上戻れない場合は明確なエラーになる ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "戻せる世代が無い場合はエラー終了する (exit=$rc)"
  else
    fail "戻せる世代が無い場合はエラー終了する (exit=0になってしまった)"
  fi
  if printf '%s' "$out" | grep -q "No older generation"; then
    pass "戻せる世代が無い場合のエラーメッセージが表示される"
  else
    fail "戻せる世代が無い場合のエラーメッセージが表示される"
  fi

  # --- currentが消えた世代を指しているとき、引数なしrollbackは
  #     明示指定を促す明確なエラーになる ---
  ln -sfn "$prefix/generations/does-not-exist" "$prefix/current"
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "currentが消えた世代を指すとき引数なしrollbackはエラー終了する (exit=$rc)"
  else
    fail "currentが消えた世代を指すとき引数なしrollbackはエラー終了する (exit=0になってしまった)"
  fi
  if printf '%s' "$out" | grep -q "current points at a generation that no longer exists"; then
    pass "currentが消えた世代を指すときのエラーメッセージが表示される"
  else
    fail "currentが消えた世代を指すときのエラーメッセージが表示される"
  fi
}

# ── シナリオ25: --dev ───────────────────────────────────────────────────

scenario_dev_mode() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ25: --dev ==="
  local sbx copy_dir prefix out rc marker gen_count_before gen_count_after latest_gen_target

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  prefix="$(dotfiles_prefix_for "$sbx")"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "事前準備(1回目のdeploy-all.sh --only bin)が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "事前準備(2回目のdeploy-all.sh --only bin)が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  gen_count_before="$(find "$prefix/generations" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
  latest_gen_target="$(current_target_for "$sbx")"

  # --- --dry-run は current を実際には変更しない ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --dev --dry-run 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--dev --dry-run が失敗 (exit=$rc)"
    log "$out"
  fi
  case "$(current_target_for "$sbx")" in
    "$prefix/generations"/*)
      pass "--dev --dry-run はcurrentを実際には変更しない"
      ;;
    *)
      fail "--dev --dry-run はcurrentを実際には変更しない"
      ;;
  esac

  # --- 実際に dev モードへ切り替える ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --dev 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--dev が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  pass "--dev が成功する"

  if [ "$(current_target_for "$sbx")" = "$copy_dir" ]; then
    pass "--dev でcurrentがソースツリーを指す"
  else
    fail "--dev でcurrentがソースツリーを指す (実際: $(current_target_for "$sbx"))"
  fi

  marker="# smoke-test dev marker $$"
  printf '%s\n' "$marker" >>"$copy_dir/bin/ocw"

  if cat "$sbx/bin/ocw" 2>/dev/null | grep -qF "$marker"; then
    pass "devモードではソースツリーの書き換えが\$HOME側へ即座に反映される"
  else
    fail "devモードではソースツリーの書き換えが\$HOME側へ即座に反映される"
  fi

  # --- devモード中はGCで世代が削除されないことを直接gc_generationsで検証する ---
  # deploy-all.sh の通常フロー（--dev/--status/--rollback以外）は
  # switch_current で必ずcurrentを新世代へ切り替えてからgc_generationsを
  # 呼ぶため、この不変条件（shared/helpers.shのgc_generations、孫1実装）を
  # 実際にdevモードのまま踏むには直接呼び出すしかない。
  sandbox_env "$sbx"
  env "${SANDBOX_ENV[@]}" DOTFILES_KEEP_GENERATIONS=1 sh -c '. "'"$REPO_ROOT"'/shared/helpers.sh" && gc_generations' >/dev/null 2>&1
  gen_count_after="$(find "$prefix/generations" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
  if [ "$gen_count_after" = "$gen_count_before" ]; then
    pass "devモード中はDOTFILES_KEEP_GENERATIONSを絞ってもGCで世代が削除されない: $gen_count_after 件のまま"
  else
    fail "devモード中はDOTFILES_KEEP_GENERATIONSを絞ってもGCで世代が削除されない: 期待${gen_count_before}件、実際 $gen_count_after 件"
  fi

  # --- positive control: 同じgc_generationsが generation モードでは
  #     実際に削除することを確認する（devモードで削除されないのがGCの
  #     不変条件によるものであり、GC自体が何もしていないからではないことを
  #     区別するため）。redeployでdevモードを抜けさせてから同条件で呼ぶ。 ---
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "positive control用の再deployが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  case "$(current_target_for "$sbx")" in
    "$prefix/generations"/*)
      pass "再deployでdevモードを抜けgenerationモードへ戻る（positive controlの前提）"
      ;;
    *)
      fail "再deployでdevモードを抜けgenerationモードへ戻る（positive controlの前提）"
      return
      ;;
  esac

  sandbox_env "$sbx"
  env "${SANDBOX_ENV[@]}" DOTFILES_KEEP_GENERATIONS=1 sh -c '. "'"$REPO_ROOT"'/shared/helpers.sh" && gc_generations' >/dev/null 2>&1
  gen_count_after="$(find "$prefix/generations" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
  if [ "$gen_count_after" -eq 1 ]; then
    pass "positive control: generationモードでは同じgc_generationsが実際に1件まで削除する"
  else
    fail "positive control: generationモードでは同じgc_generationsが実際に1件まで削除する（実際: ${gen_count_after}件）"
  fi
}

# ── シナリオ26: devモード中の --rollback は最新世代へ切り替える ─────────

scenario_dev_mode_rollback() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ26: devモード中の--rollbackは最新世代へ切り替える ==="
  local sbx copy_dir prefix out rc latest_gen_target

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  prefix="$(dotfiles_prefix_for "$sbx")"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "事前準備(1回目のdeploy-all.sh --only bin)が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "事前準備(2回目のdeploy-all.sh --only bin)が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  latest_gen_target="$(current_target_for "$sbx")"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --dev 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--dev が失敗 (exit=$rc)"
    log "$out"
    return
  fi

  # --- devモード中に引数なし--rollbackすると、
  #     「直前の世代」が定義できないため最新世代へ切り替わる ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --rollback 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "devモード中の--rollbackが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if printf '%s' "$out" | grep -qi "dev mode"; then
    pass "devモード中の--rollbackはdevモードからの離脱であることを明示する"
  else
    fail "devモード中の--rollbackはdevモードからの離脱であることを明示する"
  fi
  if [ "$(current_target_for "$sbx")" = "$latest_gen_target" ]; then
    pass "devモード中の引数なし--rollbackは最新世代へ切り替わる"
  else
    fail "devモード中の引数なし--rollbackは最新世代へ切り替わる (実際: $(current_target_for "$sbx"))"
  fi
}

# ── シナリオ27: 状態ファイル書き戻し(nvim/lazy-lock.json)の検知・取り込み ──
#
# lazy.nvim の `:Lazy update` が $HOME 側の symlink 経由で世代ディレクトリ内の
# lazy-lock.json を書き換える状況を、nvim/deploy.sh を実際に呼ばずに再現する。
# 世代は --only bin でデプロイしても常に全ツール分コピーされる(ADR §4.3)ため、
# 世代内の nvim/lazy-lock.json を直接書き換えるだけで、$HOME 側に nvim を
# デプロイしなくても検知ロジックを検証できる(ネットワークアクセス不要)。

scenario_state_writeback() {
  if ! has_tool bin; then
    return
  fi
  log "=== シナリオ27: 状態ファイル書き戻し(nvim/lazy-lock.json)の検知・取り込み ==="
  local sbx copy_dir prefix gen out rc

  new_sandbox
  sbx="$SANDBOX_DIR"
  copy_dir="$(mktemp -d)"
  CREATED_DIRS+=("$copy_dir")
  copy_repo_snapshot "$copy_dir"
  prefix="$(dotfiles_prefix_for "$sbx")"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "事前準備(1回目のdeploy-all.sh --only bin)が失敗 (exit=$rc)"
    log "$out"
    return
  fi
  gen="$(current_target_for "$sbx")"

  printf '{"tampered": true}\n' >"$gen/nvim/lazy-lock.json"

  # --- 検知: --forceなしの再デプロイは差分を検知して停止する ---
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --only bin </dev/null 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    pass "未取り込みの状態ファイル書き戻しがあると--forceなしのデプロイが停止する (exit=$rc)"
  else
    fail "未取り込みの状態ファイル書き戻しがあると--forceなしのデプロイが停止する (exit=0のままだった)"
    log "$out"
  fi
  if printf '%s' "$out" | grep -q "nvim/lazy-lock.json"; then
    pass "検知メッセージが変更されたファイルを列挙する"
  else
    fail "検知メッセージが変更されたファイルを列挙する"
  fi
  if printf '%s' "$out" | grep -q -- "--adopt-state"; then
    pass "検知メッセージが--adopt-stateを案内する"
  else
    fail "検知メッセージが--adopt-stateを案内する"
  fi
  # この時点でまだ新世代は作られていない(検知で停止したため)ことも確認する。
  if [ "$(current_target_for "$sbx")" = "$gen" ]; then
    pass "検知で停止した場合、currentは変更されない(新世代は作られない)"
  else
    fail "検知で停止した場合、currentは変更されない(新世代は作られない)"
  fi

  # --- --dry-runでも検知は出るが、停止はしない(report-only) ---
  # create_generationのDRY_RUN分岐も世代ID(秒精度)の既存判定を行うため、
  # 直前の「事前準備」デプロイで実際に作られた世代と同一秒内に実行すると
  # 「Generation already exists」で衝突しdry-run自体がexit 1になる。他の
  # 新世代作成前と同様にwait_for_next_secondを挟む。
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --dry-run --only bin 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    pass "--dry-runは検知があってもエラー終了しない"
  else
    fail "--dry-runは検知があってもエラー終了しない (exit=$rc になった)"
  fi
  if printf '%s' "$out" | grep -q "nvim/lazy-lock.json"; then
    pass "--dry-runでも状態ファイルの検知が出る"
  else
    fail "--dry-runでも状態ファイルの検知が出る"
  fi

  # --- --statusでも未取り込みの状態ファイルが表示される(副作用ゼロのまま) ---
  out="$(run_deploy "$sbx" --status 2>&1)"
  if printf '%s' "$out" | grep -q "nvim/lazy-lock.json"; then
    pass "--statusが未取り込みの状態ファイル書き戻しを表示する"
  else
    fail "--statusが未取り込みの状態ファイル書き戻しを表示する"
  fi

  # --- --force で破棄して続行できる ---
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    pass "--forceは未取り込みの状態ファイル書き戻しを破棄して続行する"
  else
    fail "--forceは未取り込みの状態ファイル書き戻しを破棄して続行する (exit=$rc)"
    log "$out"
  fi
  if printf '%s' "$out" | grep -qi "discarding"; then
    pass "--forceは破棄する旨を警告する"
  else
    fail "--forceは破棄する旨を警告する"
  fi
  gen="$(current_target_for "$sbx")"
  if [ -f "$gen/nvim/lazy-lock.json" ] && ! grep -q tampered "$gen/nvim/lazy-lock.json" 2>/dev/null; then
    pass "--forceで破棄した後、新世代のlazy-lock.jsonはソースツリー由来の内容になる"
  else
    fail "--forceで破棄した後、新世代のlazy-lock.jsonはソースツリー由来の内容になる"
  fi

  # --- --adopt-state でソースツリーへ取り込める ---
  printf '{"tampered2": true}\n' >"$gen/nvim/lazy-lock.json"

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --adopt-state --dry-run 2>&1)"
  if printf '%s' "$out" | grep -q '\[DRY-RUN\] cp'; then
    pass "--adopt-state --dry-runはコピー計画を表示する"
  else
    fail "--adopt-state --dry-runはコピー計画を表示する"
  fi
  if grep -q tampered2 "$copy_dir/nvim/lazy-lock.json" 2>/dev/null; then
    fail "--adopt-state --dry-runは実際にはソースツリーを変更しない"
  else
    pass "--adopt-state --dry-runは実際にはソースツリーを変更しない"
  fi

  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --adopt-state 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--adopt-stateが失敗 (exit=$rc)"
    log "$out"
  else
    pass "--adopt-stateが成功する"
  fi
  if grep -q tampered2 "$copy_dir/nvim/lazy-lock.json" 2>/dev/null; then
    pass "--adopt-stateで世代側の内容がソースツリーへコピーバックされる"
  else
    fail "--adopt-stateで世代側の内容がソースツリーへコピーバックされる"
  fi
  # --adopt-stateは世代を作らず現在のcurrentも変えない(コピーバックのみ)。
  if [ "$(current_target_for "$sbx")" = "$gen" ]; then
    pass "--adopt-stateは新しい世代を作らずcurrentも変更しない"
  else
    fail "--adopt-stateは新しい世代を作らずcurrentも変更しない"
  fi

  # adopt後は差分が無くなっているので、再デプロイが検知に引っかからず素通りする。
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin </dev/null 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ] && ! printf '%s' "$out" | grep -qi "lockfile changed"; then
    pass "adopt後の再デプロイは検知に引っかからず素通りする"
  else
    fail "adopt後の再デプロイは検知に引っかからず素通りする (exit=$rc)"
    log "$out"
  fi

  # --- --devモード中は検知がスキップされる ---
  gen="$(current_target_for "$sbx")"
  printf '{"tampered3": true}\n' >"$gen/nvim/lazy-lock.json"
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --dev 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "--devが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if [ "$(current_target_for "$sbx")" != "$copy_dir" ]; then
    fail "事前準備: --devでcurrentがソースツリーを指す"
    return
  fi
  # devモードへ切り替わった時点で、tamperedな世代はもうcurrentではなくなる。
  # devモード中(currentがソースツリーを指したまま)の新規デプロイはこの
  # 「離れた世代」との差分を検知しないこと(検知ロジック自体がスキップ
  # されること)を確認する。
  wait_for_next_second
  out="$(run_deploy_from "$copy_dir/deploy-all.sh" "$sbx" --force --only bin 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "devモード中の--force --only binが失敗 (exit=$rc)"
    log "$out"
    return
  fi
  if printf '%s' "$out" | grep -qi "lockfile changed\|state file writeback\|discarding"; then
    fail "devモード中は状態ファイルの検知がスキップされる(スキップされず検知が出てしまった)"
  else
    pass "devモード中は状態ファイルの検知がスキップされる"
  fi
}

log "REPO_ROOT: $REPO_ROOT"
log "対象ツール: $TOOLS"
log

# ── windows-terminal: Windows 側の settings.json へのマージ ──────────────
# 実機の Windows には触れない。%LOCALAPPDATA% は DOTFILES_WT_LOCALAPPDATA で
# サンドボックスへ差し替え、reg.exe / wslpath はスタブを PATH の先頭に置く。
# フォントは配置済みにしてネットワークを使わない。
scenario_windows_terminal() {
  log "=== windows-terminal: settings.json へのマージ ==="
  local sbx local_dir state settings out rc style

  sbx="$(mktemp -d)"
  CREATED_DIRS+=("$sbx")
  local_dir="$sbx/winlocal"
  state="$local_dir/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState"
  settings="$state/settings.json"
  mkdir -p "$state" "$local_dir/Microsoft/Windows/Fonts" "$sbx/stub"
  for style in Regular Bold Italic BoldItalic; do
    : >"$local_dir/Microsoft/Windows/Fonts/UDEVGothic35NFLG-$style.ttf"
  done
  # query は「未登録」を返し、add は呼び出しを記録する。
  cat >"$sbx/stub/reg.exe" <<'STUB'
#!/bin/sh
[ "$1" = query ] && exit 1
echo "$@" >>"$(dirname "$0")/../reg.log"
STUB
  cat >"$sbx/stub/wslpath" <<'STUB'
#!/bin/sh
echo "$2"
STUB
  chmod +x "$sbx/stub/reg.exe" "$sbx/stub/wslpath"
  printf '%s\n' '{"copyOnSelect":true,"profiles":{"defaults":{"colorScheme":"One Half Dark","padding":"4"},"list":[{"name":"machine-only","guid":"{1}"}]},"schemes":[{"name":"mine"}]}' >"$settings"
  cp "$settings" "$sbx/original.json"
  EXTRA_ENV=("PATH=$sbx/stub:$PATH")

  out="$(run_deploy "$sbx" --dry-run --only windows-terminal 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$settings" "$sbx/original.json" && [ ! -e "$sbx/reg.log" ]; then
    pass "--dry-run は settings.json もレジストリも変えない"
  else
    fail "--dry-run が変更を加えた、または失敗した (exit=$rc)"
    log "$out"
  fi

  out="$(run_deploy "$sbx" --force --only windows-terminal 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ] && jq -e '
    .copyOnSelect and .profiles.defaults.colorScheme == "Dracula"
    and .profiles.defaults.font.face == "UDEV Gothic 35NFLG"
    and .profiles.defaults.padding == "4"
    and .profiles.list == [{"name":"machine-only","guid":"{1}"}]
    and ([.schemes[].name] == ["mine","Dracula"])' "$settings" >/dev/null; then
    pass "見た目のキーと配色だけが書き込まれ、他の設定は残る"
  else
    fail "settings.json のマージ結果が期待と違う (exit=$rc)"
    log "$out"
  fi
  if cmp -s "$settings.backup" "$sbx/original.json" && grep -q '^add ' "$sbx/reg.log"; then
    pass "書き換え前の内容がバックアップされ、フォントが登録される"
  else
    fail "バックアップかフォント登録が行われていない"
  fi

  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only windows-terminal 2>&1)"
  if [ "$(find "$state" -type f | wc -l)" -eq 2 ]; then
    pass "2回目は書き換えず、バックアップも増えない"
  else
    fail "2回目の deploy でファイルが増えた"
    log "$out"
  fi

  printf '{ // comment\n' >"$settings"
  cp "$settings" "$sbx/broken.json"
  wait_for_next_second
  out="$(run_deploy "$sbx" --force --only windows-terminal 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ] && cmp -s "$settings" "$sbx/broken.json"; then
    pass "解析できない settings.json は変更せずに失敗する"
  else
    fail "解析できない settings.json の扱いが期待と違う (exit=$rc)"
    log "$out"
  fi

  # HOME だけを差し替えた実行が実機の Windows を書き換えないこと。
  # ガードが壊れても実機に届かないよう、cmd.exe もスタブにする。
  cat >"$sbx/stub/cmd.exe" <<'STUB'
#!/bin/sh
: >"$(dirname "$0")/../cmd.log"
STUB
  chmod +x "$sbx/stub/cmd.exe"
  # getent が無い環境（macOS）はホームを引けず、WSL の判定でスキップする。
  local expected='sandbox run'
  command -v getent >/dev/null 2>&1 || expected='not running under WSL'
  sandbox_env "$sbx"
  out="$(env "${SANDBOX_ENV[@]}" "${EXTRA_ENV[@]}" DOTFILES_WT_LOCALAPPDATA= \
    "$REPO_ROOT/windows-terminal/deploy.sh" 2>&1)"
  if printf '%s' "$out" | grep -q "$expected" && [ ! -e "$sbx/cmd.log" ]; then
    pass "HOME を差し替えた実行では Windows 側を探さずスキップする"
  else
    fail "HOME を差し替えた実行でスキップされない"
    log "$out"
  fi
  EXTRA_ENV=()
}

scenario_backup_symlink_idempotent_uninstall
log
scenario_no_backup
log
scenario_only_filter
log
scenario_source_tree_disappears
log
scenario_edit_isolation
log
scenario_generation_gc
log
scenario_migration_no_backup_for_repo_owned_symlink
log
scenario_symlink_ownership_and_standalone_deploy
log
scenario_claude_source_tree_disappears
log
scenario_claude_settings_machine_merge
log
scenario_claude_allow_preservation
log
scenario_claude_machine_json_fixed_path
log
scenario_claude_machine_md_fixed_path
log
scenario_opencode_machine_md_instructions
log
scenario_codex_generated_agents_md
log
scenario_persona_cli
log
scenario_skill_migration
log
scenario_skill_multi_agent_distribution
log
scenario_agent_instructions_not_installed_skip
log
scenario_muse_settings
log
scenario_grok_managed_config
log
scenario_claude_dry_run_matches_deployed_state
log
scenario_claude_dry_run_before_first_deploy
log
scenario_distribution_artifact_cleanup
log
scenario_dev_mode_source_tree_protection
log
scenario_ocw_meter_removed_on_uninstall
log
scenario_new_scheme_skill_removed_and_restored
log
scenario_old_scheme_skill_removed_by_uninstall
log
scenario_user_skill_pointing_elsewhere_in_repo_not_swept
log
scenario_cleanup_skipped_while_other_tool_in_scope
log
scenario_cleanup_skipped_when_symlink_removal_fails
log
scenario_cleanup_dry_run_matches_reality
log
scenario_cleanup_removes_orphaned_scratch_without_generation
log
scenario_status
log
scenario_rollback
log
scenario_dev_mode
log
scenario_dev_mode_rollback
log
scenario_state_writeback
log
scenario_windows_terminal
log

if [ "$FAIL" -eq 0 ]; then
  log "[OK] deploy_smoke: 全チェックに合格しました。"
else
  log "[NG] deploy_smoke: 一部のチェックに失敗しました。"
fi

# 明示的な exit は使わない。shellcheck は「trap で登録した関数の後に exit
# があると、その関数への呼び出しが無い（SC2329）」と誤検知する既知の癖が
# あるため（trap ... EXIT からの呼び出しを制御フロー解析が追えない）。
# 最後の式の終了コードをそのままスクリプトの終了コードにする。
[ "$FAIL" -eq 0 ]
