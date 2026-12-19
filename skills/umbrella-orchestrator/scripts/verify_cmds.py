#!/usr/bin/env python3
"""マージ済み孫の検証に使う lint / test のコマンドを決めて出す。SKILL.md §3.3 手順2。
pr-review-loop Phase 0.5 と同じ方式（`.claude/pr-review.yml` が最優先、無ければ言語の自動検出）。

使い方: verify_cmds.py [<リポのルート>]（省略時はカレントディレクトリ）

コマンドを実行はしない。`lint<TAB><コマンド>` / `test<TAB><コマンド>` と出す（`bin/doc-id` か `tools/doc-id/doc-id` があれば、
`doc-id<TAB><そのパス> verify` も出す。探す順は `bin/doc-id`、`tools/doc-id/doc-id`）。コマンドは、次の `lint<TAB>` `test<TAB>` `doc-id<TAB>` で始まる行の
直前までの全部。`|` の複数行の値は、改行を変えずそのまま出す（`;` などに置き換えるとシェルの意味が変わる。
先頭が `#` の行や行末の `&&` が壊れる）。何も出なければ検証をスキップする（失敗扱いにしない）。pr-review.yml が `lint_cmd: null` / `test_cmd: null` なら、その種類はスキップ。
"""

import importlib.util
import os
import re
import sys



def _load_detect():
    """言語の自動検出と既定コマンドの表は pr-review-loop の `pr_review_config.py` が正典（ADR DOC-2612181735 §2.1）。
    兄弟のスキルのディレクトリから読む（2つのスキルは同じ親の下に配られる）。"""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "pr-review-loop", "scripts", "pr_review_config.py")
    spec = importlib.util.spec_from_file_location("pr_review_config", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.detect


def _indent(line):
    return len(line) - len(line.lstrip(" "))


def _quoted(text):
    """引用符で始まる値。閉じ引用符までを値にし、その後ろの `# コメント` は捨てる。閉じていなければ None。"""
    q = text[0]
    i, out = 1, []
    while i < len(text):
        c = text[i]
        if q == "'" and c == "'":
            if text[i + 1 : i + 2] == "'":  # '' は引用符1つ
                out.append("'")
                i += 2
                continue
            break
        if q == '"' and c == "\\" and i + 1 < len(text):
            esc = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "/": "/"}
            out.append(esc.get(text[i + 1], "\\" + text[i + 1]))
            i += 2
            continue
        if q == '"' and c == '"':
            break
        out.append(c)
        i += 1
    else:
        return None
    rest = text[i + 1 :].strip()
    return "".join(out) if not rest or rest.startswith("#") else None


def _block(header, body):
    """`>` / `|`（`-` `+` 付きも）の値。`>` は行を空白で、`|` は改行でつなぐ。"""
    lines = []
    ind = None
    for ln in body:
        if ln.strip() and ind is None:
            ind = _indent(ln)
        lines.append(ln[ind:] if ind is not None and ln.strip() else "")
    while lines and not lines[-1]:
        lines.pop()
    sep = " " if header[0] == ">" else "\n"
    return sep.join(lines)


def _value(first, body):
    """キーの後ろの値。first は `key:` の後ろの同じ行の文字列、body はその後ろの続きの行。"""
    first = first.strip()
    if re.match(r"^[>|][+-]?\d?(\s+#.*)?$", first):
        return _block(first, body)
    if first[:1] in ("'", '"'):
        got = _quoted(first)
        if got is not None:
            return got
    parts = [re.sub(r"(^|\s)#.*$", "", first).strip()]
    parts += [re.sub(r"(^|\s)#.*$", "", ln).strip() for ln in body]  # 次行以降の字下げした続き
    return " ".join(p for p in parts if p)


def read_config(root):
    """pr-review.yml の先頭の階層の lint_cmd / test_cmd。未指定は欠落、null は None。

    PyYAML は使わない（標準ライブラリだけ）。読めるのは、ふつうに書かれる形: 同じ行の値（引用符・
    行末コメント付きも）、`>` `|` の複数行、字下げした続きの行。
    """
    path = os.path.join(root, ".claude", "pr-review.yml")
    found = {}
    if not os.path.isfile(path):
        return found
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    for n, line in enumerate(lines):
        m = re.match(r"(lint_cmd|test_cmd)\s*:(?:\s+(.*))?$", line)
        if not m:
            continue
        body = []
        for nxt in lines[n + 1 :]:
            if nxt.strip() and _indent(nxt) == 0:
                break
            body.append(nxt)
        value = _value(m.group(2) or "", body)
        found[m.group(1)] = None if value in ("", "null", "~") else value
    return found


def resolve(root):
    cfg = read_config(root)
    lint = test = None
    found = _load_detect()(root)
    if found:
        _, lint, test = found
    if "lint_cmd" in cfg:
        lint = cfg["lint_cmd"]
    if "test_cmd" in cfg:
        test = cfg["test_cmd"]
    out = []
    if lint:
        out.append(("lint", lint))
    if test:
        out.append(("test", test))
    for rel in ("bin/doc-id", "tools/doc-id/doc-id"):  # 先に見つかった1つだけ
        if os.path.exists(os.path.join(root, rel)):
            out.append(("doc-id", f"{rel} verify"))
            break
    return out


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    for kind, cmd in resolve(root):
        print(f"{kind}\t{cmd}")  # 複数行の値は改行のまま（シェルの意味を変えない）


if __name__ == "__main__":
    main()
