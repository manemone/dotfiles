#!/bin/sh
#
# claude/hooks/git-guard.sh — PreToolUse フック。
#
# 担保するのは、`gh pr merge` のマージ先（base）が保護ブランチ（main / master）
# のときの次の1点:
#
#   リモートの base 上の `.claude/pr-review.yml` に `default_branch_merge: auto`
#   の宣言が無ければ deny（宣言があれば allow）。宣言が確認できなくても deny。
#
# 承認・CI・「待て」の確認はフックに持ち込まない（スキル側の責務。ADR
# DOC-2611261545 §3.3）。
#
# それ以外は何も言わない（既存の `permissions` に委ねる）。**判定できない入力も
# 何も言わない。** 「判定できなければ ask に倒す」という初版（PR #94）の設計思想は
# 破棄した。シェルコマンドの大半は静的解析できないため、その方針は事実上
# 「大半を ask にする」と同義であり、`cd <repo> && git status` のような読み取り
# 専用コマンドまで承認ダイアログを出して無人ペインを止めていた。
#
# なぜ `gh pr merge` だけがフックの仕事なのか: 不可逆なのは「リモートを書き換える
# 操作」だけであり、そのうち `git push` は対象が**コマンド文字列に現れる**ため
# `claude/settings.json` の `permissions.ask` グロブ（`Bash(git push * main*)` /
# `Bash(git push * master*)` ほか）で表現できる。base が PR 側の属性であり
# コマンド文字列に現れない `gh pr merge` だけが、グロブで表現できずフックを要する。
# ローカルの `git merge` は push しなければ巻き戻せるため対象外。
#
# 設計の根拠・却下案・受け入れた残余リスクは
# docs/adr/DOC-2609121719_git-operation-permission-policy.md と、保護ブランチ向きに
# 宣言（opt-in）を足した docs/adr/DOC-2611261545_default-branch-merge-opt-in.md を参照。

# 保護ブランチの定義はここ1箇所のみ。
GIT_GUARD_PROTECTED_BRANCHES="main master"

INPUT="$(cat)"

# 速い経路: `gh` `pr` `merge` の字面が揃わない入力は JSON パースすら行わず抜ける。
# このフックは全 Bash 呼び出しで走るため、対象外のコマンドを安く捨てる。
case "$INPUT" in
  *"gh"*"pr"*"merge"*) ;;
  *) exit 0 ;;
esac

# python3 が無ければ何も言わない（ask に倒さない）。フックが唯一の担保である
# のは事実だが、判定できないことを理由に人間を呼ぶのは上記のとおり破棄した方針。
command -v python3 >/dev/null 2>&1 || exit 0

GIT_GUARD_PROTECTED_BRANCHES="$GIT_GUARD_PROTECTED_BRANCHES" python3 - "$INPUT" <<'PYEOF'
import json
import os
import re
import shlex
import subprocess
import sys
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
    "--author-email",
}

# 対象リポジトリを cwd から動かすオプション。base の解決を cwd 任せにすると
# 別リポジトリのブランチで判定してしまうため、`gh pr view` 側へ引き継ぐ。
# `--repo` は `gh pr` 配下の inherited flag であり、`gh` の直後だけでなく
# `pr merge` の後ろにも書ける（`gh pr merge 7 -R owner/repo`）。片側しか
# 見ないと、その値をマージ対象と取り違えて cwd 基準で解決してしまう。
REPO_FLAGS = {"-R", "--repo"}

# `gh` をコマンドとして扱ってよい位置。行頭、または直前がこれらのいずれか。
# そうでなければ他コマンドの引数として現れた `gh`（`echo gh pr merge 1` 等）
# であり実行されない。誤って deny すると無人ペインが止まる（deny は
# bypassPermissions でも覆せないぶん ask より強く止まる）。
COMMAND_POSITION_PREV = {"&&", "||", ";", ";;", "|", "|&", "(", ")", "{", "}", "do", "then", "else", "!"}

