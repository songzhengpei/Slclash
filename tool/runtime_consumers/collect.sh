#!/usr/bin/env bash
# Run from Slclash root. CORE_DIR may point at a patched isolated copy.
set -euo pipefail
root=$PWD
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
(
  cd "${CORE_DIR:-core}"
  CGO_ENABLED=0 GOOS=android GOARCH=arm64 go list -tags=with_gvisor,cmfa -deps -export -json \
    github.com/metacubex/mihomo/{config,adapter/outbound,adapter/outboundgroup,adapter/provider,rules/provider,listener/inbound,listener/config,hub/executor,hub} > "$out/packages"
)
go run "$root/tool/runtime_consumers/scan.go" < "$out/packages" > "$out/fields"
python3 tool/runtime_consumers/report.py "$@" < "$out/fields"
