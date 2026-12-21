#!/usr/bin/env bash
# Run against the pinned, patched module on a Linux test host with a warm
# Go module cache. No subscriptions, application profiles or live services.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -f "$work"/{inbound.test,connect.log,results.log}; rmdir "$work"' EXIT
cd "${CORE_DIR:-core}/Clash.Meta"
command -v strace >/dev/null
grep -q '^var realityRealDial = false$' listener/inbound/common_test.go
export CGO_ENABLED=0 GOPROXY=off SKIP_CONCURRENT_TEST=false
go test -buildvcs=false -mod=readonly -c -o "$work/inbound.test" ./listener/inbound
# Explicit allowlist of tests reviewed against the bundled TestTunnel. Hosts
# in the metadata are synthetic. The listener and actual dial are loopback.
names=(ShadowSocks_JLS Snell_JLS Snell VMess_TLS VMess_Ws Vless_TLS Vless_XHTTP Trojan_TLS AnyTLS_TLS)
pattern="^TestInbound($(IFS='|'; echo "${names[*]}"))$"
strace -f -qq -e trace=connect -o "$work/connect.log" "$work/inbound.test" \
  -test.run "$pattern" -test.parallel=2 -test.count=1 -test.timeout=12m -test.v \
  >"$work/results.log" 2>&1 || {
    grep -E -- '--- FAIL:|^panic: test timed out' "$work/results.log" | head -20 >&2
    exit 1
  }
python3 - "$work/results.log" "$work/connect.log" "${names[@]}" <<'PY'
from pathlib import Path
import re
import sys

results, connections = map(Path, sys.argv[1:3])
lines = results.read_text().splitlines()
if not lines or lines[-1] != "PASS" or any("--- SKIP:" in s for s in lines):
    sys.exit("Test suite incomplete")
passed = {m[1] for s in lines if (m := re.match(r"\s*--- PASS: (\S+)", s))}
for name in sys.argv[3:]:
    root = "TestInbound" + name
    if root not in passed:
        sys.exit("Missing " + root)
    counts = [sum(key.startswith(root + "/") and key.endswith("/" + kind)
                  for key in passed) for kind in ("Sequential", "Concurrent")]
    if 0 in counts:
        sys.exit("Missing data exchange in " + root)
    print(f"{name}: {counts[0]} sequential, {counts[1]} concurrent")
for mode in ["auto", "stream-one", "stream-up", "packet-up"]:
    for branch in (["nosplit"] if mode == "stream-one" else ["nosplit", "split"]):
        for reuse in ["single", "reuse"]:
            prefix = f"TestInboundVless_XHTTP/{mode}/{branch}/{reuse}/"
            if not any(k.startswith(prefix) and k.endswith("/Sequential") for k in passed):
                sys.exit("Missing " + prefix)
count = 0
for line in connections.read_text().splitlines():
    if "connect(" not in line or "AF_INET" not in line:
        continue
    if 'sin_addr=inet_addr("127.0.0.1")' not in line:
        sys.exit("Unexpected IP target")
    count += 1
if not count:
    sys.exit("No IP connects traced")
print(f"{count} IPv4 loopback connect calls. No other IP connect targets.")
PY