# ヒアドキュメントの開始を表すトークン（`<<EOF` / `<<'EOF'` / `<<-"EOF"`）。
# 本文は実行されないため丸ごと落とす。落とさないと、本文の行頭に来た
# `gh pr merge <実PR番号>` を実コマンドと誤認して deny する（ただのファイル
# 書き込みが止まる）。`punctuation_chars` 付きの lexer は
# `<<` `<<-` `<<<` をそれぞれ別のトークンにするため、herestring（`<<<`）や
# 引用符の中の `<<`（`echo "cat <<EOF"` は1つの語になる）と取り違えない。
# 生テキストへの正規表現でこれを判定すると、herestring を開始と誤認して
# 以降の行を全部捨て、次の行の `gh pr merge` を素通りさせる。
HEREDOC_TOKENS = ("<<", "<<-")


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


def lex(line, posix):
    # `;` が前の語に密着した形（`cd /tmp; gh pr merge 1`）でも区切りが残るよう、
    # `punctuation_chars` 付きの lexer で `;` / `&&` / `||` / `|` / `<<` などを
    # 独立したトークンにする。クォートは lexer が解釈するため、引用符の中の `;`
    # （`git commit -m "merge 済み; 掃除も"`）では切れない。
    #
    # `shlex.shlex` は `commenters = '#'` が既定で、`shlex.split()` のように
    # 自動で解除されない。有効なままだと URL のフラグメント等、行内の裸の `#`
    # 以降が丸ごと捨てられ、`curl https://x/y#z && gh pr merge 95` の
    # `gh pr merge` を取りこぼす。コメントは tokenize_line() 側で落とす。
    lexer = shlex.shlex(line, posix=posix, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    try:
        return list(lexer)
    except ValueError:
        return None


def tokenize_line(line):
    # 1行をトークン化する。解釈できない行（クォートが閉じていない等）は None。
    tokens = lex(line, True)
    if tokens is None:
        return None
    # 行コメント（語頭が裸の `#`）以降を落とす。**判定は posix=False の
    # トークン列で行う。** posix=True はクォートを剥がすため、`grep -n '#' f`
    # の `#` と末尾コメントの `#` が同じトークンになり、取りこぼし（`gh pr merge`
    # が行ごと消える）と誤検知（ヒアドキュメント開始行が切られて `<<` が消え、
    # 本文が剥がれず deny）の両方に倒れる。posix=False ならクォートが残るので
    # 区別できる。並びが一致しないときは何も落とさない（誤って deny 側へ倒さず、
    # 取りこぼしは「判定できないなら何も言わない」の方針どおり無音にする）。
    quoted = lex(line, False)
    if quoted is not None and len(quoted) == len(tokens):
        for idx, tok in enumerate(quoted):
            if tok.startswith("#"):
                return tokens[:idx]
    return tokens


def heredoc_delimiter(tokens):
    # 行のトークン列がヒアドキュメントを開始していれば (終端語, `<<-` か) を返す。
    # `<<-'EOF'` は `-` が語頭に残って `-EOF` になるため、そこで判別する。
    for idx, tok in enumerate(tokens):
        if tok in HEREDOC_TOKENS and idx + 1 < len(tokens):
            delimiter = tokens[idx + 1]
            if tok == "<<-" or delimiter.startswith("-"):
                return delimiter.lstrip("-"), True
            return delimiter, False
    return None, False


def command_lines(command):
    # コマンドを行ごとのトークン列にして返す。**行を1単位にするのは、shlex が
    # 改行を単なる空白として捨ててしまい、`cd /tmp` 改行 `gh pr merge 1` の
    # 2 行目がコマンド位置だと分からなくなるため。**
    #
    # ヒアドキュメントの本文と終端行は落とす（開始行自体は残す）。落とさないと
    # 本文の行頭に来た `gh pr merge <実PR番号>` を実コマンドと誤認して deny し、
    # ただのファイル書き込みが止まる。
    raw = command.split("\n")
    result = []
    i = 0
    while i < len(raw):
        tokens = tokenize_line(raw[i])
        i += 1
        if tokens is None:
            continue
        result.append(tokens)
        delimiter, dash = heredoc_delimiter(tokens)
        if delimiter is None:
            continue
        # `<<-` のときだけ先頭の空白を剥がして比較する。区別せずに strip() すると、
        # 本文中のインデントされた終端語（ヒアドキュメントの例を含む文章など）で
        # 早々に終端と誤判定し、以降の本文が素のコマンド扱いになる。
        while i < len(raw) and (
            raw[i].lstrip() != delimiter if dash else raw[i] != delimiter
        ):
            i += 1
        i += 1  # 終端行そのものも落とす（無ければループを抜ける）
    return result


def repo_arg_of(tok, nxt):
    # トークンが `--repo` 指定なら (repo_args, 次のトークンも消費するか) を返す。
    # そうでなければ (None, False)。`-Rowner/repo` の密着形も `gh` は受け付ける。
    if tok in REPO_FLAGS:
        return ([tok, nxt], True) if nxt is not None else (None, False)
    if tok.startswith("--repo=") or (tok.startswith("-R") and len(tok) > 2):
        return [tok], False
    return None, False


def find_pr_merge(tokens):
    # tokens 内の `gh ... pr merge` を探し、(repo_args, target) を返す。
    # 見つからなければ None。`cd <dir> && gh pr merge 1` のように連結されて
    # いても、`gh` 以降のトークン列だけを見るので同じように拾える。
    for i, tok in enumerate(tokens):
        if tok != "gh":
            continue
        if i > 0 and tokens[i - 1] not in COMMAND_POSITION_PREV:
            # 実行されない `gh`（`echo gh pr merge 95` の引数など）。拾うと
            # 無関係なコマンドが deny される。
            continue
        repo_args = []
        j = i + 1
        while j < len(tokens) and tokens[j] != "pr":
            tok_j = tokens[j]
            found, consumed = repo_arg_of(
                tok_j, tokens[j + 1] if j + 1 < len(tokens) else None
            )
            if found is not None:
                repo_args = found
                j += 2 if consumed else 1
                continue
            if not tok_j.startswith("-"):
                # `pr` 以外のサブコマンドだった（gh issue ... 等）。
                break
            j += 1
        if j >= len(tokens) or tokens[j] != "pr":
            continue
        if j + 1 >= len(tokens) or tokens[j + 1] != "merge":
            continue
        rest_repo_args, target = scan_merge_args(tokens[j + 2 :])
        return (rest_repo_args or repo_args), target
    return None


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
        if tok.startswith("-"):
            if tok in MERGE_VALUE_TAKING:
                skip = True
            continue
        if target is None:
            target = tok
    return repo_args, target


def resolve_base(repo_args, target, cwd):
    # (base, PR の URL) を返す。base を解決できなければ (None, None)。URL は
    # 宣言の読み取りに使う対象リポ（owner/name）の唯一の取得元（ADR
    # DOC-2611261545 §2.5）。`-R` や URL 指定の PR でも対象 PR 自身のリポを指す。
    cmd = ["gh"] + repo_args + ["pr", "view"]
    if target is not None:
        cmd.append(target)
    cmd += ["--json", "baseRefName,url", "-q", ".baseRefName, .url"]
    try:
        proc = subprocess.run(
            cmd, cwd=cwd, capture_output=True, text=True, timeout=GH_TIMEOUT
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

    found = None
    for tokens in command_lines(command):
        found = find_pr_merge(tokens)
        if found is not None:
            break
    if found is None:
        say_nothing()

    repo_args, target = found
    cwd = payload.get("cwd") or None
    base, url = resolve_base(repo_args, target, cwd)
    if base is None:
        # base を解決できない（gh の実行失敗・PR 不明）。ask には倒さない。
        say_nothing()

    if base in PROTECTED:
        if has_declaration(url, base, cwd):
            emit("allow")
        emit(
            "deny",
            f"git-guard: この PR の base は '{base}' です。"
            "保護ブランチへのマージは人間が行います（AGENTS.md 最重要ルール）",
        )
    # base が保護ブランチでないと確定した場合だけ allow を返す。孫→傘のマージを
    # 確実に無音で通すための積極的な allow であり、判定不能時の allow ではない。
    emit("allow")


main()
PYEOF
