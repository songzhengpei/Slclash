# Mihomo patches

[`proxy-only-traffic.patch`](proxy-only-traffic.patch) adds separate upload and download counters for proxied traffic while retaining the existing totals. It excludes direct and compatible outbounds from the proxy counters.

[`vpn-runtime-hooks.patch`](vpn-runtime-hooks.patch) lets Android publish its VPN socket and application lookup callbacks safely. A socket keeps the callback selected when its dial or listen operation was prepared.

[`anytls-network-handover.patch`](anytls-network-handover.patch) retires AnyTLS transports from the previous Android network. An active stream may finish on its existing transport. A later stream will only reuse a session from the current network generation.

The Android build and the [Mihomo update workflow](../../../.github/workflows/mihomo-core-update.yml) apply these patches. After updating the submodule, check that they apply to the new commit and run `go -C core/Clash.Meta test ./tunnel/statistic ./component/dialer ./transport/anytls/session` from the repository root.

The rest of the upgrade checks are documented in the [development guide](../../../docs/development.md).
