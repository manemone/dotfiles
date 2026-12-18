#!/usr/bin/env python3
"""PR の CI を読む。SKILL.md §2.4「CI の確認」の読み方そのもの。

使い方:
  ci_state.py <PR番号> [-R <owner/name>]   gh を叩いて読む（--required → 必須が無ければ全チェック）
  ci_state.py --stdin                      {"checks": [{name,bucket,startedAt?,link?}...], "isDraft": bool,
                                            "readyAt": "<ISO8601>"|null} を標準入力から読む

標準出力は JSON 1つ。`state` は次のどれか:
  red          fail / cancel が1つでもある（Draft でも赤）
  draft        PR が Draft。CI はまだ回っていないものとして扱う（green と読まない）
  running      pending がある / Ready の後に作られた実行がまだ見えない
  green        すべて pass / skipping で、pass が1つ以上ある
  all-skipping すべて skipping（green と読まない。まだ CI を通っていない）
  no-checks    チェックが0件（実行中として待つ。リポに CI の設定が無ければ対象外。判断は司令官）
  unknown      知らない bucket がある（green と読まない）
"""

import argparse
import json
import os
import subprocess
import sys

PASSING = ("pass", "skipping")


def evaluate(checks, is_draft, ready_at=None):
    counts = {}
    for c in checks:
        counts[c.get("bucket")] = counts.get(c.get("bucket"), 0) + 1
    failing = [c for c in checks if c.get("bucket") in ("fail", "cancel")]
    if is_draft:
        state = "red" if failing else "draft"
    elif checks and ready_at and not any((c.get("startedAt") or "") >= ready_at for c in checks):
        # Ready の後に作られた実行が見えるまでは、Draft の間の古い結果を読まない
        state = "running"
    elif failing:
        state = "red"
    elif counts.get("pending"):
        state = "running"
    elif not checks:
        state = "no-checks"
    elif any(b not in PASSING for b in counts):
        state = "unknown"
    elif counts.get("pass"):
        state = "green"
    else:
        state = "all-skipping"
    return {
        "state": state,
        "counts": counts,
        "is_draft": bool(is_draft),
        "ready_at": ready_at,
        "failing": [{"name": c.get("name"), "link": c.get("link")} for c in failing],
    }


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def read_checks(pr, repo):
    base = ["gh", "pr", "checks", str(pr)] + (["-R", repo] if repo else [])
    fields = ["--json", "name,bucket,link,startedAt"]
    for extra in (["--required"], []):
        out = run(base + extra + fields)
        # pending があると終了コードが非0でも JSON は出る。JSON として読めるかで見る
        if out.stdout.strip().startswith("["):
            return json.loads(out.stdout), bool(extra)
        text = out.stdout + out.stderr
        if extra and "no required checks" in text:
            continue  # 必須の設定が無い → 全チェックで読む
        if "no checks reported" in text:
            return [], bool(extra)
        sys.stderr.write(text)
        sys.exit(2)
    return [], False


def ready_time(pr, repo):
    name = run(["gh", "repo", "view"] + ([repo] if repo else []) + ["--json", "nameWithOwner", "-q", ".nameWithOwner"])
    if name.returncode != 0:
        return None
    out = run(
        [
            "gh",
            "api",
            f"repos/{name.stdout.strip()}/issues/{pr}/timeline",
            "--paginate",
            "--jq",
            '.[] | select(.event=="ready_for_review") | .created_at',
        ]
    )
    lines = [ln for ln in out.stdout.splitlines() if ln.strip()]
    return lines[-1] if lines else None  # 最後の行を使う。無ければ最初から Ready


def has_ci_config():
    return os.path.isdir(".github/workflows") or os.path.isdir(".circleci")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pr", nargs="?")
    ap.add_argument("-R", dest="repo")
    ap.add_argument("--stdin", action="store_true")
    a = ap.parse_args(argv)
    if a.stdin:
        d = json.load(sys.stdin)
        result = evaluate(d.get("checks") or [], d.get("isDraft"), d.get("readyAt"))
    elif a.pr:
        view = run(["gh", "pr", "view", str(a.pr)] + (["-R", a.repo] if a.repo else []) + ["--json", "isDraft"])
        if view.returncode != 0:
            sys.stderr.write(view.stderr)
            sys.exit(2)
        is_draft = json.loads(view.stdout)["isDraft"]
        checks, required = read_checks(a.pr, a.repo)
        result = evaluate(checks, is_draft, None if is_draft else ready_time(a.pr, a.repo))
        result["required_scope"] = required
        result["ci_config_in_cwd"] = has_ci_config()
    else:
        ap.error("PR 番号か --stdin が要る")
    json.dump(result, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
