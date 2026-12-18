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


QUOTED = re.compile(r"""^(?:"(?:[^"\\]|\\.)*"|'(?:[^']|'')*')(?:[ \t]+#.*)?$""")


def top_level_values(text):
    """先頭の階層（インデント無し）の `key: value` を {key: [value, ...]} で返す。値の後ろの # コメントは落とす。

    値が引用符で始まるのに同じ行で閉じない（複数行の文字列）ときは None を返す。複数行の文字列の中の行は
    先頭の階層に見えてもキーではないが、この読み方は行ごとなので見分けられない。宣言なし（呼び出し側は全部
    「なし」として扱う）に倒す。
    """
    out = {}
    for line in (text or "").splitlines():
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*):(?:[ \t]+(.*))?$", line.rstrip())
        if not m:
            continue
        raw = (m.group(2) or "").strip()
        if raw[:1] in ("\"", "'"):
            if not QUOTED.match(raw):
                return None
            value = raw[1 : raw.rindex(raw[0])]
        else:
            value = re.sub(r"[ \t]+#.*$", "", raw).strip()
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


def detect_language(cwd="."):
    def has(*names):
        return any(os.path.isfile(os.path.join(cwd, n)) for n in names)

    if has("Gemfile"):
        return "ruby"
    if has("pyproject.toml", "setup.py", "setup.cfg"):
        return "python"
    if has("package.json"):
        return "javascript"
    if has("go.mod"):
        return "go"
    if has("Cargo.toml"):
        return "rust"
    return "unknown"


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
