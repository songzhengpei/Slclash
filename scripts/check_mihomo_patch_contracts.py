"""Exercise patched Mihomo on the host after patch-mihomo.

Includes a host overlay of Android's cmfa DNS implementation. JNI, Android
sockets, VPN callbacks and physical network transitions still need a device.
"""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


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
    "https-redirect-guard.patch": ("component/http", (
        "TestDownloadTrustAndRedirects",
        "TestDownloadCrossOriginHeaders",
    )),
    "provider-observation.patch": ("component/resource", (
        "TestAutomaticPullObservation",
        "TestAutomaticPullDropsStaleReceipt",
        "TestAutomaticPullConditionalReceipt",
    )),
    "rule-snapshot.patch": ("rules/provider", ("TestRuleStrategyPublication",)),
    "fake-ip-pool-scope.patch": ("component/fakeip", ("TestFakeIPPoolScope",)),
    "ntp-ownership.patch": ("ntp/ntp", ("TestClockOwnership",)),
    "legacy-bind.patch": ("listener", ("TestLegacyBindFailureReleasesUDP","TestUnchangedTuicKeepsListener")),
    "embedded-controller.patch": ("hub/route", ("TestEmbeddedController",)),
    "atomic-access.patch": ("adapter/inbound", ("TestAccessPolicyReload", "TestAccessPolicyFreezesAuthentication")),
    "atomic-resolver.patch": ("component/resolver", ("TestDNSGeneration",)),
    "profile-trust.patch": ("component/ca", ("TestTrustPoolIsolation",)),
    "plugin-trust.patch": ("adapter/outbound", ("TestProfilePluginRoots",)),
    "dns-trust.patch": ("dns", ("TestDNSProfileRoots",)),
    "provider-identity.patch": ("component/resource", ("TestProviderDownloadIdentity", "TestProviderCloseBeforeCommit")),
    "relay-trust.patch": ("transport/gost", ("TestRelayRootsBelongToDialer",)),
    "udp-payload.patch": ("tunnel/statistic", ("TestUDPTracksPayloadBytes",)),
    "udp-inbound-address.patch": ("listener/sudoku", ("TestUDPKeepsListenerAddress",)),
    "group-selection.patch": ("adapter/outboundgroup", ("TestGroupCheckLifecycle",)),
}


def check_inventory():
    patches = {p.name for p in (CORE / "patches/mihomo").glob("*.patch")}
    unknown = patches.symmetric_difference(CONTRACTS)
    if unknown:
        raise ValueError(f"Patch inventory changed, review contracts for {sorted(unknown)}")
    # Also guard the ordered list actually applied by build_tool. Leftover
    # changes in a reused submodule could hide a missing patch invocation.
    patcher = CORE.parent / "plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart"
    applied = re.findall(r"(?m)^\s*'([\w-]+\.patch)',\s*$", patcher.read_text(encoding="utf-8"))
    if applied != list(CONTRACTS):
        raise ValueError(f"Review Mihomo patch order in build_tool: {applied}")


def check_contracts():
    check_inventory()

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
    require_passes(result, required)
    for patch, (package, tests) in CONTRACTS.items():
        print(f"{patch}: {len(tests)} host checks passed in {package}")


def require_passes(result, required):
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


def check_tun():
    required = {("core/tun", name) for name in (
        "TestParseAddresses", "TestParseAddressesRejectsInvalidAddress",
        "TestAndroidTunOptions/ipv4", "TestAndroidTunOptions/dual",
        "TestAndroidTunStackAndAddressValidation",
    )}
    result = subprocess.run(
        ["go", "test", "-mod=readonly", "-count=1", "-json", "./tun"],
        cwd=CORE, stdout=subprocess.PIPE, encoding="utf-8",
    )
    require_passes(result, required)
    print(f"Android TUN: {len(required)} host checks passed")


