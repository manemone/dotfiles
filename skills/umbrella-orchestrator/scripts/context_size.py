#!/usr/bin/env python3
"""自分の文脈の大きさ（トークン数）を1つの整数で標準出力へ出す。SKILL.md §3.7 手順1。

Claude Code 固有。`CLAUDE_CODE_SESSION_ID` が無い・会話の記録が見つからない・読めないときは
何も出さず終了コード1で終わる（その場合 §3.7 を丸ごと飛ばす）。
"""

import glob
import json
import os
import sys


def measure(home, session_id):
    pattern = os.path.join(home, ".claude", "projects", "*", session_id + ".jsonl")
    f = glob.glob(pattern)[0]
    with open(f) as fh:
        usages = [json.loads(ln)["message"]["usage"] for ln in fh if '"type":"assistant"' in ln]
    u = usages[-1]
    return u["input_tokens"] + u.get("cache_read_input_tokens", 0) + u.get("cache_creation_input_tokens", 0)


def main():
    try:
        print(measure(os.path.expanduser("~"), os.environ["CLAUDE_CODE_SESSION_ID"]))
    except (KeyError, IndexError, OSError, ValueError):
        sys.exit(1)


if __name__ == "__main__":
    main()
