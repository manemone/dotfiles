#!/usr/bin/env python3
"""ペインの会話名（`SendMessage` の宛先名の候補）を、`ocw` が作成時に保存した起動行から読む。
SKILL.md §5「AI間送信手順」手順2。

使い方: agent_name.py <pane-id> <役割>      役割は commander / implementer / reviewer
現在のワークスペースのラベルから名前を組み立てない（作成後の rename で会話名は変わらない）。
起動行のファイルが無い・`--name` が無いときは何も出さず終了コード1（フォールバックへ落ちる）。
出した名前は候補にすぎない。`ListAgents` で完全一致する行がちょうど1つのときだけ宛先にする。
"""

import json
import os
import re
import subprocess
import sys


def name_from_launch_line(text):
    """`sed -n "s/.*--name '\\(.*\\)'.*/\\1/p"` と同じ（貪欲一致。一致した行ごとに1つ）。"""
    return [m.group(1) for ln in text.splitlines() if (m := re.match(r".*--name '(.*)'.*", ln))]


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: agent_name.py <pane-id> <commander|implementer|reviewer>")
    pane, role = sys.argv[1], sys.argv[2]
    got = subprocess.run(["herdr", "pane", "get", pane], capture_output=True, text=True)
    if got.returncode != 0:
        sys.exit(1)
    cwd = json.loads(got.stdout)["result"]["pane"]["cwd"]
    gd = subprocess.run(["git", "-C", cwd, "rev-parse", "--absolute-git-dir"], capture_output=True, text=True)
    if gd.returncode != 0:
        sys.exit(1)
    path = os.path.join(gd.stdout.strip(), f"ocw-agent-{role}")
    try:
        names = name_from_launch_line(open(path, encoding="utf-8").read())
    except OSError:
        sys.exit(1)
    for n in names:
        print(n)
    if not names:
        sys.exit(1)


if __name__ == "__main__":
    main()
