#!/bin/sh
#
# claude/hooks/git-guard.sh — PreToolUse フック。
#
# 担保するのは、保護ブランチ（main / master）を書き換える次の2つ:
#
#   1. `gh pr merge` のマージ先（base）が保護ブランチで、リモートの base 上の
#      `.claude/pr-review.yml` に `default_branch_merge: auto` の宣言が無ければ
#      deny。宣言が確認できなくても deny。
#   2. 宛先が保護ブランチと確定できる `git push` は、Claude では ask、Grok では
#      deny。配布する settings.json に `permissions.ask` は置かないので、ここが
#      唯一の歯止め。
#
# 承認・CI・「待て」の確認はフックに持ち込まない（スキル側の責務。ADR
# DOC-2611261545 §3.3）。
#
# `allow` を返すのは、base が保護ブランチでない（か宣言がある）`gh pr merge` が
# 1つだけで、ほかが傘のマージの手順で使うコマンドのときだけ。allow はコマンド
# 全体に効き、auto mode の分類器も飛ばすため。
#
# 防ぐのは AI のうっかりで、シェルの構文を正確に読むことは目標にしない。読むのは
# 日常的に書く形までで、珍しい形の見落としは残余リスク（ADR DOC-2612140118 §4）。
#
# それ以外は何も言わない。**判定できない入力も何も言わない。** 「判定できなければ
# ask に倒す」という初版（PR #94）の設計思想は破棄した。シェルコマンドの大半は
# 静的解析できないため、その方針は事実上「大半を ask にする」と同義であり、
# `cd <repo> && git status` のような読み取り専用コマンドまで承認ダイアログを出して
# 無人ペインを止めていた。
#
# 設計の根拠・却下案・受け入れた残余リスクは
# docs/adr/DOC-2609121719_git-operation-permission-policy.md、保護ブランチ向きに
# 宣言（opt-in）を足した docs/adr/DOC-2611261545_default-branch-merge-opt-in.md、
# push の判定を足して `permissions.ask` を無くした
# docs/adr/DOC-2612140118_permission-rules-to-hooks.md を参照。

# 保護ブランチの定義はここ1箇所のみ。
GIT_GUARD_PROTECTED_BRANCHES="main master"

INPUT="$(cat)"

# 速い経路: `gh` `pr` `merge` の字面が揃わない入力は JSON パースすら行わず抜ける。
# このフックは全 Bash 呼び出しで走るため、対象外のコマンドを安く捨てる。
case "$INPUT" in
  *"gh"*"pr"*"merge"* | *"git"*"push"*) ;;
  *) exit 0 ;;
esac

# python3 が無ければ何も言わない（ask に倒さない）。フックが唯一の担保である
# のは事実だが、判定できないことを理由に人間を呼ぶのは上記のとおり破棄した方針。
command -v python3 >/dev/null 2>&1 || exit 0

GIT_GUARD_PROTECTED_BRANCHES="$GIT_GUARD_PROTECTED_BRANCHES" python3 - "$INPUT" <<'PYEOF'
import itertools
import json
import os
import re
import shlex
import subprocess
import sys
import time
import urllib.parse

PROTECTED = set(os.environ.get("GIT_GUARD_PROTECTED_BRANCHES", "main master").split())
# `claude/settings.json` のフック側 timeout（25秒）より短くしておく。ただし
# 「gh は生きているが遅い」状態ではフックだけが先に諦めて無音になり、後続の
# `gh pr merge` 本体（タイムアウト無し）は成功しうる。この窓は ADR §7 に
# 残余リスクとして明記してある。
GH_TIMEOUT = 12
# 宣言の読み取り（保護ブランチ向きと確定した後だけ）。超えたら deny。
# GH_TIMEOUT + これ = 20秒 < フックの timeout 25秒（ADR DOC-2611261545 §2.6）。
GH_TIMEOUT_DECLARATION = 8
# `gh pr merge` が複数あるとき、この秒数を使い切ったら残りは調べない（フックが
# timeout で落ちると、push の判定まで失われる）。
GH_BUDGET = 12
GIT_TIMEOUT = 3

