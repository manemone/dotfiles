#!/usr/bin/env python3
"""reviewer ペインの状態を `herdr pane get` から読む。SKILL.md Phase 0・Phase 2 Step 2・Phase 3a・Phase 6。

使い方:
  reviewer_state.py agent <ペインID>        ペイン自身が報告している agent 種別（claude / codex / opencode など）。無ければ空行
  reviewer_state.py status <ペインID>       agent_status（idle / done / working / blocked / unknown）。無ければ空行
  reviewer_state.py name <ペインID>         `herdr agent start` に渡す NAME（`wEB:p3` → `rv-web-p3`。小文字化して `:` を `-` にする）
  reviewer_state.py wait-ready <ペインID>   `pane run` で起動した直後の起動待ち。agent_status が idle / done / blocked に
                                            なるまで1秒間隔で最大30秒見て、最後の agent_status を出す
  reviewer_state.py wait-gone <ペインID>    `/exit` のあと、agent が消える（空になる）まで1秒間隔で最大15秒見る。
                                            消えたら `gone`、消えなかったら `remains` を出す

`herdr pane get` が失敗した・JSON を読めないときは、何も出さず終了コード1（推測で値を作らない）。
返りの値の読み方（どの status でどう動くか）は SKILL.md の表が決める。このスクリプトは値を読んで出すだけ。
"""

import json
import subprocess
import sys
import time

READY = ("idle", "done", "blocked")


def pane_field(pane_get, field):
    """`herdr pane get` の JSON から result.pane.<field> を文字列で返す（無ければ空文字）。"""
    return pane_get["result"]["pane"].get(field) or ""


def derive_name(pane_id):
    return "rv-" + pane_id.lower().replace(":", "-")


def read_pane(pane_id):
    out = subprocess.run(["herdr", "pane", "get", pane_id], capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit(1)
    try:
        return json.loads(out.stdout)
    except ValueError:
        sys.exit(1)


def poll(pane_id, field, done, tries, sleep=time.sleep):
    """tries 回まで1秒間隔で field を読み、done(値) が真になったらその値を返す。尽きたら最後の値。"""
    value = ""
    for i in range(tries):
        value = pane_field(read_pane(pane_id), field)
        if done(value):
            break
        if i < tries - 1:
            sleep(1)
    return value


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) != 2 or argv[0] not in ("agent", "status", "name", "wait-ready", "wait-gone"):
        sys.exit("usage: reviewer_state.py <agent|status|name|wait-ready|wait-gone> <pane-id>")
    cmd, pane_id = argv
    try:
        if cmd == "name":
            print(derive_name(pane_id))
        elif cmd == "wait-ready":
            print(poll(pane_id, "agent_status", lambda v: v in READY, 30))
        elif cmd == "wait-gone":
            print("remains" if poll(pane_id, "agent", lambda v: v == "", 15) else "gone")
        else:
            print(pane_field(read_pane(pane_id), "agent" if cmd == "agent" else "agent_status"))
    except (KeyError, TypeError):
        sys.exit(1)


if __name__ == "__main__":
    main()
