#!/usr/bin/env python3
"""`.claude/pr-review.yml` の宣言を読む。SKILL.md Phase 0.5「既定ブランチへのマージの宣言」「CI の扱いの解決」と、
言語の自動検出。

使い方:
  pr_review_config.py declared <PR番号> [-R <owner/name>]
      PR の base ブランチの**リモート上の版**から宣言を読む（作業ツリーや PR の head からは読まない。
      同じ PR の中で宣言を足して自分でマージできてしまうため）。
  pr_review_config.py declared --file <パス>
      手元のファイルから読む。`ci_gate` / `child_pr_ci` は今までどおり手元の設定ファイルの値を使うので、
      これで読む。**`default_branch_merge` は手元の版を根拠にしない**（上の base の版だけが根拠）
  pr_review_config.py declared --stdin
      ファイルの本文を標準入力から読む（テスト用）
  pr_review_config.py lang
      カレントディレクトリの構成から言語を1語出す（ruby / python / javascript / go / rust / unknown）

`declared` の標準出力は JSON 1つ:
  default_branch_merge  先頭の階層（インデント無し）に `default_branch_merge: auto` と書かれているときだけ true。
                        キーが無い・値が auto 以外・ファイルが無い・読めない・同じキーが複数ある・形が違う、はすべて false
                        （マージの側へ倒れない）。値は `auto` か `"auto"`（引用符付き。後ろに空白と # のコメントがあってもよい）
  ci_gate               `after_approval` か null（先頭の階層の `ci_gate` の値。それ以外の値は null）
  child_pr_ci           `narrowed` か null（同、`child_pr_ci`）
  fetched               true = ファイルを読めた。false = 404（ファイルが無い）または取得に失敗した。
                        どちらも宣言なしとして扱う（設計と理由は ADR DOC-2611261545）
base が既定ブランチかどうか・司令官のペインが渡されているか、は本文が決める（この出力は宣言の有無だけを答える）。
"""

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.parse

CONFIG_PATH = ".claude/pr-review.yml"


def has_unsupported_syntax(text):
    """行ごとの読み方では正しく読めない形を含むか。含むなら宣言なしに倒す（呼び出し側は全部「なし」として扱う）。

    - 引用符付きの文字列が、始まった行で閉じない（複数行の文字列）。その中の行は先頭の階層に見えてもキーではない。
      行頭のキーが引用符付き・値の前に `!!str` などのタグがある・入れ子の値の中、のどこで始まっても同じに扱う
    - 先頭の階層が `{` / `[` で始まる（ファイル全体が複数行の flow 形式。col 0 の行も中身になりうる）
    引用符は、行頭・空白・`[`・`{`・`,`・`:` の直後に現れたときだけ文字列の始まりとみなす（`it's` の `'` は始まりでない）。
    ` #` 以降のコメントは見ない。ブロックの文字列（`|` `>`）の中の引用符も数えるので、まれに宣言なしへ過剰に倒れる（安全側）。
    """
    for line in (text or "").splitlines():
        if line[:1] in ("{", "["):
            return True
        quote = None
        i = 0
        while i < len(line):
            ch = line[i]
            if quote is None:
                if ch == "#" and (i == 0 or line[i - 1] in " \t"):
                    break
                if ch in "\"'" and (i == 0 or line[i - 1] in " \t[{,:"):
                    quote = ch
            elif quote == '"':
                if ch == "\\":
                    i += 1
                elif ch == '"':
                    quote = None
            elif ch == "'":
                if line[i + 1 : i + 2] == "'":
                    i += 1
                else:
                    quote = None
            i += 1
        if quote is not None:
            return True
    return False