# 宣言の値の解釈。先頭の階層（インデント無し）の1行だけを見る（YAML パーサは
# 前提にしない）。形が違うものは宣言なし（ADR DOC-2611261545 §2.1 / §2.5）。
# YAML のとおり、コロンの後ろは空白が必須、引用符は対で閉じる、コメントの `#` の
# 前も空白が必須（`auto#x` は値が `auto#x`、`key:auto` はマッピングではない）。
DECLARATION_RE = re.compile(
    r"""^default_branch_merge:[ \t]+(?:auto|"auto"|'auto')(?:[ \t]+#.*)?[ \t]*$"""
)
PR_URL_RE = re.compile(r"^https?://([^/]+)/([^/]+)/([^/]+)/pull/[0-9]+")

# `gh pr merge` のうち、値をスペース区切りで取るオプション。次のトークンを
# マージ対象（PR 番号 / URL / ブランチ名）と取り違えないために読み飛ばす。
MERGE_VALUE_TAKING = {
    "-b",
    "--body",
    "-F",
    "--body-file",
    "-t",
    "--subject",
    "--match-head-commit",
    "-A",
    "--author-email",
}
# 値を取る短いオプションの文字（`-sb msg` のようにまとめた形を読むため）。
MERGE_VALUE_LETTERS = "bFtAR"

# 対象リポジトリを cwd から動かすオプション。base の解決を cwd 任せにすると
# 別リポジトリのブランチで判定してしまうため、`gh pr view` 側へ引き継ぐ。
# `--repo` は `gh pr` 配下の inherited flag であり、`gh` の直後だけでなく
# `pr merge` の後ろにも書ける（`gh pr merge 7 -R owner/repo`）。片側しか
# 見ないと、その値をマージ対象と取り違えて cwd 基準で解決してしまう。
REPO_FLAGS = {"-R", "--repo"}

# ヒアドキュメントの開始（`<<EOF` / `<<'EOF'` / `<<-"EOF"`）。
HEREDOC_RE = re.compile(
    r"""<<(?P<dash>-?)[ \t]*(?P<word>'[^'\n]*'|"[^"\n]*"|[^\s;&|()<>'"]+)"""
)
REDIRECT_RE = re.compile(r"&>>?|>>|>&|>\||<&|<>|<|>")
FD_RE = re.compile(r"(?<![^ \t\n;&|()])[0-9]+\Z")
# scan() がリダイレクトの位置に置く語の1文字目（コマンドに現れない制御文字）。
MARK = "\x01"

# これがコマンドの文字列のどこかにあれば、引用符の内外を問わず allow を返さない。
# 読み違えの余地がある入力を、構文を読む前に外す。
NO_ALLOW_RE = re.compile(r"""\$[({']|`|[<>]\(|<<|\(\(|\\\s#""")

# 後ろのコマンドをそのまま実行する語と、値を別の語で取るそのオプション。
WRAPPERS = {
    "command": set(),
    "env": {"-u", "--unset", "-C", "--chdir"},
    "nohup": set(),
    "time": set(),
    "timeout": {"-k", "--kill-after", "-s", "--signal"},
}

ASSIGNMENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*\+?=")

# `git` の全体オプションと `git push` のオプションのうち、値をスペース区切りで取るもの。
GIT_VALUE_TAKING = {"-c", "--git-dir", "--work-tree", "--namespace", "--config-env"}
PUSH_VALUE_TAKING = {"--push-option", "--receive-pack", "--exec", "--repo"}

# `allow` を返してよいコマンドに並んでいてよい、表示だけのコマンド。
DISPLAY_COMMANDS = {"cd", "cat", "cut", "echo", "grep", "head", "printf", "pwd", "tail", "true", "wc"}


def emit(decision, reason=None):
    out = {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
        }
    }
    if reason is not None:
        out["hookSpecificOutput"]["permissionDecisionReason"] = reason
    sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
    sys.exit(0)


def say_nothing():
    sys.exit(0)


