#!/bin/sh
#
# claude/hooks/secret-guard.sh — PreToolUse フック。
#
# 秘密ファイルを、ファイルツールとシェルの読み書きの両方で deny する（Claude・Grok
# 共通）。配布する settings.json に `permissions.deny` は置かない（Grok が読むと、
# 照合できないコマンドまで確認に回るため）ので、ここが唯一の歯止め。
#
# 防ぐのは AI のうっかりで、わざと隠した操作ではない。**触るファイルが確定できない
# 入力には何も言わない。** パスが文字列として出るだけのコマンドと、中身を出さない
# 操作（`ls`・`ssh -i`・`test -f`・`source` など）も止めない。
#
# 設計と受け入れた残余リスクは docs/adr/DOC-2612140118_permission-rules-to-hooks.md。

INPUT="$(cat)"

# 速い経路: シェルの呼び出し（入力に `"command"` キーがある）は、守る対象の字面が
# 無ければ python を起動せず抜ける。ファイルツールは、名前に字面が出ない symlink
# も解決して見るので常に調べる。
case "$INPUT" in
  *".env"* | *"secrets"* | *"master.key"* | *"credentials"* | *".ssh"* | *".aws"* | *".config"* | *".netrc"*) ;;
  *'"command"'*) exit 0 ;;
esac

# python3 が無ければ何も言わない。
command -v python3 >/dev/null 2>&1 || exit 0

# 入力は stdin で渡す。引数1つで渡すと、`Write` の本文が 128 KiB を超えたとき exec が
# 失敗する。`-I` は、開いているリポの `json.py` などを読み込ませないため。
PY_SRC="$(
  cat <<'PYEOF'
import fnmatch
import json
import os
import re
import sys

# 共有の字句解析は、フックの実体（symlink を解決した先）の隣から読む。作業ツリーと
# 世代ディレクトリに __pycache__ を作らない。読めなければ何も言わない。
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(os.environ["GUARD_HOOK_PATH"])))
try:
    from shell_lex import program_words, simple_commands
except Exception:
    sys.exit(0)

# 守る対象はこの2つの表がすべて。作業ディレクトリ（と会話を始めたディレクトリ）直下
# からの相対と、ホームからの相対。
CWD_FILES = (".env", ".env.*", "config/master.key", "config/credentials*.yml.enc")
CWD_DIRS = ("secrets",)
HOME_DIRS = (".ssh", ".aws", ".config/deepseek", ".config/opencode", ".config/gh")
HOME_FILES = (".git-credentials", ".netrc")

# ファイルツールがパスを渡すキー。`resolvedPath` は Grok が足す絶対パス。
# Glob / list_dir は名前しか返さないので、フックの matcher に入れない。
PATH_KEYS = ("file_path", "target_file", "path", "notebook_path", "target_notebook")
SHELL_TOOLS = ("Bash", "Shell", "run_terminal_command")

# 引数のファイルの中身を読み書きするコマンドと、値を次の語で取るオプション
# （その値はファイル名でないので読み飛ばす）。
READERS = {
    name: set()
    for name in (
        "base32 base64 bat cat cp emacs hexdump less more mv nano nl nvim od "
        "paste sort strings tac tee truncate uniq vi vim xxd"
    ).split()
}
READERS.update(
    {
        "head": {"-n", "-c"},
        "tail": {"-n", "-c"},
        "cut": {"-d", "-f", "-c", "-b"},
        "rsync": {"-e"},
        "diff": {"-x"},
        "scp": {"-i", "-o", "-P", "-F", "-J"},
    }
)

# 最初の位置引数がファイルでない（検索語・スクリプト・フィルタ）コマンド。
# (その指定を代わりにするオプション, ファイルを値に取るオプション, 値を読み飛ばすオプション)
GREP = (
    {"-e", "--regexp", "-f", "--file"},
    {"-f", "--file"},
    {"-m", "-A", "-B", "-C", "-d", "-D", "-g", "-t", "-T", "--glob", "--type"},
)
SED = ({"-e", "--expression", "-f", "--file"}, {"-f", "--file"}, set())
AWK = ({"-f", "--file"}, {"-f", "--file"}, {"-v", "-F", "--assign"})
JQ = ({"-f", "--from-file"}, {"-f", "--from-file"}, {"--indent"})
YQ = (
    {"--from-file"},
    {"--from-file"},
    {"--indent", "-I", "-o", "--output-format", "-p", "--input-format", "-f"},
)
# フィルタの前に置ける yq のサブコマンド。
YQ_COMMANDS = ("e", "eval", "ea", "eval-all")
PATTERN_FIRST = {
    "grep": GREP, "egrep": GREP, "fgrep": GREP, "zgrep": GREP, "rg": GREP,
    "sed": SED, "awk": AWK, "gawk": AWK, "mawk": AWK, "jq": JQ, "yq": YQ,
}
# 値が除外・絞り込みの名前であるオプション。読み書きするファイルではない。
FILTERS = {"--exclude", "--exclude-dir", "--include"}
# 名前と値の2語を取る jq のオプション。値がファイルのものは True。
JQ_PAIRS = {"--arg": False, "--argjson": False, "--slurpfile": True, "--rawfile": True}

