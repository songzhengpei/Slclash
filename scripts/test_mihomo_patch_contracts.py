"""Exercise the release gate with simulated go test -json output."""
import contextlib
import io
import json
import re
import subprocess
import unittest
from unittest.mock import patch

import check_mihomo_patch_contracts as gate


class PatchContractsTest(unittest.TestCase):
    def setUp(self):
        self.events = [
            {"Package": f"{gate.MODULE}/{package}", "Test": name, "Action": action}
            for package, tests in gate.CONTRACTS.values()
            for name in tests
            for action in ("run", "pass")
        ]

    def check(self, code=0):
        output = "\n".join(map(json.dumps, self.events))
        result = subprocess.CompletedProcess(["go", "test"], code, stdout=output)
        with patch.object(subprocess, "run", return_value=result) as run:
            with contextlib.redirect_stdout(io.StringIO()):
                gate.check_contracts()
            return run.call_args

    def test_exact_tests_and_packages(self):
        call = self.check()
        args = call.args[0]
        self.assertEqual(call.kwargs["cwd"], gate.CORE / "Clash.Meta")
        self.assertIn("-count=1", args)
        self.assertIn("-json", args)
        pattern = args[args.index("-run") + 1]
        for package, names in gate.CONTRACTS.values():
            self.assertIn("./" + package, args)
            for name in names:
                test = name.partition("/")[0]
                self.assertIsNotNone(re.search(pattern, test))
                self.assertIsNone(re.search(pattern, test + "Extra"))
                self.assertIsNone(re.search(pattern, "Extra" + test))

    def test_zero_exit_with_no_matching_test_or_one_missing_subtest(self):
        original = self.events
        for missing in (None, "TestMixedListenerRejectsOccupiedPortAndCanRetry/udp"):
            self.events = [e for e in original if missing and e["Test"] != missing]
            with self.assertRaisesRegex(ValueError, "did not run and pass"):
                self.check()

    def test_wrong_package_or_missing_run_event(self):
        self.events[0]["Package"] = gate.MODULE + "/elsewhere"
        with self.assertRaisesRegex(ValueError, "did not run and pass"):
            self.check()

    def test_skipped_child_of_passing_test(self):
        event = self.events[0]
        self.events.append(dict(event, Test=event["Test"] + "/child", Action="skip"))
        with self.assertRaisesRegex(ValueError, "Skipped"):
            self.check()

    def test_go_failure_after_all_expected_passes(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.check(code=1)

    def test_patch_without_contract_blocks_before_go(self):
        with patch.dict(gate.CONTRACTS, {}, clear=True):
            with self.assertRaisesRegex(ValueError, "inventory changed"):
                self.check()


if __name__ == "__main__":
    unittest.main()
