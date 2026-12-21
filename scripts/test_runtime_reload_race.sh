#!/usr/bin/env bash
# Run after patch-mihomo. Select the same host files as CGO_ENABLED=0.
# The race runtime requires CGO, while Android bridge files require JNI.
set -euo pipefail
cd "${CORE_DIR:-core}"
sources=$(CGO_ENABLED=0 go list -buildvcs=false -f '{{range .GoFiles}}{{println .}}{{end}}{{range .TestGoFiles}}{{println .}}{{end}}' .)
mapfile -t files <<< "$sources"
[[ -n "$sources" ]]
export CGO_ENABLED=1
go test -buildvcs=false -race -count=3 -run '^TestRuntimeConsumers$' "${files[@]}"
(cd Clash.Meta && go test -buildvcs=false -race -count=5 -run '^(TestAccessPolicyReload|TestAccessPolicyFreezesAuthentication|TestDNSGeneration|TestEmbeddedController)$' ./adapter/inbound ./component/resolver ./hub/route)
