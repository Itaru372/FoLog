from contextlib import redirect_stdout
import io
import json
import pathlib
import sys
import tempfile
import unittest
from unittest.mock import patch

import run_vision_smoke as benchmark


class VisionSmokeTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.build = pathlib.Path(directory.name)
        (self.build / "mtmd.a").touch()
        self.argv = ["run_vision_smoke.py", "llama.cpp", str(self.build), "weights"]
        revision_file = pathlib.Path(benchmark.__file__).resolve().parents[1] / "Native/llama-revision.txt"
        self.revision = revision_file.read_text()

    def test_empty_baseline_fails_comparison(self):
        baseline = self.build / "baseline.json"
        baseline.write_text('{"runs": []}')
        sample = {"fixture": "desk", "seconds": 1.0, "tokens": [1], "raw": "{}", "parsed": {}}
        run = json.dumps({"load_seconds": 1.0, "samples": [sample, sample]})
        args = self.argv + ["--runs", "2", "--compare", str(baseline)]
        with patch.object(sys, "argv", args), patch.object(benchmark.subprocess, "run"), \
                patch.object(benchmark.subprocess, "check_output", side_effect=[self.revision, run, run]), \
                redirect_stdout(io.StringIO()) as stdout:
            self.assertEqual(benchmark.main(), 1)
        report = json.loads(stdout.getvalue())
        self.assertFalse(report["run_counts_match"])
        self.assertFalse(report["outputs_identical"])

    def test_interleaved_invocations_use_their_own_binaries(self):
        compiled = {}

        def compile_binary(command, **kwargs):
            output = command[-1]
            first = not compiled
            compiled[output] = "first" if first else "second"
            if first:
                with redirect_stdout(io.StringIO()) as second_stdout:
                    self.assertEqual(benchmark.main(), 0)
                self.assertEqual(second_stdout.getvalue(), "second")

        def run_command(command, **kwargs):
            return self.revision if command[0] == "git" else compiled[command[0]]

        with patch.object(sys, "argv", self.argv + ["--profile"]), \
                patch.object(benchmark.subprocess, "run", side_effect=compile_binary), \
                patch.object(benchmark.subprocess, "check_output", side_effect=run_command), \
                redirect_stdout(io.StringIO()) as first_stdout:
            self.assertEqual(benchmark.main(), 0)
        self.assertEqual(first_stdout.getvalue(), "first")
        self.assertEqual(list(self.build.glob("vision-smoke-*")), [])


if __name__ == "__main__":
    unittest.main()
