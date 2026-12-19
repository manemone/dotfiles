#!/usr/bin/env python3
"""自分（司令官）の Herdr ワークスペース ID を1行で出す。SKILL.md §5「自分のworkspaceの見つけ方」。

1. `$HERDR_WORKSPACE_ID` が非空ならそれを使う
2. 空のときだけ、`herdr pane list` の各 pane の cwd と、このプロセスの cwd を突き合わせる
   （`agent_status == 'working'` では探さない。孫の implementer も working になりうる）
見つからなければ何も出さず終了コード1。複数 workspace に一致したら全部出す（1行1件）。

ペインを別の workspace へ移したあとは環境変数が古いままなので、取り直すときは
`herdr pane current --current` の `result.pane.workspace_id` を使う（このスクリプトの対象外）。
"""

import json
import os
import subprocess
import sys


def workspaces_for_cwd(pane_list, cwd):
    return sorted({p["workspace_id"] for p in pane_list["result"]["panes"] if p.get("cwd") == cwd})


def main():
    env = os.environ.get("HERDR_WORKSPACE_ID", "")
    if env:
        print(env)
        return
    out = subprocess.run(["herdr", "pane", "list"], capture_output=True, text=True)
    ids = workspaces_for_cwd(json.loads(out.stdout), os.getcwd()) if out.returncode == 0 else []
    for i in ids:
        print(i)
    if not ids:
        sys.exit(1)


if __name__ == "__main__":
    main()