def scan(command):
    # コマンドを、実行される単位の「論理行」に切り分ける。返すのは
    # 論理行のリストで、要素は (どのコマンド置換の中か, 文字列)。**引用符の中の改行では切らない。** 物理行ごとに
    # 見ると、複数行のコミットメッセージや `"$(cat <<'EOF' ...)"` の本文が素の
    # コマンドに化けて誤検知する。ヒアドキュメントの本文・行コメント・行末の
    # `\` による継続もここで落とす。
    #
    # 引用符の内外を知っているのはここだけなので、次の2つもここで済ませる:
    # 引用符の外のリダイレクトは MARK で始まる目印の語に置き換える、コマンド
    # 置換の中身は別の論理行にする。
    lines = []
    scan_span(command.replace(MARK, " "), 0, None, (), lines, itertools.count())
    return lines


def scan_span(command, i, closer, scope, lines, ids):
    # `i` から `closer`（コマンド置換の閉じ。最上位は None）までを読み、次の位置を
    # 返す。置換の中身は、それを含む論理行の後ろに並べる（同じ行で手前にある
    # `cd` を、中身の判定に効かせるため）。
    buf, stack, pending, inner = [], [], [], []
    n = len(command)

    def flush():
        lines.append((scope, "".join(buf)))
        lines.extend(inner)
        del buf[:]
        del inner[:]

    def redirect(kind):
        buf.append(" " + MARK + kind + " ")

    while i < n:
        ch = command[i]
        top = stack[-1] if stack else None
        if top == "'":
            if ch == "'":
                stack.pop()
        elif ch == "\\":
            if command[i + 1 : i + 2] != "\n":
                buf.append(command[i : i + 2])
            i += 2
            continue
        elif ch == closer == "`":
            i += 1
            break
        elif command.startswith("$((", i):
            stack += ["a", "a"]  # 算術式。中の `<<` はシフト
            buf.append("$((")
            i += 3
            continue
        elif ch == "`" or command.startswith("$(", i):
            end_of = "`" if ch == "`" else ")"
            start = i + len("`" if ch == "`" else "$(")
            i = scan_span(command, start, end_of, scope + (next(ids),), inner, ids)
            buf.append("$SUB")
            continue
        elif top == '"':
            if ch == '"':
                stack.pop()
        elif ch in "'\"":
            stack.append(ch)
        elif ch == "#" and (i == 0 or command[i - 1] in " \t\n;&|()<>"):
            end = command.find("\n", i)
            i = n if end < 0 else end
            continue
        elif ch == "(":
            arithmetic = top == "a" or command.startswith("((", i)
            stack.append("a" if arithmetic else "(")
        elif ch == ")":
            if top in ("(", "a"):
                stack.pop()
            elif closer == ")":
                i += 1
                break
        elif top != "a" and ch in "<>" and command[i + 1 : i + 2] == "(":
            i += 1  # プロセス置換。中身は `(` で区切られる
            continue
        elif top != "a" and command.startswith("<<<", i):
            redirect("R")
            i += 3
            continue
        elif top != "a" and command.startswith("<<", i) and heredoc_at(command, i):
            match = heredoc_at(command, i)
            word = match.group("word")
            delimiter = word.strip("'\"").replace("\\", "")
            pending.append((delimiter, match.group("dash") == "-"))
            redirect("R")
            buf.append(word)
            i = match.end()
            continue
        elif top != "a" and REDIRECT_RE.match(command, i):
            operator = REDIRECT_RE.match(command, i).group(0)
            if operator[0] != "&":
                # `2>&1` の `2` を引数と取り違えない。fd 番号は記号に密着した数字
                # だけで、`gh pr merge 5 >log` の `5` は引数。
                buf[:] = [FD_RE.sub("", "".join(buf))]
            redirect("D" if operator == ">&" else "W" if ">" in operator else "R")
            i += len(operator)
            continue
        elif ch == "\n":
            for delimiter, dash in pending:
                found = False
                while i < n and not found:
                    end = command.find("\n", i + 1)
                    end = n if end < 0 else end
                    body = command[i + 1 : end]
                    i = end
                    found = (body.lstrip("\t") if dash else body) == delimiter
            del pending[:]
            if '"' not in stack and "'" not in stack:
                flush()
                i += 1
                continue
            if i >= n:
                break
            ch = "\n"
        buf.append(ch)
        i += 1
    flush()
    return i


