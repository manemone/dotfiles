"""skills/pr-review-loop/scripts/ の実行ファイルの検証。

SKILL.md の本文に書いてあった読み方を実行ファイルへ移したので、移した先でも本文と同じ結果を返すことを固定する。
守るのは、誤ると既定ブランチへ AI がマージしてしまう regression を中心に絞ってある:

- `default_branch_merge`: 宣言が無い・値が違う・ファイルが無い（404）・取得に失敗した・形が違う・キーが複数あるは
  すべて false（マージの側へ倒れない）。読む版は PR の base のリモートで、cwd のリポでも head でもない
- reviewer ペインの状態: 値の取り出しと NAME の作り方が本文と同じ
"""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

SCRIPTS = Path(__file__).resolve().parents[2] / "skills" / "pr-review-loop" / "scripts"


def load(name):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / f"{name}.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


cfg = load("pr_review_config")
rs = load("reviewer_state")


class DeclaredTest(unittest.TestCase):
    def merge(self, text):
        return cfg.parse_declaration(text)["default_branch_merge"]

    def test_auto_declares(self):
        self.assertTrue(self.merge("default_branch_merge: auto\n"))
        self.assertTrue(self.merge('lint_cmd: "x"\ndefault_branch_merge: "auto"   # コメント\n'))

    def test_anything_else_is_not_a_declaration(self):
        for text in [
            "",
            None,
            "lint_cmd: x\n",
            "default_branch_merge: manual\n",
            "default_branch_merge: autox\n",
            "default_branch_merge: false\n",
            "default_branch_merge:\n",
            "default_branch_merge: 'auto\n",  # 引用符が閉じていない
            "  default_branch_merge: auto\n",  # 先頭の階層でない
            "markers:\n  default_branch_merge: auto\n",
            "# default_branch_merge: auto\n",
            "default_branch_merge: auto\ndefault_branch_merge: manual\n",  # 複数あるときは宣言と読まない
            "default_branch_merge: auto\ndefault_branch_merge: auto\n",
            # 複数行の文字列の中の行は、キーではない（行ごとの読み方では見分けられないので宣言なしに倒す）
            "test_cmd: \"printf '\ndefault_branch_merge: auto\n'\"\n",
            "test_cmd: 'a\ndefault_branch_merge: auto\n'\n",
            "default_branch_merge: auto\ntest_cmd: \"x\n\"\n",
            "\"test_cmd\": \"printf '\ndefault_branch_merge: auto\n'\"\n",  # 引用符付きのキー
            "markers:\n  description: \"example\ndefault_branch_merge: auto\n\"\n",  # 入れ子の値
            "test_cmd: !!str \"printf '\ndefault_branch_merge: auto\n'\"\n",  # タグ付きの値
            "{test_cmd: x,\ndefault_branch_merge: auto}\n",  # ファイル全体が複数行の flow 形式
            'markers: {"description":"example\ndefault_branch_merge: auto\nend"}\n',  # flow 形式のコロン直後から始まる複数行文字列
        ]:
            with self.subTest(text=text):
                self.assertFalse(self.merge(text))

    def test_quoted_values_on_one_line_still_declare(self):
        self.assertTrue(self.merge("test_cmd: \"a \\\" b\"  # c\ndefault_branch_merge: auto\n"))
        self.assertTrue(self.merge("test_cmd: 'it''s'\ndefault_branch_merge: auto\n"))
        self.assertTrue(self.merge("lint_cmd: it's fine\n# it's a note\ndefault_branch_merge: auto\n"))
        d = cfg.parse_declaration("test_cmd: \"x\ny\"\nci_gate: after_approval\n")
        self.assertIsNone(d["ci_gate"])

    def test_ci_declarations(self):
        d = cfg.parse_declaration('ci_gate: "after_approval"\nchild_pr_ci: narrowed\n')
        self.assertEqual((d["ci_gate"], d["child_pr_ci"]), ("after_approval", "narrowed"))
        d = cfg.parse_declaration("ci_gate: before_approval\nchild_pr_ci: full\n")
        self.assertEqual((d["ci_gate"], d["child_pr_ci"]), (None, None))

    def test_unreadable_is_not_declared_and_says_so(self):
        d = cfg.parse_declaration("", fetched=False)
        self.assertFalse(d["default_branch_merge"])
        self.assertFalse(d["fetched"])


