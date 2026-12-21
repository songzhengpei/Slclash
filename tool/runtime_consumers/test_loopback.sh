#!/usr/bin/env bash
# Run against the pinned, patched module on a Linux test host with a warm
# Go module cache. No subscriptions, application profiles or live services.
set -euo pipefail
suite=${1:-transports}
case "$suite" in
  udp)
    names=(socks socks-fallback socks-tls mixed ss ss-uot ss-uot-v2 snell vmess vmess-xudp
      vmess-packetaddr vless-packetaddr vless vless-xudp trojan tuic-v4 tuic-v5 tuic-stream tuic-stream-v2 hysteria2
      mieru-tcp mieru-udp anytls trusttunnel-h2 trusttunnel-quic shadowquic sudoku)
    trace=connect,sendmsg,sendto,sendmmsg
    ;;
  transports)
    names=(ShadowSocks_JLS Snell_JLS Snell VMess_TLS VMess_Ws Vless_TLS Vless_XHTTP Trojan_TLS AnyTLS_TLS)
    trace=connect
    ;;
  trusttunnel)
    names=(TrustTunnel_H2 TrustTunnel_QUIC)
    trace=connect,sendmsg,sendto,sendmmsg
    ;;
  extended)
    names=(Hysteria2_TLS Hysteria2_Salamander Hysteria2_Gecko Hysteria2_Brutal
      Tuic_TLS ShadowQuic TrustTunnel_H2 TrustTunnel_QUIC Mieru
      Sudoku_Basic Sudoku_Entropy Sudoku_Padding Sudoku_PackedDownlink Sudoku_CustomTable Sudoku_HTTPMaskMode)
    trace=connect,sendmsg,sendto,sendmmsg
    ;;
  *) echo "usage: $0 [transports|trusttunnel|extended|udp]" >&2; exit 2 ;;
esac
work=$(mktemp -d)
trap 'rm -f "$work"/{inbound.test,connect.log,results.log}; rmdir "$work"' EXIT
cd "${CORE_DIR:-core}"
command -v strace >/dev/null
export CGO_ENABLED=0 GOPROXY=off SKIP_CONCURRENT_TEST=false
if [[ $suite == udp ]]; then
  export SLCLASH_APPLY_FIXTURES=1 QUIC_GO_DISABLE_GSO= QUIC_GO_DISABLE_ECN=false
  go test -buildvcs=false -mod=readonly -c -o "$work/inbound.test" .
  pattern='^TestRuntimeConsumers$/^udpPackets$'
else
  cd Clash.Meta
  grep -q '^var realityRealDial = false$' listener/inbound/common_test.go
  go test -buildvcs=false -mod=readonly -c -o "$work/inbound.test" ./listener/inbound
  # Explicit allowlist of tests reviewed against the bundled TestTunnel.
  pattern="^TestInbound($(IFS='|'; echo "${names[*]}"))$"
fi
strace -f -qq -v -s 1 -e trace="$trace" -o "$work/connect.log" "$work/inbound.test" \
  -test.run "$pattern" -test.parallel=2 -test.count=1 -test.timeout=12m -test.v \
  >"$work/results.log" 2>&1 || {
    grep -E -- '--- FAIL:|^panic: test timed out' "$work/results.log" | head -20 >&2
    exit 1
  }
python3 - "$work/results.log" "$work/connect.log" "$suite" "${names[@]}" <<'PY'
from pathlib import Path
import re
import sys

results, connections = map(Path, sys.argv[1:3])
lines = results.read_text().splitlines()
if not lines or lines[-1] != "PASS" or any("--- SKIP:" in s for s in lines):
    sys.exit("Test suite incomplete")
passed = {m[1] for s in lines if (m := re.match(r"\s*--- PASS: (\S+)", s))}
suite, names = sys.argv[3], sys.argv[4:]
if suite == "udp":
    prefix = "TestRuntimeConsumers/udpPackets/"
    actual = {key[len(prefix):] for key in passed if key.startswith(prefix)}
    if actual != set(names):
        sys.exit("Review UDP coverage: " + str(sorted(actual.symmetric_difference(names))))
    print(f"{len(actual)} UDP paths with rule, payload, address and traffic checks")
for name in ([] if suite == "udp" else names):
    root = "TestInbound" + name
    if root not in passed:
        sys.exit("Missing " + root)
    counts = [sum(key.startswith(root + "/") and key.endswith("/" + kind)
                  for key in passed) for kind in ("Sequential", "Concurrent")]
    if 0 in counts:
        sys.exit("Missing data exchange in " + root)
    if name.startswith("TrustTunnel_"):
        for variant in ("", "ECH/", "mTLS/", "mTLS+ECH/"):
            for mode in ("Sequential", "Concurrent"):
                target = f"{root}/{variant}{mode}"
                if target not in passed:
                    sys.exit("Missing " + target)
    print(f"{name}: {counts[0]} sequential, {counts[1]} concurrent")
modes = ["auto", "stream-one", "stream-up", "packet-up"] if "Vless_XHTTP" in names else []
for mode in modes:
    for branch in (["nosplit"] if mode == "stream-one" else ["nosplit", "split"]):
        for reuse in ["single", "reuse"]:
            prefix = f"TestInboundVless_XHTTP/{mode}/{branch}/{reuse}/"
            if not any(k.startswith(prefix) and k.endswith("/Sequential") for k in passed):
                sys.exit("Missing " + prefix)
connects = sends = mapped = 0
with connections.open() as log:
    for line in log:
        if re.search(r"msg_name=(?!NULL|\{sa_family=)", line):
            sys.exit("Unresolved message address")
        if "sendmmsg(" in line and "], " in line and "}, ...]" in line:
            sys.exit("Truncated batch of message addresses")
        if "sa_family=AF_INET" not in line:
            continue
        targets = line.count("sa_family=AF_INET")
        ipv4 = line.count('sin_addr=inet_addr("127.0.0.1")')
        mapped_here = line.count('inet_pton(AF_INET6, "::ffff:127.0.0.1", &sin6_addr)')
        if targets != ipv4 + mapped_here:
            sys.exit("Unexpected IP target")
        mapped += mapped_here
        if "connect(" in line:
            connects += targets
        else:
            sends += targets
if (suite == "udp" or {"Vless_XHTTP", "TrustTunnel_H2"}.intersection(names)) and not connects:
    sys.exit("No IP connects traced")
if (suite == "udp" or {"Tuic_TLS", "TrustTunnel_QUIC"}.intersection(names)) and not sends:
    sys.exit("No IP sends traced")
print(f"IPv4 loopback targets: {connects} connects, {sends} explicit send addresses. {mapped} IPv4-mapped. No other IP targets traced.")
PY
