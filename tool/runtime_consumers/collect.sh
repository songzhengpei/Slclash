#!/usr/bin/env bash
# Run from Slclash root. CORE_DIR may point at a patched isolated copy.
set -euo pipefail
root=$PWD
branches=false
if [[ ${1:-} == --branches ]]; then
  branches=true
  shift
fi
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
(
  cd "${CORE_DIR:-core}"
  CGO_ENABLED=0 GOOS=android GOARCH=arm64 go list -tags=with_gvisor,cmfa -deps -export -json \
    github.com/metacubex/mihomo/{config,adapter/outbound,adapter/outboundgroup,adapter/provider,rules/provider,listener/inbound,listener/config,hub/executor,hub} > "$out/packages"
)
go run "$root/tool/runtime_consumers/scan.go" < "$out/packages" > "$out/fields"
python3 tool/runtime_consumers/report.py "$@" < "$out/fields"
if "$branches"; then
  python3 tool/runtime_consumers/decoder/audit.py "$@" < "$out/fields"
fi
