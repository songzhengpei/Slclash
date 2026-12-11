# Mihomo patch

[`proxy-only-traffic.patch`](proxy-only-traffic.patch) adds separate upload and download counters for proxied traffic while retaining the existing totals. It excludes direct and compatible outbounds from the proxy counters.

The Android build and the [Mihomo update workflow](../../../.github/workflows/mihomo-core-update.yml) both apply the patch. After updating the submodule, check that the patch applies cleanly against the exact new commit and run `go -C core/Clash.Meta test ./tunnel/statistic` from the repository root. If a hunk conflicts, preserve upstream connection setup while adapting SlClash's counters.

The rest of the upgrade checks are documented in the [development guide](../../../docs/development.md).
