#!/usr/bin/env python3
"""PR のレビュー本文から判定（承認 / 変更要求）を読む。SKILL.md §2.4 の読み方そのもの。

使い方:
  review_verdict.py <PR番号> [-R <owner/name>]   gh pr view を叩いて読む
  review_verdict.py --stdin                      gh pr view --json reviews,commits,headRefOid,isDraft,baseRefName の JSON を標準入力から読む

標準出力は JSON 1つ。マージしてよいかの全条件（implementer の状態・Draft・base・「待て」・CI）は
司令官が SKILL.md §2.4 で確認する。この出力が答えるのは「判定を含む最後のレビューが承認で、
その対象HEAD が PR の最新コミットと前方一致するか」だけ。
"""

import argparse
import json
import re
import subprocess
import sys


def parse_review(body):
    """レビュー本文から (判定, 対象HEAD) を返す。読めなければ判定は None、HEAD が無ければ None。"""
    plain = re.sub(r"[*`]", "", body or "")
    lines = plain.strip().splitlines()
    # 前回レビュー: の行は「承認」「レビュー指摘」の字を含みうるので、見出しの探索から飛ばす
    heads = [ln for ln in lines if ln.strip() and not ln.strip().startswith("前回レビュー")]
    m = re.search(r"判定\s*[:：]\s*(\S+)", plain)
    if m:  # 通常形: 本文に 判定: がある
        verdict = "承認" if m.group(1).startswith("承認") else "変更要求"
    elif heads and re.search(r"✅|🔍|承認|レビュー指摘", heads[0]):  # 見出しだけの形
        head = heads[0]
        # 変更要求の印（🔍 / レビュー指摘）を先に見る。「前回の承認を取り消します」の誤判定を防ぐ
        verdict = "変更要求" if ("🔍" in head or "レビュー指摘" in head) else "承認"
    else:  # どちらの形でも読めない（本文なしのインラインコメントもここ）
        verdict = None
    m = re.search(r"HEAD\s*[:：]\s*([0-9a-f]{7,40})", plain)
    return verdict, (m.group(1) if m else None)


def sha_matches(latest_sha, target):
    """SHA は前方一致（短縮7桁でもフル40桁でも）。どちらが長くてもよい。"""
    return bool(target and latest_sha and (latest_sha.startswith(target) or target.startswith(latest_sha)))


def latest_commit_sha(pr):
    if pr.get("headRefOid"):
        return pr["headRefOid"]
    commits = pr.get("commits") or []
    return commits[-1].get("oid") if commits else None


def evaluate(pr):
    latest_sha = latest_commit_sha(pr)
    reviews = pr.get("reviews") or []
    last = None  # 判定を含む最後のレビュー
    last_index = -1
    for i, r in enumerate(reviews):
        verdict, target = parse_review(r.get("body"))
        if verdict is not None:
            last = {"verdict": verdict, "target_head": target, "index": i}
            last_index = i
    # 判定を含む最後のレビューより後で、本文があるのに読めなかったもの（人間の目で結論を読む）
    unreadable = []
    for i, r in enumerate(reviews):
        body = (r.get("body") or "").strip()
        if i > last_index and body and parse_review(body)[0] is None:
            unreadable.append({"index": i, "submittedAt": r.get("submittedAt"), "tail": body[-200:]})
    head_matches = bool(last and sha_matches(latest_sha, last["target_head"]))
    return {
        "latest_sha": latest_sha,
        "reviews_total": len(reviews),
        "reviews_with_verdict": sum(1 for r in reviews if parse_review(r.get("body"))[0] is not None),
        "last_verdict": last["verdict"] if last else None,
        "last_verdict_index": last["index"] if last else None,
        "target_head": last["target_head"] if last else None,
        "head_matches": head_matches,
        "approved_for_latest": bool(last and last["verdict"] == "承認" and head_matches),
        "unreadable_after_last_verdict": unreadable,
        "is_draft": pr.get("isDraft"),
        "base_ref": pr.get("baseRefName"),
    }


def fetch(pr_number, repo):
    cmd = ["gh", "pr", "view", str(pr_number)]
    if repo:
        cmd += ["-R", repo]
    cmd += ["--json", "reviews,commits,headRefOid,isDraft,baseRefName"]
    out = subprocess.run(cmd, capture_output=True, text=True)
    if out.returncode != 0:
        sys.stderr.write(out.stderr)
        sys.exit(2)
    return json.loads(out.stdout)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pr", nargs="?")
    ap.add_argument("-R", dest="repo")
    ap.add_argument("--stdin", action="store_true")
    a = ap.parse_args(argv)
    if a.stdin:
        pr = json.load(sys.stdin)
    elif a.pr:
        pr = fetch(a.pr, a.repo)
    else:
        ap.error("PR 番号か --stdin が要る")
    json.dump(evaluate(pr), sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