def heredoc_at(command, i):
    # 数字だけの終端語は、算術式のシフト（`1<<2`）とみなす。
    match = HEREDOC_RE.match(command, i)
    return match if match and not match.group("word").isdigit() else None


def lex(line):
    # `;` が前の語に密着した形（`cd /tmp; gh pr merge 1`）でも区切りが残るよう、
    # `punctuation_chars` 付きの lexer で `;` / `&&` / `||` / `|` などを独立した
    # トークンにする。クォートは lexer が解釈するため、引用符の中の `;` では
    # 切れない。コメントは scan() が落としてあるので `commenters` は空にする
    # （既定の `#` のままだと URL のフラグメント以降が捨てられる）。
    lexer = shlex.shlex(line, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    try:
        return list(lexer)
    except ValueError:
        return None


def is_separator(token):
    if token in ("{", "}", "do", "then", "else", "elif", "if", "while", "until", "!"):
        return True
    return bool(token) and set(token) <= set(";&|()")


def split_redirects(segment):
    # (リダイレクトを除いた語, ファイルへ書くリダイレクトがあるか) を返す。
    # リダイレクトは scan() が置いた目印の語で見分ける（引用符の中の `<` `>` は
    # ただの引数）。
    words, writes = [], False
    i = 0
    while i < len(segment):
        token = segment[i]
        if token.startswith(MARK):
            target = segment[i + 1] if i + 1 < len(segment) else ""
            kind = token[1:]
            if target != "/dev/null" and (
                kind == "W" or (kind == "D" and target not in ("1", "2", "-"))
            ):
                writes = True
            i += 2
            continue
        words.append(token)
        i += 1
    return words, writes


def parse_command(command):
    # (単純コマンドの語の並びのリスト, それぞれがどのコマンド置換の中か, clean)
    # を返す。
    clean = NO_ALLOW_RE.search(command) is None
    segments, scopes = [], []
    for scope, line in scan(command):
        tokens = lex(line)
        if tokens is None:
            clean = False
            continue
        segment = []
        for token in tokens + [";"]:
            if not is_separator(token):
                segment.append(token)
                continue
            words, writes = split_redirects(segment)
            clean = clean and not writes
            if words:
                segments.append(words)
                scopes.append(scope)
            segment = []
    return segments, scopes, clean


def program_words(words):
    # 先頭の環境変数の代入と、後ろのコマンドをそのまま実行するだけの語を、
    # そのオプション（と値）ごと飛ばす。
    i = 0
    while i < len(words):
        if ASSIGNMENT_RE.match(words[i]):
            i += 1
        elif words[i] in WRAPPERS:
            wrapper = words[i]
            i += 1
            while i < len(words) and words[i].startswith("-"):
                i += 2 if words[i] in WRAPPERS[wrapper] else 1
            i += wrapper == "timeout"  # 秒数
        else:
            break
    return words[i:]


def git_invocation(words):
    # `git [全体オプション] <サブコマンド> ...` を (サブコマンド, 残りの引数,
    # -C の列, -C 以外の全体オプションがあるか) に分ける。git でなければ None。
    if not words or words[0] != "git":
        return None
    dirs, other = [], False
    i = 1
    while i < len(words) and words[i].startswith("-"):
        if words[i] == "-C" and i + 1 < len(words):
            dirs.append(words[i + 1])
            i += 2
            continue
        other = True
        i += 2 if words[i] in GIT_VALUE_TAKING else 1
    if i >= len(words):
        return None
    return words[i], words[i + 1 :], dirs, other


def repo_arg_of(tok, nxt):
    # トークンが `--repo` 指定なら (repo_args, 次のトークンも消費するか) を返す。
    # そうでなければ (None, False)。`-Rowner/repo` の密着形も `gh` は受け付ける。
    if tok in REPO_FLAGS:
        return ([tok, nxt], True) if nxt is not None else (None, False)
    if tok.startswith("--repo=") or (tok.startswith("-R") and len(tok) > 2):
        return [tok], False
    return None, False


def find_pr_merge(words):
    # 単純コマンドが `gh ... pr merge` なら (repo_args, target) を返す。
    # コマンド位置の `gh` だけを見る（`echo gh pr merge 95` は実行されない）。
    words = program_words(words)
    if not words or words[0] != "gh":
        return None
    repo_args = []
    j = 1
    while j < len(words) and words[j] != "pr":
        found, consumed = repo_arg_of(words[j], words[j + 1] if j + 1 < len(words) else None)
        if found is not None:
            repo_args = found
            j += 2 if consumed else 1
            continue
        if not words[j].startswith("-"):
            return None  # `pr` 以外のサブコマンド（gh issue ... 等）
        j += 1
    if words[j : j + 2] != ["pr", "merge"]:
        return None
    rest_repo_args, target = scan_merge_args(words[j + 2 :])
    return (rest_repo_args or repo_args), target


def scan_merge_args(rest):
    # `gh pr merge` の後ろから、`--repo` 指定とマージ対象（PR 番号 / URL /
    # ブランチ名）を取り出す。`--repo` は inherited flag なのでここにも書ける。
    # 対象が省略されていれば None（`gh pr view` 側も省略時は現在のブランチの
    # PR を引く）。
    repo_args = []
    target = None
    skip = False
    for idx, tok in enumerate(rest):
        if skip:
            skip = False
            continue
        found, consumed = repo_arg_of(
            tok, rest[idx + 1] if idx + 1 < len(rest) else None
        )
        if found is not None:
            repo_args = found
            skip = consumed
            continue
        if tok.startswith("--"):
            skip = tok in MERGE_VALUE_TAKING
            continue
        if tok.startswith("-"):
            # まとめた短いオプション。値を取る文字が末尾なら次の語、途中なら残りが値。
            for pos, letter in enumerate(tok[1:], 1):
                if letter not in MERGE_VALUE_LETTERS:
                    continue
                value = tok[pos + 1 :]
                skip = not value
                if skip and idx + 1 < len(rest):
                    value = rest[idx + 1]
                if letter == "R" and value:
                    repo_args = ["-R", value]
                break
            continue
        if target is None:
            target = tok
    return repo_args, target


def resolve_base(repo_args, target, cwd, timeout):
    # (base, PR の URL) を返す。base を解決できなければ (None, None)。URL は
    # 宣言の読み取りに使う対象リポ（owner/name）の唯一の取得元（ADR
    # DOC-2611261545 §2.5）。`-R` や URL 指定の PR でも対象 PR 自身のリポを指す。
    cmd = ["gh"] + repo_args + ["pr", "view"]
    if target is not None:
        cmd.append(target)
    cmd += ["--json", "baseRefName,url", "-q", ".baseRefName, .url"]
    try:
        proc = subprocess.run(
            cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout
        )
    except Exception:
        return None, None
    if proc.returncode != 0:
        return None, None
    lines = proc.stdout.split("\n")
    base = lines[0].strip()
    url = lines[1].strip() if len(lines) > 1 else None
    return (base or None), (url or None)


def has_declaration(url, base, cwd):
    # リモートの base 上の .claude/pr-review.yml に宣言があるか。PR の head や
    # 作業ツリーの版は見ない（宣言を足した PR 自身が自分を許可できないように）。
    # 確認できない（URL 不明・gh の失敗・タイムアウト・404）はすべて False。
    match = PR_URL_RE.match(url or "")
    if match is None:
        return False
    host, owner, name = match.groups()
    path = (
        f"repos/{owner}/{name}/contents/.claude/pr-review.yml"
        f"?ref={urllib.parse.quote(base, safe='')}"
    )
    cmd = [
        "gh", "api", "--hostname", host,
        "-H", "Accept: application/vnd.github.raw", path,
    ]
    try:
        proc = subprocess.run(
            cmd, cwd=cwd, capture_output=True, text=True,
            timeout=GH_TIMEOUT_DECLARATION,
        )
    except Exception:
        return False
    if proc.returncode != 0:
        return False
    return any(
        DECLARATION_RE.match(line.rstrip("\r")) for line in proc.stdout.split("\n")
    )


def parse_push(args):
    # `git push` の引数を (remote, refspec のリスト, 長いオプションと短い
    # オプションの集合) にする。
    flags, positional = set(), []
    repo = None
    i = 0
    while i < len(args):
        arg = args[i]
        i += 1
        if arg == "--":
            positional += args[i:]
            break
        if arg.startswith("--"):
            name, eq, value = arg.partition("=")
            flags.add(name)
            if name in PUSH_VALUE_TAKING and not eq:
                value = args[i] if i < len(args) else ""
                i += 1
            if name == "--repo":
                repo = value
        elif arg.startswith("-") and len(arg) > 1:
            for pos, letter in enumerate(arg[1:], 1):
                flags.add("-" + letter)
                if letter == "o":  # 値は密着した残りか、次の引数
                    i += 1 if pos == len(arg) - 1 else 0
                    break
        else:
            positional.append(arg)
    remote = positional[0] if positional else repo
    return remote, positional[1:], flags


def git_query(cwd, *args):
    try:
        proc = subprocess.run(
            ["git"] + list(args), cwd=cwd, capture_output=True, text=True,
            timeout=GIT_TIMEOUT,
        )
    except Exception:
        return None
    return proc.stdout.strip() if proc.returncode == 0 else None


def current_branch(cwd):
    return git_query(cwd, "symbolic-ref", "--quiet", "--short", "HEAD")


def default_push_branch(cwd):
    # refspec 無しの push が書き換えるリモート側のブランチ名。分からなければ None。
    ref = git_query(cwd, "rev-parse", "--symbolic-full-name", "@{push}")
    if not ref or not ref.startswith("refs/remotes/"):
        return None
    return ref[len("refs/remotes/") :].partition("/")[2] or None


def protected_destination(args, cwd):
    # この `git push` が保護ブランチを書き換える（消す）と確定できれば、その
    # ブランチ名を返す。cwd が None なら、今のブランチに頼る判定をしない。
    remote, refspecs, flags = parse_push(args)
    if flags & {"--dry-run", "-n", "--all", "--mirror", "--branches"}:
        return None
    if not refspecs:
        if cwd is None or "--tags" in flags or (remote and "$" in remote):
            return None
        branch = default_push_branch(cwd)
        return branch if branch in PROTECTED else None
    delete = bool(flags & {"--delete", "-d"})
    skip = False
    for refspec in refspecs:
        if skip:
            skip = False
            continue
        if refspec == "tag":
            skip = True
            continue
        source, colon, destination = refspec.lstrip("+").rpartition(":")
        if not colon and destination in ("HEAD", "@") and not delete:
            destination = current_branch(cwd) if cwd is not None else None
        if not destination or "$" in destination or "`" in destination:
            continue
        for prefix in ("refs/heads/", "heads/"):
            if destination.startswith(prefix):
                destination = destination[len(prefix) :]
                break
        if destination in PROTECTED:
            return destination
    return None


def find_protected_push(segments, scopes, cwd):
    # 手前に `cd` や `git checkout` があると、実行時の場所やブランチが分からない
    # ので、それより後ろでは今のブランチに頼る判定をしない。コマンド置換は
    # サブシェルなので、中の `cd` はその置換の中だけに効く。`git checkout` は
    # 中で実行してもリポのブランチが変わるので、全体に効く。
    moved = set()
    for scope, words in zip(scopes, segments):
        words = program_words(words)
        git = git_invocation(words)
        if git is None:
            if words[:1] in (["cd"], ["pushd"], ["popd"]) or words[:3] == ["gh", "pr", "checkout"]:
                moved.add(() if words[0] == "gh" else scope)
            continue
        subcommand, args, dirs, other = git
        if subcommand in ("checkout", "switch"):
            moved.add(())
        if subcommand != "push":
            continue
        push_cwd = None
        elsewhere = any(scope[:depth] in moved for depth in range(len(scope) + 1))
        if cwd is not None and not elsewhere and not other and not any("$" in d for d in dirs):
            push_cwd = os.path.join(cwd, *[os.path.expanduser(d) for d in dirs])
        branch = protected_destination(args, push_cwd)
        if branch is not None:
            return branch
    return None


def is_merge_routine(words):
    # 傘のマージの手順で使う形か（`gh pr merge` 自体は呼び出し側が数える）。
    # ここに無いコマンドが1つでもあれば allow を返さない。
    if words[0] in DISPLAY_COMMANDS:
        return True
    if words[:2] == ["gh", "pr"]:
        return words[2:3] in (["view"], ["list"], ["checks"])
    git = git_invocation(words)
    if git is None:
        return False
    subcommand, args, _, other = git
    # `--output` はファイルを書き、`--upload-pack` は任意のコマンドを実行する。
    if other or any(a.startswith(("--outp", "--upl")) for a in args):
        return False
    if subcommand == "merge":
        return "--ff-only" in args and "--no-ff" not in args
    return subcommand in ("fetch", "log", "status", "diff")


def judge_merge(repo_args, target, cwd, timeout):
    # (判定, base) を返す。判定は "deny" / "allow" / None（base を解決できない。
    # ask には倒さない）。
    base, url = resolve_base(repo_args, target, cwd, timeout)
    if base is None:
        return None, None
    if base in PROTECTED and not has_declaration(url, base, cwd):
        return "deny", base
    return "allow", base


def main():
    # ペイロードは stdin ではなくコマンドライン引数で受け取る: `python3 - <json>`
    # のヒアドキュメント方式では stdin がスクリプト本体に占有されるため。
    if len(sys.argv) < 2:
        say_nothing()
    try:
        payload = json.loads(sys.argv[1])
    except Exception:
        say_nothing()

    # Claude Code は "Bash"、Grok は "run_terminal_command" を渡す（Grok は
    # ~/.claude/settings.json のフックをそのまま実行する。ADR DOC-2612040101）。
    if payload.get("tool_name") not in ("Bash", "run_terminal_command"):
        say_nothing()

    command = (payload.get("tool_input") or {}).get("command")
    if not isinstance(command, str) or not command.strip():
        say_nothing()

    segments, scopes, clean = parse_command(command)
    cwd = payload.get("cwd") or None
    # 1つのコマンドに複数の対象がありうるので、全部見てから強いほう
    # （deny > ask > allow）を返す。
    grok = payload.get("tool_name") == "run_terminal_command"
    branch = find_protected_push(segments, scopes, cwd)
    push_reason = (
        f"git-guard: この push の宛先は '{branch}' です。"
        "main / master への push は人間が行います（AGENTS.md 最重要ルール）"
    )
    # Grok はフックの ask を確認にしないまま実行しうるので、deny にする。
    if branch is not None and grok:
        emit("deny", push_reason)

    merges = [m for m in (find_pr_merge(words) for words in segments) if m is not None]
    started = time.monotonic()
    allowed = 0
    for repo_args, target in merges:
        remaining = GH_BUDGET - (time.monotonic() - started)
        if remaining <= 0:
            break
        verdict, base = judge_merge(repo_args, target, cwd, min(GH_TIMEOUT, remaining))
        if verdict == "deny":
            emit(
                "deny",
                f"git-guard: この PR の base は '{base}' です。"
                "保護ブランチへのマージは人間が行います（AGENTS.md 最重要ルール）",
            )
        allowed += verdict == "allow"

    if branch is not None:
        emit("ask", push_reason)
    # allow はコマンド全体に効き、auto mode の分類器も飛ばす。傘のマージの手順の
    # 形に収まるときだけ返し、それ以外は既存の permissions と分類器に委ねる。
    # `GH_REPO=... gh pr merge` のような前置きは、base を調べた先と実際の
    # マージ先が食い違いうるので、`gh` で始まらないマージは allow にしない。
    if (
        clean
        and len(merges) == allowed == 1
        and all(
            w[0] == "gh" if find_pr_merge(w) is not None else is_merge_routine(w)
            for w in segments
        )
    ):
        emit("allow")
    say_nothing()


main()
PYEOF
