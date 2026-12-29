# Mihomo patches

[`proxy-only-traffic.patch`](proxy-only-traffic.patch) adds separate upload and download counters for proxied traffic while retaining the existing totals. It excludes direct and compatible outbounds from the proxy counters.

[`vpn-runtime-hooks.patch`](vpn-runtime-hooks.patch) lets Android publish its VPN socket and application lookup callbacks safely. A socket keeps the callback selected when its dial or listen operation was prepared.

[`anytls-network-handover.patch`](anytls-network-handover.patch) retires AnyTLS transports from the previous Android network. An active stream may finish on its existing transport. A later stream will only reuse a session from the current network generation.

[`protocol-network-handover.patch`](protocol-network-handover.patch) extends reuse isolation to Hysteria, Hysteria2, TUIC, gRPC, XHTTP XMUX, generic SMUX, SSH, Mekya, reusable Snell sessions, Shadowsocks kcptun, ShadowQUIC, TrustTunnel, Mieru, and Sudoku reuse modes. New flows can open on the new network while old flows finish.

[`dial-budget.patch`](dial-budget.patch) propagates DNS request cancellation through routing and bounds dial retries and lazy TCP handshakes by the existing dial timeout.

[`dns-network-handover.patch`](dns-network-handover.patch) isolates DNS caches, in-flight lookups, and DoH, DoT, and DoQ transports across outbound network changes.

[`mixed-listener-startup.patch`](mixed-listener-startup.patch) reports bind errors and publishes the mixed port only after both TCP and UDP listeners start.

[`provider-commit-guard.patch`](provider-commit-guard.patch) lets SlClash check the provider generation after a manual download and before applying the response. A concurrent successful refresh or side load of the same provider also supersedes the pending response. Subscription and ETag updates wait for successful loading. A rejected update leaves the file, ETag, subscription information, timestamps, callbacks and retry state unchanged. Automatic pulls continue to use Mihomo's regular update path.

[`https-redirect-guard.patch`](https-redirect-guard.patch) blocks redirects from HTTPS to less secure schemes for Mihomo downloads, including providers and Geo databases. On an origin change it drops incoming headers and the referrer, then uses the configured global user agent. Explicit HTTP sources and the existing ten-request limit remain supported.

[`provider-observation.patch`](provider-observation.patch) gives the Android Beta process a receipt for each scheduled proxy or rule provider refresh attempt, including retries. Only the consent generation and success flag cross the bridge. Manual updates, initial reads, filesystem callbacks and superseded attempts are excluded. This patch follows the provider commit guard.

[`tailscale-managed-login.patch`](tailscale-managed-login.patch) adds a managed constructor, local status query, and local Disco ping (`ManagedPing`) for the app-owned Tailscale instance, keeps `DialerProxy` scoped to TCP control/DERP dials while keeping UDP WireGuard P2P sockets direct, wires Android `netns.SetAndroidProtectFunc` to the runtime VPN socket hook, and forwards Android default-route updates and network handover signals to active `tsnet` instances (`netmon` default interface/gateway + `InjectEvent`, `magicsock.Rebind`/`ReSTUN` on active-network handovers, and pending handover replay after startup). It silences both tsnet log callbacks before DNS registration. The unmodified constructor emits interactive sign-in URLs to every log subscriber even at silent level. Subscription nodes retain the upstream constructor. Run `TestManagedLoginLogIsolation`, `TestTailscaleDefaultRouteUpdateAndDedup`, `TestTailscaleNetworkNotifyRegistryAndClosedSafety`, `TestTailscalePendingLinkChangeAndDialerProxyIsolation`, `TestManagedPingRejectsUnmanaged` with `with_gvisor` and the [wrapper checks](../../home_account_test.go) on every upgrade.

The Android build and the [Mihomo update workflow](../../../.github/workflows/mihomo-core-update.yml) apply these patches. See the [core validation script](../../../scripts/validate_mihomo_core.sh) for the corresponding tests.

The [patch loader](../../../plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart) defines the application order. Run `python3 scripts/check_repo_health.py` from the repository root to verify the reviewed filenames, digests and their order. Follow the [Go validation sequence](../../README.md#配置验证) in a separate checkout before changing the pinned submodule.

## When to retire a patch

Use [the upgrade procedure](../../../docs/mihomo-upgrade.md) before refreshing a patch. Reproduce each gap against an unmodified official checkout. Prefer a public API or wrapper over maintaining an alternative core implementation. Keep independent tests after retirement.

| Patch | Remaining requirement and exit condition |
| --- | --- |
| proxy-only-traffic | The manager exposes totals and live trackers. Retire when a public counter includes completed proxied flows and excludes direct and compatible traffic. |
| vpn-runtime-hooks | Retire when the Android service can publish and clear callbacks safely and a prepared socket keeps a stable callback through dial and listen. |
| anytls-network-handover | Retire when a path change invalidates idle and late sessions without closing existing streams. Idle timeouts alone cannot establish network identity. |
| protocol-network-handover | Review each pool independently. Remove a protocol when its public retirement hook prevents reuse across paths and permits active flows to drain. XHTTP uses official selection, expiry and capacity logic. A network change exhausts the old leases and starts an empty pool. |
| dial-budget | Retire when retries honor cancellation, close late sockets and bound lazy handshakes without truncating an established stream. |
| dns-network-handover | Official singleflight reset handles waiting queries. Keep the cache write guard until the [late-answer test](../../configfixture/dns_reset_test.go) also passes upstream. Review Android server publication and active DoH, DoT and DoQ retirement separately. |
| mixed-listener-startup | Retire when the official mixed listener reports TCP and UDP bind failures and publishes the port only after both succeed. |
| provider-commit-guard | Move to the wrapper when a public pre-commit hook covers the response, metadata, file and retry state atomically across manual and scheduled updates. |
| https-redirect-guard | Retire only after official downloads reject HTTPS downgrade, strip cross-origin credentials and preserve legitimate redirects in loopback tests. |
| provider-observation | Retire when official callbacks identify each scheduled attempt including retries, without requiring raw provider details or counting manual updates. |
| tailscale-managed-login | Retire when the public adapter can start without traffic, provide private interactive login, status (including subnet routes and peers), and local Disco ping, prevent both log sinks from receiving managed authorization URLs, keep `DialerProxy` limited to TCP control/DERP while keeping UDP P2P direct, protect Android `netns` raw sockets, and refresh Android `netmon` default-route and `magicsock` state on physical network handovers (including handovers arriving during startup). Keep the isolation, handover, and session tests. |