def android_dns_overlay(temp: Path) -> Path:
    """Compile the pinned Android implementation in place of the host one."""
    mihomo = CORE / "Clash.Meta"
    dns = mihomo / "dns"
    android = (dns / "patch_android.go").read_text(encoding="utf-8")
    tag, _, source = android.partition("\n")
    if tag != "//go:build android && cmfa":
        raise ValueError("Review the Android system resolver build constraints")
    # Only expose read-only probes in the test build.
    cmfa = temp / "system_common.go"
    cmfa.write_text(source + """
func ContractSystemDNS() string { return newSystemClient().Address() }

func ContractSystemCache(key string) bool {
    r := resolver.SystemResolver.(*Resolver)
    r.cacheMu.Lock()
    defer r.cacheMu.Unlock()
    _, _, ok := r.cache.GetWithExpire(key)
    return ok
}
""", encoding="utf-8")
    anytls = mihomo / "transport/anytls/session/client.go"
    client = temp / "client.go"
    client.write_text(anytls.read_text(encoding="utf-8") + """
func ContractNetworkEpoch() uint64 { return networkEpoch.Load() }
""", encoding="utf-8")
    overlay = temp / "overlay.json"
    overlay.write_text(json.dumps({"Replace": {
        str(dns / "system_common.go"): str(cmfa),
        str(anytls): str(client),
    }}), encoding="utf-8")
    return overlay


def check_android_dns():
    # Explicit file lists include the production cgo-gated Go helper without
    # compiling the JNI adapter. Keep both inputs outside the checkout.
    fixture = Path(__file__).resolve().parent / "testdata/android_dns_test.go"
    with tempfile.TemporaryDirectory() as stage:
        temp = Path(stage).resolve()
        overlay = android_dns_overlay(temp)
        files = []
        for src in (CORE / "dns_handover.go", fixture):
            dst = temp / src.name
            dst.write_bytes(src.read_bytes())
            files.append(str(dst))
        result = subprocess.run(
            ["go", "test", "-mod=readonly", "-count=1", "-json", "-timeout=45s",
             "-overlay=" + str(overlay), *files],
            cwd=CORE, stdout=subprocess.PIPE, encoding="utf-8",
        )
    required = {("command-line-arguments", name) for name in (
        "TestCMFAPathAndServers", "TestCMFALateAnswers/handover",
        "TestCMFALateAnswers/servers_only",
    )}
    require_passes(result, required)
    print(f"Android CMFA resolver and wrapper: {len(required)} host checks passed")


def check_udp_routes():
    # Pin the cases which failed on the previous core. The ordinary wrapper
    # suite launches a child, so the parent JSON cannot detect a removed case.
    paths = ("vmess-xudp", "vless", "vless-xudp", "sudoku", "ss-uot", "tuic-stream")
    root = "TestRuntimeConsumers/udpPackets/"
    required = {("core", root + name) for name in paths}
    run = "^TestRuntimeConsumers$/^udpPackets$/^(" + "|".join(paths) + ")$"
    result = subprocess.run(
        ["go", "test", "-mod=readonly", "-count=1", "-json", "-timeout=60s", "-run", run, "."],
        env=dict(os.environ, CGO_ENABLED="0", SLCLASH_APPLY_FIXTURES="1",
                 QUIC_GO_DISABLE_GSO="", QUIC_GO_DISABLE_ECN="false"),
        cwd=CORE, stdout=subprocess.PIPE, encoding="utf-8",
    )
    require_passes(result, required)
    print(f"UDP listener and payload regressions: {len(required)} host checks passed")


def check_group_routes():
    paths = ("select", "url-test", "fallback", "load-balance")
    root = "TestRuntimeConsumers/routes/group-refresh-"
    required = {("core", root + name) for name in paths}
    result = subprocess.run(
        ["go", "test", "-mod=readonly", "-count=1", "-json", "-timeout=60s",
         "-run", "^TestRuntimeConsumers$/^routes$/^group-refresh-", "."],
        env=dict(os.environ, CGO_ENABLED="0", SLCLASH_APPLY_FIXTURES="1"),
        cwd=CORE, stdout=subprocess.PIPE, encoding="utf-8",
    )
    require_passes(result, required)
    print(f"Group refresh routes: {len(required)} host checks passed")


def main():
    check_contracts()
    check_android_dns()
    check_tun()
    check_udp_routes()
    check_group_routes()


if __name__ == "__main__":
    try:
        main()
    except (ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