HOME = os.path.expanduser("~")
PROJECT_DIR = os.environ.get("CLAUDE_PROJECT_DIR")
HOME_RE = re.compile(r"^(~|\$HOME|\$\{HOME\})(?=/|$)")


def forms(path):
    # `..` をたたんだものと、symlink を解決したもの。
    return {os.path.normpath(path), os.path.realpath(path)}


def under(path, directory):
    return path == directory or path.startswith(directory + os.sep)


def is_secret(path, cwd, moved=False):
    # moved: 手前に `cd` があり、相対パスがどこを指すか分からない。
    path = HOME_RE.sub(lambda _: HOME, path)
    if not path or "\0" in path:
        return False
    if not os.path.isabs(path):
        if cwd is None or moved:
            return False
        path = os.path.join(cwd, path)
    for target in forms(path):
        for home in forms(HOME):
            if any(under(target, os.path.join(home, d)) for d in HOME_DIRS):
                return True
            if any(target == os.path.join(home, f) for f in HOME_FILES):
                return True
        # symlink の秘密ディレクトリ（`~/.ssh` が別の場所を指すなど）の実体。
        if any(under(target, os.path.realpath(os.path.join(HOME, d))) for d in HOME_DIRS):
            return True
        if any(target == os.path.realpath(os.path.join(HOME, f)) for f in HOME_FILES):
            return True
        # `cwd` は会話の中の `cd` に付いて動くので、会話を始めたディレクトリも基準にする。
        for base in {f for d in (cwd, PROJECT_DIR) if d for f in forms(d)}:
            rel = os.path.relpath(target, base)
            if any(under(rel, d) for d in CWD_DIRS):
                return True
            if any(
                rel.count(os.sep) == pattern.count("/") and fnmatch.fnmatchcase(rel, pattern)
                for pattern in CWD_FILES
            ):
                return True
    return False


def file_arguments(program, args):
    # コマンドの引数のうち、ファイル名として読み書きされうるもの。
    spec = PATTERN_FIRST.get(program)
    if spec is None:
        if program == "dd":
            return [a[3:] for a in args if a.startswith(("if=", "of="))]
        gives, takes_file, skips = set(), set(), READERS.get(program)
        if skips is None:
            return []
    else:
        gives, takes_file, skips = spec
        if spec is YQ and args[:1] and args[0] in YQ_COMMANDS:
            args = args[1:]
    files, i, needs_pattern, options = [], 0, spec is not None, True
    while i < len(args):
        arg = args[i]
        i += 1
        if options and arg == "--":
            options = False
        elif options and arg.startswith("-") and len(arg) > 1:
            name, eq, value = arg.partition("=")
            if name in FILTERS:
                i += not eq
                continue
            if spec is JQ and name in JQ_PAIRS:
                if JQ_PAIRS[name]:
                    files += args[i + 1 : i + 2]
                i += 2
                continue
            # `-rf x` のようにまとめた形は、最後の文字が値を取る。
            if not name.startswith("--") and len(name) > 2:
                name = "-" + name[-1]
            needs_pattern = needs_pattern and name not in gives
            if name in takes_file or name in skips or name in gives:
                if not eq:
                    value = args[i] if i < len(args) else ""
                    i += 1
                if name in takes_file:
                    files.append(value)
            elif eq:
                files.append(value)
        elif needs_pattern:
            needs_pattern = False
        else:
            files.append(arg)
    return files


def secret_in_command(command, cwd):
    moved = set()  # `cd` があったコマンド置換の階層
    for scope, words, redirects in simple_commands(command)[0]:
        elsewhere = any(scope[:depth] in moved for depth in range(len(scope) + 1))
        words = program_words(words)
        if words[:1] == ["sudo"]:
            words = program_words(words[1:])
        candidates = [target for kind, target in redirects if kind != "H"]
        if words:
            program = os.path.basename(words[0])
            if program in ("cd", "pushd", "popd"):
                moved.add(scope)
            candidates += file_arguments(program, words[1:])
        for path in candidates:
            if is_secret(path, cwd, elsewhere):
                return path
    return None


def main():
    try:
        payload = json.loads(sys.stdin.buffer.read())
        tool = payload.get("tool_name")
        tool_input = payload.get("tool_input") or {}
        cwd = payload.get("cwd") or None
        if tool in SHELL_TOOLS:
            command = tool_input.get("command")
            found = secret_in_command(command, cwd) if isinstance(command, str) else None
        else:
            paths = [tool_input.get(key) for key in PATH_KEYS]
            paths.append(payload.get("resolvedPath"))
            found = next(
                (p for p in paths if isinstance(p, str) and is_secret(p, cwd)), None
            )
    except Exception:
        sys.exit(0)
    if found is None:
        sys.exit(0)
    out = {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": f"secret-guard: '{found}' は秘密ファイルです。"
            "読み書きできません（必要なら人間に頼んでください）",
        }
    }
    sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")


main()
PYEOF
)"

printf '%s' "$INPUT" | GUARD_HOOK_PATH="$0" python3 -I -c "$PY_SRC"
exit 0
