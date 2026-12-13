#!/usr/bin/env bash
#
# tests/secret_guard_test.sh — claude/hooks/secret-guard.sh のスタンドアロンテスト。
#
# 「拒否する」と「何も言わない」の両方を固定する。**拒否の例を足すときは、近い形の
# 無音の例も足す**（誤検知は無人の作業を止める）。
#
# HOME と作業ディレクトリは一時ディレクトリに向ける。実物の秘密ファイルは読まない。
#
# Usage:
#   tests/secret_guard_test.sh
set -uo pipefail

SCRIPT_DIR=$(
  cd "$(dirname "$0")" || exit 1
  pwd
)
HOOK="$SCRIPT_DIR/../claude/hooks/secret-guard.sh"

# AI の会話の中で流しても結果が変わらないようにする。
unset CLAUDE_PROJECT_DIR

FAIL=0
SBX="$(mktemp -d)"
trap 'rm -rf "$SBX"' EXIT

H="$SBX/home"
W="$SBX/work"
mkdir -p "$H/.ssh" "$H/.config/gh" "$W/config" "$W/secrets" "$W/sub"
printf 'dummy\n' >"$H/.ssh/id_dummy"
printf 'dummy\n' >"$W/.env"
# 名前に守る対象の字面が出ない symlink と、実体が別の場所にある秘密ディレクトリ。
ln -s "$H/.ssh/id_dummy" "$W/innocent"
mkdir -p "$SBX/vault"
ln -s "$SBX/vault" "$H/.aws"

# payload <ツール名> <入力のキー> <値>
payload() {
  python3 -c '
import json, sys
tool, key, value, cwd = sys.argv[1:]
print(json.dumps({"tool_name": tool, "cwd": cwd, "tool_input": {key: value}}))
' "$1" "$2" "$3" "${PAYLOAD_CWD:-$W}"
}

# expect <deny|silent> <ツール名> <入力のキー> <値>
expect() {
  local want="$1" out got=silent
  out="$(payload "$2" "$3" "$4" | HOME="$H" "$HOOK")"
  case "$out" in
    *'"permissionDecision": "deny"'*) got=deny ;;
    '') ;;
    *) got="other: $out" ;;
  esac
  if [ "$got" = "$want" ]; then
    printf '  [PASS] %s %s %q\n' "$want" "$2" "$4"
  else
    printf '  [FAIL] %s を期待したが %s: %s %q\n' "$want" "$got" "$2" "$4" >&2
    FAIL=1
  fi
}

echo "=== ファイルツール（Claude と Grok の入力の形） ==="
# `~` を展開させずにフックへ渡すパスは、引用符つきのヒアドキュメントに並べる。
while IFS= read -r path; do
  expect deny Read file_path "$path"
  expect deny read_file target_file "$path"
done <<'EOF'
.env.local
secrets/a/b.txt
config/master.key
config/credentials.production.yml.enc
~/.aws/credentials
~/.config/deepseek/key
~/.config/opencode/a.json
~/.config/gh/hosts.yml
~/.git-credentials
~/.netrc
sub/../.env
EOF
for path in "$W/.env" "$H/.ssh/id_dummy" "$W/innocent" "$SBX/vault/credentials"; do
  expect deny Read file_path "$path"
  expect deny read_file target_file "$path"
done
expect deny Edit file_path .env
expect deny Write file_path secrets/new
expect deny MultiEdit file_path config/master.key
expect deny NotebookEdit notebook_path secrets/n.ipynb
expect deny Grep path secrets
expect deny search_replace file_path "$W/.env"
expect deny write file_path "$W/.env"
expect deny Delete file_path "$H/.ssh/id_dummy"
expect deny grep path "$H/.ssh"
expect deny StrReplace path "$W/.env"
for path in README.md .envrc sub/.env config/database.yml "$H/.config/nvim/init.lua" "$W"; do
  expect silent Read file_path "$path"
  expect silent read_file target_file "$path"
done
expect silent Write content 'cat ~/.ssh/id_dummy'

echo "=== シェル: 拒否する ==="
# 展開させない文字列は、引用符つきのヒアドキュメントに並べる。
while IFS= read -r command; do
  expect deny Bash command "$command"
  expect deny run_terminal_command command "$command"
