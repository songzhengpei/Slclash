# Mihomo patches

[`proxy-only-traffic.patch`](proxy-only-traffic.patch) adds separate upload and download counters for proxied traffic while retaining the existing totals. It excludes direct and compatible outbounds from the proxy counters.

[`vpn-runtime-hooks.patch`](vpn-runtime-hooks.patch) lets Android publish its VPN socket and application lookup callbacks safely. A socket keeps the callback selected when its dial or listen operation was prepared.

The Android build and the [Mihomo update workflow](../../../.github/workflows/mihomo-core-update.yml) apply both patches. After updating the submodule, check that both apply to the new commit and run `go -C core/Clash.Meta test ./tunnel/statistic ./component/dialer` from the repository root.

The rest of the upgrade checks are documented in the [development guide](../../../docs/development.md).
