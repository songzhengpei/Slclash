"""Exercise patched Mihomo on the host after patch-mihomo.

These samples use fakes, in-memory pipes and loopback. They do not exercise
Android's cmfa DNS implementation, VPN callbacks or physical network changes.
"""
import json
from pathlib import Path
import re
import subprocess
import sys


CORE = Path(__file__).resolve().parents[1] / "core"
MODULE = "github.com/metacubex/mihomo"
# Pin behavior by package and exact test name. A rename during an upgrade
# needs review, even when go test would exit 0 with "no tests to run".
CONTRACTS = {
    "proxy-only-traffic.patch": ("tunnel/statistic", (
        "TestManagerSeparatesDirectAndProxyTraffic",
        "TestManagerResetClearsProxyTraffic",
    )),
    "vpn-runtime-hooks.patch": ("component/dialer", (
        "TestSocketHookErrorAbortsTCPDialAndUDPListen",
        "TestSocketControlUsesCapturedHook",
    )),
    "anytls-network-handover.patch": ("transport/anytls/session", (
        "TestNetworkHandoverRetiresIdleAndReturnedSessions",
        "TestNetworkHandoverRejectsDialThatFinishedLate",
    )),
    "protocol-network-handover.patch": ("component/networkpath", (
        "TestHandoverDrainsOldClientWhileOpeningOnNewClient",
        "TestHandoverDiscardsLateFlow",
    )),
    "dial-budget.patch": ("tunnel", (
        "TestRetryClosesConnectionReturnedAfterCancellation",
        "TestEarlyHandshakeWriteStopsAtDeadline",
        "TestSuccessfulEarlyHandshakeSurvivesCancellation",
    )),
    "dns-network-handover.patch": ("dns", (
        "TestDNSInvalidationSeparatesInflightQueries/network_change",
        "TestDNSInvalidationSeparatesInflightQueries/explicit_flush",
        "TestDNSNetworkClientRetiresTransportAfterActiveQuery",
    )),
    "mixed-listener-startup.patch": ("listener", (
        "TestMixedListenerRejectsOccupiedPortAndCanRetry/tcp",
        "TestMixedListenerRejectsOccupiedPortAndCanRetry/udp",
    )),
    "provider-commit-guard.patch": ("component/resource", (
        "TestGuardedUpdateDefersHTTPState",
        "TestGuardedUpdateDownloadsOutsideCommit",
        "TestGuardedUpdateProtectsReadFailureBackoff",
        "TestProviderDownloadSettingsDuringReload",
        "TestGuardedUpdateFailedResponse/http_500",
        "TestGuardedUpdateFailedResponse/parse",
        "TestGuardedUpdateFailedResponse/write",
        "TestGuardedUpdateRejectsSupersededResponse/auto_200",
        "TestGuardedUpdateRejectsSupersededResponse/side_304",
        "TestGuardedUpdateRejectsSupersededResponse/same_200",
    )),
}


def check_contracts():
    patches = {p.name for p in (CORE / "patches/mihomo").glob("*.patch")}
    unknown = patches.symmetric_difference(CONTRACTS)
    if unknown:
        raise ValueError(f"Patch inventory changed, review contracts for {sorted(unknown)}")

    packages = set()
    required = set()
    for patch, (package, tests) in CONTRACTS.items():
        if not tests:
            raise ValueError(f"No required test for {patch}")
        packages.add("./" + package)
        required.update((f"{MODULE}/{package}", name) for name in tests)
    names = {re.escape(name.partition("/")[0]) for _, name in required}
    pattern = "^(" + "|".join(sorted(names)) + ")$"
    result = subprocess.run(
        ["go", "test", "-mod=readonly", "-count=1", "-json", "-run", pattern,
         *sorted(packages)],
        cwd=CORE / "Clash.Meta", stdout=subprocess.PIPE, encoding="utf-8",
    )
    ran, passed = set(), set()
    for line in result.stdout.splitlines():
        event = json.loads(line)
        key = event.get("Package"), event.get("Test")
        action = event["Action"]
        if action == "output":
            print(event["Output"], end="")
        elif action == "run":
            ran.add(key)
        elif action == "pass":
            passed.add(key)
        elif action == "skip":
            raise ValueError(f"Skipped patch test: {key}")
    result.check_returncode()
    missing = required - (ran & passed)
    if missing:
        raise ValueError(f"Required patch tests did not run and pass: {sorted(missing)}")
    for patch, (package, tests) in CONTRACTS.items():
        print(f"{patch}: {len(tests)} host checks passed in {package}")


if __name__ == "__main__":
    try:
        check_contracts()
    except (ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
