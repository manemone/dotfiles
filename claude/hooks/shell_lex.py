# claude/hooks/shell_lex.py — git-guard.sh と secret-guard.sh が共有する字句解析。
#
# コマンドの文字列を、実行される単位の語とリダイレクトに分ける。読むのは日常的に
# 書く形までで、珍しい形の見落としは残余リスク（ADR DOC-2612140118 §2.4・§4）。

import itertools
import re
import shlex

# ヒアドキュメントの開始（`<<EOF` / `<<'EOF'` / `<<-"EOF"`）。
HEREDOC_RE = re.compile(
    r"""<<(?P<dash>-?)[ \t]*(?P<word>'[^'\n]*'|"[^"\n]*"|[^\s;&|()<>'"]+)"""
)
REDIRECT_RE = re.compile(r"&>>?|>>|>&|>\||<&|<>|<|>")
FD_RE = re.compile(r"(?<![^ \t\n;&|()])[0-9]+\Z")
# scan() がリダイレクトの位置に置く語の1文字目（コマンドに現れない制御文字）。
MARK = "\x01"

# 後ろのコマンドをそのまま実行する語と、値を別の語で取るそのオプション。
WRAPPERS = {
    "command": set(),
    "env": {"-u", "--unset", "-C", "--chdir"},
    "nohup": set(),
    "time": set(),
    "timeout": {"-k", "--kill-after", "-s", "--signal"},
}

ASSIGNMENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*\+?=")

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
            redirect("H")
            i += 3
            continue
        elif top != "a" and command.startswith("<<", i) and heredoc_at(command, i):
            match = heredoc_at(command, i)
            word = match.group("word")
            delimiter = word.strip("'\"").replace("\\", "")
            pending.append((delimiter, match.group("dash") == "-"))
            redirect("H")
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
    # (リダイレクトを除いた語, [(種類, 相手)]) を返す。種類は `R`（`<`）・`W`（`>`）・
    # `D`（`>&`）・`H`（ヒアドキュメントと here-string。相手はファイル名でない）。
    # リダイレクトは scan() が置いた目印の語で見分ける（引用符の中の `<` `>` は
    # ただの引数）。
    words, redirects = [], []
    i = 0
    while i < len(segment):
        token = segment[i]
        if token.startswith(MARK):
            target = segment[i + 1] if i + 1 < len(segment) else ""
            redirects.append((token[1:], target))
            i += 2
            continue
        words.append(token)
        i += 1
    return words, redirects


def writes_file(redirects):
    return any(
        target != "/dev/null"
        and (kind == "W" or (kind == "D" and target not in ("1", "2", "-")))
        for kind, target in redirects
    )


def simple_commands(command):
    # ([(どのコマンド置換の中か, 語, リダイレクト)], 全体を字句解析できたか) を返す。
    commands, complete = [], True
    for scope, line in scan(command):
        tokens = lex(line)
        if tokens is None:
            complete = False
            continue
        segment = []
        for token in tokens + [";"]:
            if not is_separator(token):
                segment.append(token)
                continue
            words, redirects = split_redirects(segment)
            if words or redirects:
                commands.append((scope, words, redirects))
            segment = []
    return commands, complete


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