class ReadFromBaseTest(unittest.TestCase):
    """base のリモートの版を、PR のあるリポから読む。失敗は宣言なし。"""

    def setUp(self):
        self.calls = []
        self.orig = cfg.run

    def tearDown(self):
        cfg.run = self.orig

    def fake(self, api_rc, api_out="default_branch_merge: auto\n"):
        view = json.dumps({"baseRefName": "feature/x", "url": "https://github.com/acme/widgets/pull/7"})

        def run(cmd):
            self.calls.append(cmd)
            if cmd[:3] == ["gh", "pr", "view"]:
                return SimpleNamespace(returncode=0, stdout=view, stderr="")
            return SimpleNamespace(returncode=api_rc, stdout=api_out if api_rc == 0 else "", stderr="HTTP 404")

        cfg.run = run

    def test_reads_base_of_the_pr_repo(self):
        self.fake(0)
        self.assertEqual(cfg.read_from_base(7, None), "default_branch_merge: auto\n")
        api = self.calls[-1]
        self.assertIn("repos/acme/widgets/contents/.claude/pr-review.yml?ref=feature%2Fx", api)

    def test_404_or_failure_is_none(self):
        self.fake(1)
        self.assertIsNone(cfg.read_from_base(7, None))

    def test_pr_view_failure_is_none(self):
        cfg.run = lambda cmd: SimpleNamespace(returncode=1, stdout="", stderr="no pr")
        self.assertIsNone(cfg.read_from_base(7, None))


class LanguageTest(unittest.TestCase):
    def test_detect(self):
        for files, expected in [
            (["Gemfile", "package.json"], "ruby"),
            (["setup.cfg"], "python"),
            (["package.json"], "javascript"),
            (["go.mod"], "go"),
            (["Cargo.toml"], "rust"),
            ([], "unknown"),
        ]:
            with self.subTest(files=files), tempfile.TemporaryDirectory() as d:
                for f in files:
                    Path(d, f).touch()
                self.assertEqual(cfg.detect_language(d), expected)


class ReviewerStateTest(unittest.TestCase):
    def test_name_from_pane_id(self):
        self.assertEqual(rs.derive_name("wEB:p3"), "rv-web-p3")
        self.assertEqual(rs.derive_name("w4:p3"), "rv-w4-p3")

    def test_pane_field(self):
        d = {"result": {"pane": {"agent": "claude", "agent_status": "done"}}}
        self.assertEqual(rs.pane_field(d, "agent_status"), "done")
        self.assertEqual(rs.pane_field({"result": {"pane": {"agent": None}}}, "agent"), "")
        self.assertEqual(rs.pane_field({"result": {"pane": {}}}, "agent_status"), "")

    def test_poll_stops_when_condition_met_and_returns_last(self):
        values = iter(["unknown", "unknown", "idle", "working"])
        orig = rs.read_pane
        rs.read_pane = lambda pane: {"result": {"pane": {"agent_status": next(values)}}}
        try:
            slept = []
            got = rs.poll("w1:p1", "agent_status", lambda v: v in rs.READY, 30, sleep=slept.append)
            self.assertEqual((got, len(slept)), ("idle", 2))
            got = rs.poll("w1:p1", "agent_status", lambda v: v in rs.READY, 1, sleep=slept.append)
            self.assertEqual(got, "working")  # 尽きたら最後の値（READY でない）
        finally:
            rs.read_pane = orig


if __name__ == "__main__":
    unittest.main()
