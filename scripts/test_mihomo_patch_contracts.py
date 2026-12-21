"""Exercise the shared upgrade/release gate with simulated go test -json output."""
import contextlib
import io
import json
import re
import subprocess
import unittest
from pathlib import Path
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
        for missing in (None, "TestMixedListenerRejectsOccupiedPortAndCanRetry/udp",
                        "TestDownloadCrossOriginHeaders"):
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
        with patch.dict(gate.CONTRACTS):
            del gate.CONTRACTS["https-redirect-guard.patch"]
            with self.assertRaisesRegex(ValueError, "inventory changed"):
                self.check()

    def test_missing_build_tool_entry_blocks_even_if_checkout_is_patched(self):
        with patch.object(Path, "read_text", return_value=""), patch.object(subprocess, "run") as run:
            with self.assertRaisesRegex(ValueError, "patch order"):
                gate.main()
            run.assert_not_called()

    def test_missing_or_failing_tun_blocks_shared_gate(self):
        for code, problem in ((0, ValueError), (1, subprocess.CalledProcessError)):
            with self.subTest(code=code), patch.object(gate, "check_contracts") as patches, \
                 patch.object(gate, "check_android_dns") as dns, \
                 patch.object(subprocess, "run",
                              return_value=subprocess.CompletedProcess(["go"], code, "")) as run:
                with self.assertRaises(problem):
                    gate.main()
                patches.assert_called_once()
                dns.assert_called_once()
                self.assertEqual(run.call_args.kwargs["cwd"], gate.CORE)
                self.assertIn("./tun", run.call_args.args[0])

    def test_udp_gate_requires_named_packet_exchanges(self):
        cases = ("vmess-xudp", "vless", "vless-xudp", "sudoku", "ss-uot", "tuic-stream")
        for missing in (None, *cases):
            events = [
                {"Package": "core", "Test": "TestRuntimeConsumers/udpPackets/" + name, "Action": action}
                for name in cases if name != missing for action in ("run", "pass")
            ]
            output = "\n".join(map(json.dumps, events))
            with self.subTest(missing=missing), patch.object(
                    subprocess, "run", return_value=subprocess.CompletedProcess(["go"], 0, output)
            ) as run, contextlib.redirect_stdout(io.StringIO()):
                if missing:
                    with self.assertRaisesRegex(ValueError, "Required patch tests"):
                        gate.check_udp_routes()
                else:
                    gate.check_udp_routes()
                call = run.call_args
                self.assertEqual(call.kwargs["env"]["SLCLASH_APPLY_FIXTURES"], "1")
                self.assertEqual(call.kwargs["env"]["CGO_ENABLED"], "0")
                self.assertEqual(call.kwargs["cwd"], gate.CORE)
                pattern = call.args[0][call.args[0].index("-run") + 1].split("/")[-1]
                for name in cases:
                    self.assertIsNotNone(re.match(pattern, name))
                    self.assertIsNone(re.match(pattern, name + "-other"))

    def test_release_and_upgrade_require_same_gate(self):
        root = gate.CORE.parent
        shared = "scripts/mihomo_regression.sh"
        for workflow, script in (("slclash-android-release", "release_regression"),
                                 ("mihomo-core-update", "validate_mihomo_core")):
            yaml = (root / f".github/workflows/{workflow}.yml").read_text(encoding="utf-8")
            self.assertIn(f"bash scripts/{script}.sh", yaml)
            lines = (root / f"scripts/{script}.sh").read_text(encoding="utf-8").splitlines()
            self.assertLess(lines.index("set -euo pipefail"), lines.index("bash " + shared))
        lines = (root / shared).read_text(encoding="utf-8").splitlines()
        self.assertLess(lines.index("set -euo pipefail"),
                        lines.index("python3 -B scripts/check_mihomo_patch_contracts.py"))


if __name__ == "__main__":
    unittest.main()
