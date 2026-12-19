#!/usr/bin/env python3
"""`ocw rm -f <孫ブランチ>` を人間の承認なしで打ってよいかの3条件を確かめる。SKILL.md §3.3 手順5。

使い方: rm_force_check.py <孫ブランチ名> [-R <owner/name>]
  1. `gh pr list --head <branch> --state merged` で PR がマージ済み
  2. 手元の孫ブランチの先頭（git rev-parse <branch>）が、その PR の headRefOid と一致する
  3. 孫のワークツリーで `git status --porcelain` が空

標準出力は JSON 1つ（`ok` と条件ごとの `reasons`）。`ok` が false なら実行せず人間に理由を添えて聞く。
他リポの孫は、そのリポのメインワークツリーで実行する（`-R` を付ける）。
"""

import argparse
import json
import subprocess
import sys


def decide(merged_prs, local_head, worktree_status):
    """merged_prs: gh の [{number, headRefOid}]。local_head / worktree_status が None なら取れなかった。"""
    reasons = []
    if not merged_prs:
        reasons.append("1: マージ済みの PR が見つからない")
    elif local_head is None:
        reasons.append("2: 手元のブランチの先頭を引けない")
    elif not any(p.get("headRefOid") == local_head for p in merged_prs):
        reasons.append("2: 手元の先頭がマージ済み PR の headRefOid と一致しない（push していないコミットがある）")
    if worktree_status is None:
        reasons.append("3: 孫のワークツリーが見つからない・状態を引けない")
    elif worktree_status.strip():
        reasons.append("3: 孫のワークツリーに未コミットの変更がある")
    return {"ok": not reasons, "reasons": reasons}


def run(cmd, cwd=None):
    return subprocess.run(cmd, capture_output=True, text=True, cwd=cwd)


def worktree_path(branch):
    out = run(["git", "worktree", "list", "--porcelain"])
    if out.returncode != 0:
        return None
    path = None
    for line in out.stdout.splitlines():
        if line.startswith("worktree "):
            path = line[len("worktree ") :]
        elif line == f"branch refs/heads/{branch}":
            return path
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("branch")
    ap.add_argument("-R", dest="repo")
    a = ap.parse_args(argv)
    cmd = ["gh", "pr", "list"] + (["-R", a.repo] if a.repo else [])
    cmd += ["--head", a.branch, "--state", "merged", "--json", "number,headRefOid"]
    pr = run(cmd)
    merged = json.loads(pr.stdout) if pr.returncode == 0 and pr.stdout.strip() else []
    head = run(["git", "rev-parse", a.branch])
    local_head = head.stdout.strip() if head.returncode == 0 else None
    wt = worktree_path(a.branch)
    status = None
    if wt:
        st = run(["git", "status", "--porcelain"], cwd=wt)
        status = st.stdout if st.returncode == 0 else None
    json.dump(decide(merged, local_head, status), sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