done <<'EOF'
cat .env
cat ./.env.production
cd /tmp && cat ~/.ssh/id_dummy
cat "$HOME/.netrc"
head -n 5 ${HOME}/.git-credentials
tail -f secrets/log
grep KEY .env
grep -e KEY -- .env
grep -f .env README.md
rg -n token ~/.config/gh
sed -n 1p config/master.key
sed -i s/a/b/ .env
awk -F= '{print $2}' .env
jq -r .token ~/.config/opencode/auth.json
jq --rawfile k ~/.ssh/id_dummy -n '$k'
diff .env.example .env
base64 ~/.aws/credentials
cp .env /tmp/x
mv /tmp/x config/credentials.yml.enc
echo x | tee -a .env
dd if=~/.ssh/id_dummy of=/tmp/x
echo KEY=1 >> .env
echo x >secrets/token
wc -l < .env
x=$(cat .env)
echo "$(< ~/.netrc)"
timeout 5 cat .env
sudo cat ~/.ssh/id_dummy
/bin/cat .env
ls && cat innocent ~/.ssh/id_dummy
EOF
# 改行をまたぐ形。
expect deny Bash command $'git status\ncat .env'

echo "=== シェル: 何も言わない ==="
while IFS= read -r command; do
  expect silent Bash command "$command"
  expect silent run_terminal_command command "$command"
done <<'EOF'
echo .env >> .gitignore
git commit -m "~/.ssh の扱い"
grep -n '.env' .gitignore
grep -r --exclude=.env --exclude-dir secrets x .
rsync -a --exclude .env src/ host:/tmp/
grep -e .env README.md
sed -n '/secrets/p' README.md
jq '.credentials' package.json
yq e '.env' ci.yml
yq -o json '.env' ci.yml
diff -r -x .env a b
cat <<< '.env'
ls ~/.ssh
ssh -i ~/.ssh/id_dummy host
scp -i ~/.ssh/id_dummy a.txt host:/tmp/
git check-ignore .env
test -f .env
source .env
cat "$KEY_FILE"
grep -r x .
python3 -c 'open(".env").read()'
cd ~/.ssh && cat id_dummy
cd sub && cat .env
cat .envrc .env-sample docs/secrets.md
cat sub/.env
cat ~/.config/nvim/init.lua
EOF
expect silent Bash command $'cat <<\'DOC\' > note.md\ncat ~/.ssh/id_dummy\nDOC'
expect silent Bash command $'git commit -m "$(cat <<\'EOF\'\ncat .env を止める\nEOF\n)"'

echo "=== cd でサブディレクトリに移ったあと ==="
export CLAUDE_PROJECT_DIR="$W"
PAYLOAD_CWD="$W/sub" expect deny Read file_path "$W/.env"
PAYLOAD_CWD="$W/sub" expect deny Bash command 'cat ../.env'
unset CLAUDE_PROJECT_DIR

echo "=== フックの起動 ==="
# 開いているリポに標準ライブラリと同じ名前のファイルがあっても、それを読み込まない。
mkdir -p "$SBX/shadow"
printf 'raise SystemExit(0)\n' >"$SBX/shadow/json.py"
out="$(payload Read file_path .env | (cd "$SBX/shadow" && HOME="$H" "$HOOK"))"
# 128 KiB を超える入力。
big="$(python3 -c 'import json, sys
print(json.dumps({"tool_name": "Write", "cwd": sys.argv[1],
                  "tool_input": {"file_path": "secrets/x", "content": "a" * 200000}}))' "$W" |
  HOME="$H" "$HOOK")"
for result in "$out" "$big"; do
  case "$result" in
    *'"permissionDecision": "deny"'*) printf '  [PASS] deny\n' ;;
    *)
      printf '  [FAIL] deny を期待した: %q\n' "$result" >&2
      FAIL=1
      ;;
  esac
done

if [ "$FAIL" -eq 0 ]; then
  echo "All secret-guard tests passed."
else
  echo "secret-guard tests FAILED" >&2
fi
exit "$FAIL"
