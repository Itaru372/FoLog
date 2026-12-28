import unittest
from pathlib import Path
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
        self.assertIn("HTTP 402", result["jev_unavailable"])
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
        invalid = dict(self.values, en_youth_fit=True)
        with self.assertRaises(gate.JudgmentUnavailable) as ctx:
            self.judge(invalid)
        self.assertIn("HTTP 402", str(ctx.exception))
        self.assertIn("Gemini Decision 2: ValueError", str(ctx.exception))

        response = Mock()
        response.json.return_value = {"answers": {
            k: {"type": q["type"], q["type"]: invalid[k]} for k, q in gate.QUESTIONS.items()}}
        self.session.post.side_effect = None
        self.session.post.return_value = response
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            with self.assertRaisesRegex(ValueError, "Invalid Gemini rating"):
                gate.gemini_judgment(self.session, {"key": "test"})

    def test_missing_gemini_key_reports_both_reasons(self):
        self.session.post.side_effect = [Mock(status_code=402)]
        with patch.object(gate.Path, "home", return_value=Path("/nonexistent-folog-test-home")):
            with patch.dict("os.environ", {"GEMINI_API_KEY": "", "GOOGLE_API_KEY": ""}):
                with self.assertRaises(gate.JudgmentUnavailable) as ctx:
                    gate.judge_entry(self.session, "test", self.item)
        self.assertIn("HTTP 402", str(ctx.exception))
        self.assertIn("Missing API key", str(ctx.exception))

    def _response(self, payload, status_code=200):
        response = Mock(status_code=status_code)
        response.json.return_value = payload
        return response

    def test_jev_bool_rating_is_rejected_and_falls_back(self):
        bad_jev = {"answers": {
            k: {gate.QUESTIONS[k]["type"]: (True if k == "en_youth_fit" else v)}
            for k, v in self.values.items()
        }}
        good_gemini = {"answers": {
            k: {"type": gate.QUESTIONS[k]["type"], gate.QUESTIONS[k]["type"]: v}
            for k, v in self.values.items()
        }}
        self.session.post.side_effect = [self._response(bad_jev), self._response(good_gemini)]
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            result = gate.judge_entry(self.session, "test", self.item, max_retries=1)
        self.assertEqual(result["model"], "gemini-decision-2")
        self.assertEqual(result["jev_unavailable"], "ValueError")

        self.session.post.side_effect = [self._response(bad_jev)]
        with patch.object(gate.Path, "home", return_value=Path("/nonexistent-folog-test-home")):
            with patch.dict("os.environ", {"GEMINI_API_KEY": "", "GOOGLE_API_KEY": ""}):
                with self.assertRaises(gate.JudgmentUnavailable) as ctx:
                    gate.judge_entry(self.session, "test", self.item, max_retries=1)
        self.assertIn("Jev: ValueError", str(ctx.exception))
        self.assertIn("Missing API key", str(ctx.exception))

    def test_jev_missing_answers_falls_back_to_gemini(self):
        good_gemini = {"answers": {
            k: {"type": gate.QUESTIONS[k]["type"], gate.QUESTIONS[k]["type"]: v}
            for k, v in self.values.items()
        }}
        self.session.post.side_effect = [self._response({"answers": {}}), self._response(good_gemini)]
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            result = gate.judge_entry(self.session, "test", self.item, max_retries=1)
        self.assertEqual(result["model"], "gemini-decision-2")
        self.assertEqual(result["jev_unavailable"], "ValueError")

    def test_gemini_null_answer_and_bad_usage_preserve_jev_reason(self):
        base_answers = {
            k: {"type": gate.QUESTIONS[k]["type"], gate.QUESTIONS[k]["type"]: v}
            for k, v in self.values.items()
        }
        null_answers = dict(base_answers, en_youth_fit=None)
        self.session.post.side_effect = [
            Mock(status_code=402),
            self._response({"answers": null_answers}),
        ]
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            with self.assertRaises(gate.JudgmentUnavailable) as ctx:
                gate.judge_entry(self.session, "test", self.item)
        self.assertIn("HTTP 402", str(ctx.exception))
        self.assertIn("Gemini Decision 2: ValueError", str(ctx.exception))

        for bad_tokens in ("bad", True, -1):
            with self.subTest(bad_tokens=bad_tokens):
                self.session.post.side_effect = [
                    Mock(status_code=402),
                    self._response({"answers": base_answers, "usage": {"total_input_tokens": bad_tokens}}),
                ]
                with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
                    with self.assertRaises(gate.JudgmentUnavailable) as ctx:
                        gate.judge_entry(self.session, "test", self.item)
                self.assertIn("HTTP 402", str(ctx.exception))
                self.assertIn("Gemini Decision 2: ValueError", str(ctx.exception))

    def test_huge_int_rating_is_rejected_without_overflow(self):
        huge = 10**309
        bad_jev = {"answers": {
            k: {gate.QUESTIONS[k]["type"]: (huge if k == "en_youth_fit" else v)}
            for k, v in self.values.items()
        }}
        good_gemini = {"answers": {
            k: {"type": gate.QUESTIONS[k]["type"], gate.QUESTIONS[k]["type"]: v}
            for k, v in self.values.items()
        }}
        self.session.post.side_effect = [self._response(bad_jev), self._response(good_gemini)]
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            result = gate.judge_entry(self.session, "test", self.item, max_retries=1)
        self.assertEqual(result["model"], "gemini-decision-2")
        self.assertEqual(result["jev_unavailable"], "ValueError")

        bad_gemini = {"answers": {
            k: {"type": gate.QUESTIONS[k]["type"], gate.QUESTIONS[k]["type"]: (huge if k == "en_youth_fit" else v)}
            for k, v in self.values.items()
        }}
        self.session.post.side_effect = [Mock(status_code=402), self._response(bad_gemini)]
        with patch.dict("os.environ", {"GEMINI_API_KEY": "fake"}):
            with self.assertRaises(gate.JudgmentUnavailable) as ctx:
                gate.judge_entry(self.session, "test", self.item)
        self.assertIn("HTTP 402", str(ctx.exception))
        self.assertIn("Gemini Decision 2: ValueError", str(ctx.exception))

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
