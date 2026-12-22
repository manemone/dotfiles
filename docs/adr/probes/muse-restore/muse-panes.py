#!/usr/bin/env python3
"""Herdr のペインと、そこで開いている Muse の会話の対応を控えて、サーバの起動し直しのあとに開き直す。
  save <file>            今の対応を <file> に書く（herdr へは読み取りだけ）
  restore <file>         どのペインに何を送るかを出すだけ
  restore <file> --send  送る
"""
import json, os, pathlib, subprocess, sys


def herdr(*args):
    p = subprocess.run(["herdr", *args], capture_output=True, text=True, check=True)
    return json.loads(p.stdout)["result"] if p.stdout.strip() else {}


def holds(pid, lock):
    """pid のプロセスが lock を開いているか。Muse は会話を開いている間、ロックを開いたままにする。
    強制終了で残ったロックの pid は別のプロセスが使っていることがあるので、pid の有無だけでは決めない"""
    try:
        return any(os.path.samefile(fd, lock) for fd in pathlib.Path("/proc/%d/fd" % pid).iterdir() if fd.exists())
    except OSError:  # 終了した、または他人のプロセス
        return False


def locks():
    """pid -> その pid が開いている会話の ID の一覧"""
    root = pathlib.Path(os.environ.get("XDG_DATA_HOME") or pathlib.Path.home() / ".local/share")
    found = {}
    for f in root.glob("muse/sessions/*/*/*/*/.session.lock"):
        for word in f.read_text().split():
            if word.startswith("pid=") and holds(int(word[4:]), f):
                found.setdefault(int(word[4:]), []).append(f.parent.name)
    return found


def info(pane_id):
    return herdr("pane", "process-info", "--pane", pane_id)["process_info"]


def save(path):
    by_pid, rows, bad = locks(), [], 0
    for pane in herdr("pane", "list")["panes"]:
        if pane.get("agent") != "muse":
            continue
        ids = [(i, p["cwd"]) for p in info(pane["pane_id"])["foreground_processes"] for i in by_pid.get(p["pid"], [])]
        if len(ids) != 1:
            bad += 1
            print("要確認 %s: 会話が1つに決まらない %s" % (pane["pane_id"], ids))
            continue
        rows.append({"pane_id": pane["pane_id"], "session_id": ids[0][0], "cwd": ids[0][1]})
        print("%s  %s  %s（%s）" % (pane["pane_id"], *ids[0], pane["agent_status"]))
    with open(path, "x") as f:
        json.dump(rows, f, ensure_ascii=False, indent=1)
    print("%d 本を %s に控えた。要確認 %d 本" % (len(rows), path, bad))


def restore(path, send):
    live = {i for ids in locks().values() for i in ids}
    panes = {p["pane_id"]: p for p in herdr("pane", "list")["panes"]}
    for r in json.load(open(path)):
        pane, why = panes.get(r["pane_id"]), None
        if pane is None:
            why = "ペインが無い"
        elif r["session_id"] in live:
            why = "会話はもう開いている"
        elif pane.get("agent"):
            why = "別のエージェントが動いている"
        elif pane["cwd"] != r["cwd"]:
            why = "作業フォルダが違う"
        else:
            i = info(r["pane_id"])
            if [p["pid"] for p in i["foreground_processes"]] != [i["shell_pid"]]:
                why = "シェルの入力待ちではない"
        print("%s  %s  %s" % (r["pane_id"], r["session_id"], "飛ばす: " + why if why else "送る"))
        if send and not why:
            herdr("pane", "run", r["pane_id"], "muse resume " + r["session_id"])


if len(sys.argv) == 3 and sys.argv[1] == "save":
    save(sys.argv[2])
elif len(sys.argv) in (3, 4) and sys.argv[1] == "restore" and sys.argv[3:] in ([], ["--send"]):
    restore(sys.argv[2], bool(sys.argv[3:]))
else:
    sys.exit(__doc__)