def top_level_values(text):
    """先頭の階層（インデント無し）の `key: value` を {key: [value, ...]} で返す。値の後ろの # コメントは落とす。

    行ごとの読み方で読めない形（`has_unsupported_syntax`）を含むときは None を返す。
    """
    if has_unsupported_syntax(text):
        return None
    out = {}
    for line in (text or "").splitlines():
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*):(?:[ \t]+(.*))?$", line.rstrip())
        if not m:
            continue
        value = re.sub(r"[ \t]+#.*$", "", m.group(2) or "").strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]  # SKILL.md の設定の例は "auto" と引用符付きで書く
        out.setdefault(m.group(1), []).append(value)
    return out


def single(values, key, accepted):
    """キーがちょうど1回出て、値が accepted のどれかのときだけその値。それ以外は None。"""
    found = values.get(key, [])
    if len(found) == 1 and found[0] in accepted:
        return found[0]
    return None


def parse_declaration(text, fetched=True):
    values = top_level_values(text)
    if values is None:
        values = {}
    return {
        "default_branch_merge": single(values, "default_branch_merge", ("auto",)) == "auto",
        "ci_gate": single(values, "ci_gate", ("after_approval",)),
        "child_pr_ci": single(values, "child_pr_ci", ("narrowed",)),
        "fetched": bool(fetched),
    }


# 言語ごとの既定の (lint, test)。検出の順序は DETECT_ORDER（先に当たった1つだけを使う）。
# umbrella-orchestrator の verify_cmds.py もこの表を使う（ADR DOC-2612181735 §2.1）
DETECT_ORDER = [
    ("ruby", ("Gemfile",), "bundle exec rubocop", "bundle exec rspec"),
    ("python", ("pyproject.toml", "setup.py", "setup.cfg"), "ruff check", "python -m pytest"),
    ("javascript", ("package.json",), "npx eslint .", "npx jest"),
    ("go", ("go.mod",), "go vet ./...", "go test ./..."),
    ("rust", ("Cargo.toml",), "cargo clippy --all-targets", "cargo test"),
]


def detect(cwd="."):
    """検出した (言語, lint, test)。当たらなければ None。"""
    for lang, files, lint, test in DETECT_ORDER:
        if any(os.path.isfile(os.path.join(cwd, n)) for n in files):
            return lang, lint, test
    return None


def detect_language(cwd="."):
    found = detect(cwd)
    return found[0] if found else "unknown"


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def read_from_base(pr, repo):
    """PR のあるリポの base ブランチの版を読む。読めなければ None（宣言なし）。"""
    view = run(["gh", "pr", "view", str(pr)] + (["-R", repo] if repo else []) + ["--json", "baseRefName,url"])
    if view.returncode != 0:
        return None
    info = json.loads(view.stdout)
    # url は https://<host>/<owner>/<name>/pull/<番号>。cwd のリポではなく PR のあるリポを読む
    m = re.match(r"^https?://[^/]+/([^/]+)/([^/]+)/pull/\d+", info["url"])
    if not m:
        return None
    ref = urllib.parse.quote(info["baseRefName"], safe="")
    out = run(
        [
            "gh",
            "api",
            "-H",
            "Accept: application/vnd.github.raw",
            f"repos/{m.group(1)}/{m.group(2)}/contents/{CONFIG_PATH}?ref={ref}",
        ]
    )
    return out.stdout if out.returncode == 0 else None


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    d = sub.add_parser("declared")
    d.add_argument("pr", nargs="?")
    d.add_argument("-R", dest="repo")
    d.add_argument("--stdin", action="store_true")
    d.add_argument("--file")
    sub.add_parser("lang")
    a = ap.parse_args(argv)
    if a.cmd == "lang":
        print(detect_language())
        return
    if a.stdin:
        result = parse_declaration(sys.stdin.read())
    elif a.file:
        try:
            with open(a.file, encoding="utf-8") as fh:
                result = parse_declaration(fh.read())
        except OSError:
            result = parse_declaration("", fetched=False)
    elif a.pr:
        text = read_from_base(a.pr, a.repo)
        result = parse_declaration(text, fetched=text is not None)
    else:
        ap.error("PR 番号か --file か --stdin が要る")
    json.dump(result, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
