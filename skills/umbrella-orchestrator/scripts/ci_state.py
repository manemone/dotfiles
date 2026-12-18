#!/usr/bin/env python3
"""PR の CI を読む。SKILL.md §2.4「CI の確認」の読み方そのもの。

使い方:
  ci_state.py <PR番号> [-R <owner/name>]   gh を叩いて読む（--required → 必須が無ければ全チェック）
  ci_state.py --stdin                      {"checks": [{name,bucket,startedAt?,link?}...], "isDraft": bool,
                                            "readyAt": "<ISO8601>"|null, "readyTrigger": bool(省略時 true)}
                                           を標準入力から読む

Ready の時刻・head のワークフローの取得に失敗したときは、green と読まず終了コード 2 で止まる
（取得できなかったことを「最初から Ready」「待たなくてよい」と読むと、古い結果でマージできてしまう）。

標準出力は JSON 1つ。`state` は次のどれか:
  red          fail / cancel が1つでもある（Draft でも赤）
  draft        PR が Draft。CI はまだ回っていないものとして扱う（green と読まない）
  running      pending がある / Ready の後に作られた実行がまだ見えない
               （head のワークフローに ready_for_review が1つも無いリポは Ready で実行が増えないので待たない）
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


def evaluate(checks, is_draft, ready_at=None, ready_trigger=True):
    counts = {}
    for c in checks:
        counts[c.get("bucket")] = counts.get(c.get("bucket"), 0) + 1
    failing = [c for c in checks if c.get("bucket") in ("fail", "cancel")]
    if is_draft:
        state = "red" if failing else "draft"
    elif checks and ready_at and ready_trigger and not any((c.get("startedAt") or "") >= ready_at for c in checks):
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
        "ready_trigger": bool(ready_trigger),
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


def fail(text):
    sys.stderr.write(text if text.endswith("\n") else text + "\n")
    sys.exit(2)


def name_with_owner(repo):
    out = run(["gh", "repo", "view"] + ([repo] if repo else []) + ["--json", "nameWithOwner", "-q", ".nameWithOwner"])
    if out.returncode != 0 or not out.stdout.strip():
        fail("リポ名を取得できなかった（Ready の時刻を確認できないので判定しない）: " + out.stderr)
    return out.stdout.strip()


def ready_time(nwo, pr):
    """最後の ready_for_review の時刻。無ければ None（最初から Ready）。取得に失敗したら止まる。"""
    out = run(
        [
            "gh",
            "api",
            f"repos/{nwo}/issues/{pr}/timeline",
            "--paginate",
            "--jq",
            '.[] | select(.event=="ready_for_review") | .created_at',
        ]
    )
    if out.returncode != 0:
        fail("Ready の時刻を取得できなかった（取得失敗を「最初から Ready」と読まないので判定しない）: " + out.stderr)
    lines = [ln for ln in out.stdout.splitlines() if ln.strip()]
    return lines[-1] if lines else None  # 最後の行を使う。無ければ最初から Ready


def ready_trigger(nwo, head):
    """head のワークフローに ready_for_review があるか。

    1つも無ければ Ready で新しい実行は作られないので待たない（False）。ワークフローが読めない・
    外部の CI で判断できないときは待つ側（True）に倒す。
    """
    api = ["gh", "api", "-H", "Accept: application/vnd.github.raw"]
    listing = run(["gh", "api", f"repos/{nwo}/contents/.github/workflows?ref={head}", "--jq", ".[] | select(.type==\"file\") | .name"])
    names = [n for n in listing.stdout.split() if n.endswith((".yml", ".yaml"))] if listing.returncode == 0 else []
    if not names:
        return True
    for name in names:
        body = run(api + [f"repos/{nwo}/contents/.github/workflows/{name}?ref={head}"])
        if body.returncode != 0:
            return True  # 読めないファイルがある → 無いとは言えない
        if "ready_for_review" in body.stdout:
            return True
    return False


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
        result = evaluate(d.get("checks") or [], d.get("isDraft"), d.get("readyAt"), d.get("readyTrigger", True))
    elif a.pr:
        view = run(["gh", "pr", "view", str(a.pr)] + (["-R", a.repo] if a.repo else []) + ["--json", "isDraft,headRefOid"])
        if view.returncode != 0:
            fail(view.stderr)
        info = json.loads(view.stdout)
        is_draft = info["isDraft"]
        checks, required = read_checks(a.pr, a.repo)
        ready_at, trigger = None, True
        if not is_draft:
            nwo = name_with_owner(a.repo)
            ready_at = ready_time(nwo, a.pr)
            if ready_at:
                trigger = ready_trigger(nwo, info["headRefOid"])
        result = evaluate(checks, is_draft, ready_at, trigger)
        result["required_scope"] = required
        result["ci_config_in_cwd"] = has_ci_config()
    else:
        ap.error("PR 番号か --stdin が要る")
    json.dump(result, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
