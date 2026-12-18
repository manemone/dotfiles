"""skills/umbrella-orchestrator/scripts/ の実行ファイルの検証。

SKILL.md の本文に書いてあった読み方を実行ファイルへ移したので、移した先でも本文と同じ判定を返すことを
固定する。ここで守るのは、誤るとマージしてはいけない PR をマージする（またはマージ済みの PR が
誰にも拾われず止まる）類の regression だけに絞ってある:

- レビュー判定: 本文なしのインラインコメントで落ちない・`前回レビュー:` の行を見出しにしない・
  見出しだけの形を読む・`🔍` を先に見て変更要求を承認と読まない・SHA は前方一致で比べる
- CI: fail/cancel は赤・pending は実行中・全部 skipping と Draft を green と読まない
- `ocw rm -f` の3条件（1つでも外れたら ok にならない）
"""

import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / "skills" / "umbrella-orchestrator" / "scripts"


def load(name):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / f"{name}.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


rv = load("review_verdict")
ci = load("ci_state")
vc = load("verify_cmds")
rf = load("rm_force_check")
mw = load("my_workspace")
an = load("agent_name")

FULL = "a" * 40


def review(body):
    return {"body": body}


class ReviewVerdictTest(unittest.TestCase):
    def verdict(self, body):
        return rv.parse_review(body)[0]

    def test_empty_body_is_unreadable_not_an_error(self):
        # 本文なしは最頻出（実測で17件中13件）。ここで落ちると全件走査が止まる
        self.assertIsNone(self.verdict(""))
        self.assertIsNone(self.verdict(None))

    def test_verdict_line_with_decoration(self):
        self.assertEqual(self.verdict("判定: 承認"), "承認")
        self.assertEqual(self.verdict("**判定**: **承認**\nHEAD: abc1234"), "承認")
        self.assertEqual(self.verdict("判定：変更要求"), "変更要求")

    def test_heading_only_form(self):
        self.assertEqual(self.verdict("🤖✅ 承認\n\n未解決の指摘なし"), "承認")
        self.assertEqual(self.verdict("🤖🔍 レビュー指摘\n\n1. 直してください"), "変更要求")

    def test_heading_is_not_always_the_first_line(self):
        body = "前回レビュー: #3（全2件中2件解決、承認の条件を満たす）\n\n🤖✅ 承認\n"
        self.assertEqual(self.verdict(body), "承認")
        body = "前回レビュー: #3（レビュー指摘は解決済み）\n\n🤖🔍 レビュー指摘\n"
        self.assertEqual(self.verdict(body), "変更要求")

    def test_change_request_mentioning_approval_is_not_approval(self):
        self.assertEqual(self.verdict("🤖🔍 前回の承認を取り消します"), "変更要求")

    def test_unreadable_form(self):
        self.assertIsNone(self.verdict("こんにちは。確認しました。"))

    def test_sha_prefix_match_both_directions(self):
        self.assertTrue(rv.sha_matches(FULL, FULL[:7]))
        self.assertTrue(rv.sha_matches(FULL[:7], FULL))
        self.assertFalse(rv.sha_matches(FULL, "b" * 7))
        self.assertFalse(rv.sha_matches(FULL, None))

    def test_last_review_with_a_verdict_wins_over_trailing_empty_ones(self):
        pr = {
            "headRefOid": FULL,
            "reviews": [
                review("🤖🔍 レビュー指摘\nHEAD: " + FULL[:7]),
                review(""),
                review("判定: 承認\nHEAD: " + FULL[:7]),
                review(""),
                review(""),
            ],
        }
        out = rv.evaluate(pr)
        self.assertEqual(out["last_verdict"], "承認")
        self.assertTrue(out["approved_for_latest"])
        self.assertEqual(out["reviews_with_verdict"], 2)

    def test_approval_of_an_old_head_is_not_approved_for_latest(self):
        pr = {"commits": [{"oid": "c" * 40}], "reviews": [review("判定: 承認\nHEAD: " + FULL[:7])]}
        out = rv.evaluate(pr)
        self.assertEqual(out["last_verdict"], "承認")
        self.assertFalse(out["head_matches"])
        self.assertFalse(out["approved_for_latest"])

    def test_approval_without_head_is_not_approved_for_latest(self):
        out = rv.evaluate({"headRefOid": FULL, "reviews": [review("🤖✅ 承認")]})
        self.assertEqual(out["last_verdict"], "承認")
        self.assertFalse(out["approved_for_latest"])

    def test_unreadable_body_after_last_verdict_is_surfaced(self):
        # 読めなかったことを「承認されていない」と同一視して黙って待たない
        pr = {"headRefOid": FULL, "reviews": [review("判定: 承認\nHEAD: " + FULL), review("以上です。")]}
        out = rv.evaluate(pr)
        self.assertEqual(len(out["unreadable_after_last_verdict"]), 1)

    def test_cli_stdin(self):
        pr = {"headRefOid": FULL, "reviews": [review("🤖✅ 承認\nHEAD: " + FULL[:7])], "isDraft": False}
        r = subprocess.run([sys.executable, str(SCRIPTS / "review_verdict.py"), "--stdin"], input=json.dumps(pr), capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(json.loads(r.stdout)["approved_for_latest"])


def chk(*buckets, started=None):
    return [{"name": f"c{i}", "bucket": b, "startedAt": started or "2026-01-01T00:00:00Z"} for i, b in enumerate(buckets)]


class CiStateTest(unittest.TestCase):
    def state(self, checks, draft=False, ready_at=None, trigger=True):
        return ci.evaluate(checks, draft, ready_at, trigger)["state"]

    def test_red_pending_green(self):
        self.assertEqual(self.state(chk("pass", "fail")), "red")
        self.assertEqual(self.state(chk("pass", "cancel")), "red")
        self.assertEqual(self.state(chk("pass", "pending")), "running")
        self.assertEqual(self.state(chk("pass", "skipping")), "green")

    def test_all_skipping_is_not_green(self):
        self.assertEqual(self.state(chk("skipping", "skipping")), "all-skipping")

    def test_draft_is_not_green_but_failure_is_still_red(self):
        self.assertEqual(self.state(chk("pass", "pass"), draft=True), "draft")
        self.assertEqual(self.state(chk("pass", "fail"), draft=True), "red")

    def test_no_checks_and_unknown_bucket_are_not_green(self):
        self.assertEqual(self.state([]), "no-checks")
        self.assertEqual(self.state(chk("pass", "weird")), "unknown")

    def test_waits_for_a_run_started_after_ready(self):
        old = chk("pass", started="2026-01-01T00:00:00Z")
        self.assertEqual(self.state(old, ready_at="2026-01-02T00:00:00Z"), "running")
        new = old + chk("pass", started="2026-01-02T00:00:05Z")
        self.assertEqual(self.state(new, ready_at="2026-01-02T00:00:00Z"), "green")

    def test_no_ready_for_review_trigger_means_no_wait(self):
        # Ready で新しい実行が作られないリポは、Ready より前の pass をそのまま読む
        old = chk("pass", started="2026-01-01T00:00:00Z")
        self.assertEqual(self.state(old, ready_at="2026-01-02T00:00:00Z", trigger=False), "green")
        self.assertEqual(self.state(chk("pass", "fail", started="2026-01-01T00:00:00Z"), ready_at="2026-01-02T00:00:00Z", trigger=False), "red")

    def run_main(self, responses, argv=("283",)):
        """gh の応答を差し替えて main を動かす。responses: [(コマンドの一部, returncode, stdout, stderr)]"""
        calls = []

        def fake(cmd):
            calls.append(cmd)
            joined = " ".join(cmd)
            for key, rc, out, err in responses:
                if key in joined:
                    return subprocess.CompletedProcess(cmd, rc, out, err)
            raise AssertionError("想定外のコマンド: " + joined)

        orig, ci.run = ci.run, fake
        try:
            buf, errbuf = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(errbuf):
                try:
                    ci.main(list(argv))
                    code = 0
                except SystemExit as e:
                    code = e.code
            return code, buf.getvalue(), errbuf.getvalue()
        finally:
            ci.run = orig

    PASS_OLD = json.dumps([{"name": "c1", "bucket": "pass", "startedAt": "2026-01-01T00:00:00Z"}])
    BASE = [
        ("pr view", 0, json.dumps({"isDraft": False, "headRefOid": FULL}), ""),
        ("pr checks", 0, PASS_OLD, ""),
        ("repo view", 0, "o/r\n", ""),
    ]

    def test_timeline_failure_is_not_read_as_ready_from_the_start(self):
        # 取得失敗（終了コード1・空の出力）を「最初から Ready」と読んで green を返さない
        code, out, err = self.run_main([("timeline", 1, "", "HTTP 403")] + self.BASE)
        self.assertEqual(code, 2)
        self.assertNotIn("green", out)

    def test_repo_view_failure_is_not_green_either(self):
        base = [r for r in self.BASE if r[0] != "repo view"]
        code, out, _ = self.run_main([("repo view", 1, "", "network")] + base)
        self.assertEqual(code, 2)
        self.assertNotIn("green", out)

    def test_ready_wait_and_the_no_trigger_exception_through_the_entry_point(self):
        timeline = ("timeline", 0, "2026-01-02T00:00:00Z\n", "")
        listing = ("contents/.github/workflows?ref", 0, "ci.yml\n", "")
        raw = lambda text: ("contents/.github/workflows/ci.yml", 0, text, "")  # noqa: E731
        got = json.loads(self.run_main([timeline, listing, raw("on: [pull_request]\n")] + self.BASE)[1])
        self.assertEqual(got["state"], "green")  # ready_for_review が無い → 待たない
        got = json.loads(self.run_main([timeline, listing, raw("on:\n  pull_request:\n    types: [ready_for_review]\n")] + self.BASE)[1])
        self.assertEqual(got["state"], "running")  # ある → Ready の後の実行を待つ
        unreadable = [timeline, ("contents/.github/workflows?ref", 1, "", "404")]
        got = json.loads(self.run_main(unreadable + self.BASE)[1])
        self.assertEqual(got["state"], "running")  # ワークフローを読めない → 待つ側に倒す

    def test_cli_stdin(self):
        d = {"checks": chk("pass", "fail"), "isDraft": False, "readyAt": None}
        r = subprocess.run([sys.executable, str(SCRIPTS / "ci_state.py"), "--stdin"], input=json.dumps(d), capture_output=True, text=True)
        out = json.loads(r.stdout)
        self.assertEqual(out["state"], "red")
        self.assertEqual(out["failing"][0]["name"], "c1")


class VerifyCmdsTest(unittest.TestCase):
    def resolve(self, files, config=None):
        with tempfile.TemporaryDirectory() as d:
            for f in files:
                Path(d, f).parent.mkdir(parents=True, exist_ok=True)
                Path(d, f).write_text("")
            if config is not None:
                Path(d, ".claude").mkdir(exist_ok=True)
                Path(d, ".claude", "pr-review.yml").write_text(config)
            return vc.resolve(d)

    def test_first_detected_language_only(self):
        self.assertEqual(self.resolve(["Gemfile", "package.json"]), [("lint", "bundle exec rubocop"), ("test", "bundle exec rspec")])

    def test_pr_review_yml_wins_and_null_skips(self):
        got = self.resolve(["go.mod"], 'lint_cmd: "make lint"   # コメント\ntest_cmd: null\n')
        self.assertEqual(got, [("lint", "make lint")])

    def test_yaml_values_keep_the_original_command(self):
        # 複数行・引用符の中の # ・行末コメント・字下げした行の同名キーは、コマンドをそのまま返す
        folded = "lint_cmd: null\ntest_cmd: >\n  python3 -m unittest\n  discover -s bin/tests -v\nname: x\n"
        self.assertEqual(self.resolve([], folded), [("test", "python3 -m unittest discover -s bin/tests -v")])
        quoted = 'test_cmd: "python3 -m unittest discover -s bin/tests -v # full suite"  # メモ\n'
        self.assertEqual(self.resolve([], quoted), [("test", "python3 -m unittest discover -s bin/tests -v # full suite")])
        plain = "markers:\n  test_cmd: no\nlint_cmd: make lint   # メモ\n"
        self.assertEqual(self.resolve([], plain), [("lint", "make lint")])

    def test_cli_keeps_multiline_commands_as_written(self):
        # 改行を `; ` に置き換えると、先頭の # の行でコマンド全体がコメントになる・行末の && が構文エラーになる
        with tempfile.TemporaryDirectory() as d:
            Path(d, ".claude").mkdir()
            Path(d, ".claude", "pr-review.yml").write_text("lint_cmd: |\n  true &&\n  echo lint\ntest_cmd: |\n  # full suite\n  echo test\n")
            out = subprocess.run([sys.executable, str(SCRIPTS / "verify_cmds.py"), d], capture_output=True, text=True).stdout
        self.assertEqual(out, "lint\ttrue &&\necho lint\ntest\t# full suite\necho test\n")
        test_cmd = out.split("test\t", 1)[1]
        run = subprocess.run(["sh", "-c", test_cmd], capture_output=True, text=True)
        self.assertEqual((run.returncode, run.stdout), (0, "test\n"))

    def test_nothing_detected_means_skip(self):
        self.assertEqual(self.resolve([]), [])

    def test_doc_id_found_at_bin_first_then_tools(self):
        # 実体は tools/doc-id/doc-id のリポが多い。bin/doc-id だけを探すと検証の行が黙って出ない
        self.assertEqual(self.resolve(["tools/doc-id/doc-id"]), [("doc-id", "tools/doc-id/doc-id verify")])
        self.assertEqual(self.resolve(["bin/doc-id", "tools/doc-id/doc-id"]), [("doc-id", "bin/doc-id verify")])


class RmForceCheckTest(unittest.TestCase):
    def test_all_three_conditions(self):
        merged = [{"number": 1, "headRefOid": "abc"}]
        self.assertTrue(rf.decide(merged, "abc", "")["ok"])

    def test_each_failing_condition_blocks(self):
        merged = [{"number": 1, "headRefOid": "abc"}]
        self.assertFalse(rf.decide([], "abc", "")["ok"])
        self.assertFalse(rf.decide(merged, "def", "")["ok"])
        self.assertFalse(rf.decide(merged, "abc", " M file\n")["ok"])
        self.assertFalse(rf.decide(merged, "abc", None)["ok"])


class SmallHelpersTest(unittest.TestCase):
    def test_workspace_by_cwd(self):
        panes = {"result": {"panes": [{"workspace_id": "w2", "cwd": "/x"}, {"workspace_id": "w2", "cwd": "/x"}, {"workspace_id": "w3", "cwd": "/y"}]}}
        self.assertEqual(mw.workspaces_for_cwd(panes, "/x"), ["w2"])

    def test_workspace_env_wins(self):
        env = dict(os.environ, HERDR_WORKSPACE_ID="w9")
        r = subprocess.run([sys.executable, str(SCRIPTS / "my_workspace.py")], env=env, capture_output=True, text=True)
        self.assertEqual(r.stdout.strip(), "w9")

    def test_agent_name_from_launch_line(self):
        line = "claude --name 'ラベル :: 傘 / 司令官' --foo"
        self.assertEqual(an.name_from_launch_line(line), ["ラベル :: 傘 / 司令官"])
        self.assertEqual(an.name_from_launch_line("codex"), [])

    def test_context_size_reads_last_assistant_usage(self):
        with tempfile.TemporaryDirectory() as home:
            d = Path(home, ".claude", "projects", "p")
            d.mkdir(parents=True)
            rows = [
                {"type": "assistant", "message": {"usage": {"input_tokens": 1, "cache_read_input_tokens": 1}}},
                {"type": "user", "message": {}},
                {"type": "assistant", "message": {"usage": {"input_tokens": 10, "cache_read_input_tokens": 200, "cache_creation_input_tokens": 3000}}},
            ]
            (d / "sid.jsonl").write_text("\n".join(json.dumps(r, separators=(",", ":")) for r in rows) + "\n")
            env = dict(os.environ, HOME=home, CLAUDE_CODE_SESSION_ID="sid")
            r = subprocess.run([sys.executable, str(SCRIPTS / "context_size.py")], env=env, capture_output=True, text=True)
            self.assertEqual(r.stdout.strip(), "3210")
            env["CLAUDE_CODE_SESSION_ID"] = "missing"
            r = subprocess.run([sys.executable, str(SCRIPTS / "context_size.py")], env=env, capture_output=True, text=True)
            self.assertEqual((r.returncode, r.stdout), (1, ""))


if __name__ == "__main__":
    unittest.main()
