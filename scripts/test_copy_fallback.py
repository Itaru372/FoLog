import unittest
from unittest.mock import Mock, patch

import jev_copy_gate as gate


class CopyFallbackTests(unittest.TestCase):
    def setUp(self):
        self.item = dict(id="test", key="test", catalog="test", category="short_ui",
                         ja="閉じる", en="Close", exempt=False)
        self.session = Mock()
        self.values = {name: {"noul": 0.9, "score": 3, "choice": "none"}[q["type"]]
                       for name, q in gate.QUESTIONS.items()}

    def judge(self, values):
        response = Mock()
        response.json.return_value = {"answers": {
            k: {"type": q["type"], q["type"]: values[k]} for k, q in gate.QUESTIONS.items()}}
        self.session.post.side_effect = [Mock(status_code=402), response]
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            return gate.judge_entry(self.session, "test", self.item)

    def test_quota(self):
        result = self.judge(self.values)
        self.assertTrue(result["approved"])
        self.assertEqual(result["model"], "gemini-decision-2")
        call = self.session.post.call_args
        self.assertEqual(call.args[0], "https://generativelanguage.googleapis.com/v1beta/decisions")
        self.assertEqual(call.kwargs["json"]["model"], result["model"])
        self.assertIn("true_description", call.kwargs["json"]["questions"]["ja_youth_fit"]["criteria"])
        self.assertIn("true", gate.QUESTIONS["ja_youth_fit"]["criteria"])

    def test_old_approval(self):
        self.assertFalse(gate.approval_matches({"hash": "x", "model": "gemini-3.1-flash-lite"}, {"hash": "x"}))

    def test_key_isolation(self):
        self.judge(self.values)
        self.assertEqual(self.session.post.call_args.kwargs["headers"], {"x-goog-api-key": "fake"})

    def test_low_score(self):
        self.assertFalse(self.judge(dict(self.values, ja_youth_score=2))["approved"])

    def test_bad_response(self):
        with self.assertRaises(ValueError):
            self.judge(dict(self.values, en_youth_fit=True))

    def test_no_second_opinion(self):
        self.values["en_youth_fit"] = 0.1
        response = self.session.post.return_value
        response.status_code = 200
        response.json.return_value = {"answers": {
            k: {gate.QUESTIONS[k]["type"]: v} for k, v in self.values.items()}}
        self.assertFalse(gate.judge_entry(self.session, "test", self.item)["approved"])
        self.session.post.assert_called_once()


if __name__ == "__main__":
    unittest.main()
