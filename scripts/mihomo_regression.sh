#!/usr/bin/env bash
# Run from the repository root after patching and generating Flutter fixtures.
set -euo pipefail
race=()
if [[ "$(go env GOHOSTOS)" == linux && "$(go env CGO_ENABLED)" == 1 ]]; then
  race=(-race)
fi
(cd core && go test -count=1 "${race[@]}" ./providerbridge)
(cd core && go test -count=1 ./configfixture)
(cd core && CGO_ENABLED=0 go test -count=1 .)
(cd core && CGO_ENABLED=0 go test -count=1 -tags=with_gvisor,cmfa -run '^TestHome' .)
(cd core && CGO_ENABLED=0 go test -count=1 ./tun)
(cd core/Clash.Meta && go test -count=1 ./component/resource)
(cd core/Clash.Meta && CGO_ENABLED=0 go test -count=1 -tags=with_gvisor \
  -run 'TestManagedLoginLogIsolation|TestTailscaleDefaultRouteUpdateAndDedup|TestTailscaleNetworkNotifyRegistryAndClosedSafety|TestTailscalePendingLinkChangeAndDialerProxyIsolation|TestManagedPingRejectsUnmanaged' \
  ./adapter/outbound)
python3 -B scripts/test_mihomo_patch_contracts.py
python3 -B scripts/check_mihomo_patch_contracts.py
