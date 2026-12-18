#!/usr/bin/env python3
"""マージ済み孫の検証に使う lint / test のコマンドを決めて出す。SKILL.md §3.3 手順2。
pr-review-loop Phase 0.5 と同じ方式（`.claude/pr-review.yml` が最優先、無ければ言語の自動検出）。

使い方: verify_cmds.py [<リポのルート>]（省略時はカレントディレクトリ）

コマンドを実行はしない。1行1コマンドで `lint<TAB><コマンド>` / `test<TAB><コマンド>` と出す
（`bin/doc-id` があれば `doc-id<TAB>bin/doc-id verify` も出す）。何も出なければ検証をスキップする
（失敗扱いにしない）。pr-review.yml が `lint_cmd: null` / `test_cmd: null` なら、その種類はスキップ。
"""

import os
import re
import sys

# 先に当たった1つだけを使う（Gemfile があれば他は見ない）
DETECT = [
    (("Gemfile",), "bundle exec rubocop", "bundle exec rspec"),
    (("pyproject.toml", "setup.py", "setup.cfg"), "ruff check", "python -m pytest"),
    (("package.json",), "npx eslint .", "npx jest"),
    (("go.mod",), "go vet ./...", "go test ./..."),
    (("Cargo.toml",), "cargo clippy --all-targets", "cargo test"),
]


def read_config(root):
    """pr-review.yml の lint_cmd / test_cmd。未指定は欠落、null は None。"""
    path = os.path.join(root, ".claude", "pr-review.yml")
    found = {}
    if not os.path.isfile(path):
        return found
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    for line in lines:
        m = re.match(r"\s*(lint_cmd|test_cmd)\s*:\s*(.*?)\s*$", line)
        if not m:
            continue
        value = re.sub(r"\s+#.*$", "", m.group(2)).strip()  # 行末コメント
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        found[m.group(1)] = None if value in ("", "null", "~") else value
    return found


def resolve(root):
    cfg = read_config(root)
    lint = test = None
    for files, lint_cmd, test_cmd in DETECT:
        if any(os.path.exists(os.path.join(root, f)) for f in files):
            lint, test = lint_cmd, test_cmd
            break
    if "lint_cmd" in cfg:
        lint = cfg["lint_cmd"]
    if "test_cmd" in cfg:
        test = cfg["test_cmd"]
    out = []
    if lint:
        out.append(("lint", lint))
    if test:
        out.append(("test", test))
    if os.path.exists(os.path.join(root, "bin", "doc-id")):
        out.append(("doc-id", "bin/doc-id verify"))
    return out


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    for kind, cmd in resolve(root):
        print(f"{kind}\t{cmd}")


if __name__ == "__main__":
    main()
