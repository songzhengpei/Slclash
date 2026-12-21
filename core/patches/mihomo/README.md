# Mihomo patches

[`proxy-only-traffic.patch`](proxy-only-traffic.patch) adds separate upload and download counters for proxied traffic while retaining the existing totals. It excludes direct and compatible outbounds from the proxy counters.

[`udp-payload.patch`](udp-payload.patch) caps UDP upload counters at the submitted payload length when a stream adapter reports additional framing bytes. The adapter result and error are preserved. It follows the proxy traffic patch.

[`udp-inbound-address.patch`](udp-inbound-address.patch) carries the actual listener address into VMess and VLESS XUDP and Sudoku UDP packets so IN-PORT can match. Peer and destination addresses keep their own meaning.

[`group-selection.patch`](group-selection.patch) invalidates URL-test results on provider version changes. An unchanged member retains its tolerance history. A replacement object with the same name cannot inherit the old endpoint. Automatic refreshes can happen entirely inside Mihomo, so invalidating only after an app-initiated request misses them. The patch also synchronizes manual selections, failure counters and provider health-check batches. Recheck [concurrent refresh and selection](../../providerbridge/group_snapshot_test.go) with the race detector and [new connections through all four group types](../../runtime_route_test.go) on upgrades.

[`vpn-runtime-hooks.patch`](vpn-runtime-hooks.patch) lets Android publish its VPN socket and application lookup callbacks safely. A socket keeps the callback selected when its dial or listen operation was prepared.

[`anytls-network-handover.patch`](anytls-network-handover.patch) retires AnyTLS transports from the previous Android network. An active stream may finish on its existing transport. A later stream will only reuse a session from the current network generation.

[`protocol-network-handover.patch`](protocol-network-handover.patch) extends reuse isolation to Hysteria, Hysteria2, TUIC, gRPC, XHTTP XMUX, generic SMUX, SSH, Mekya, reusable Snell sessions, Shadowsocks kcptun, ShadowQUIC, TrustTunnel, Mieru, and Sudoku reuse modes. New flows can open on the new network while old flows finish.

[`dial-budget.patch`](dial-budget.patch) propagates DNS request cancellation through routing and bounds dial retries and lazy TCP handshakes by the existing dial timeout.

[`dns-network-handover.patch`](dns-network-handover.patch) isolates DNS caches, in-flight lookups, and DoH, DoT, and DoQ transports across outbound network changes.

[`mixed-listener-startup.patch`](mixed-listener-startup.patch) reports bind errors and publishes the mixed port only after both TCP and UDP listeners start.

[`provider-commit-guard.patch`](provider-commit-guard.patch) lets SlClash check the provider generation after a manual download and before applying the response. A concurrent successful refresh or side load of the same provider also supersedes the pending response. Subscription and ETag updates wait for successful loading. A rejected update leaves the file, ETag, subscription information, timestamps, callbacks and retry state unchanged. Automatic pulls continue to use Mihomo's regular update path.

[`https-redirect-guard.patch`](https-redirect-guard.patch) blocks redirects from HTTPS to less secure schemes for Mihomo downloads, including providers and Geo databases. On an origin change it drops incoming headers and the referrer, then uses the configured global user agent. Explicit HTTP sources and the existing ten-request limit remain supported.

[`provider-observation.patch`](provider-observation.patch) gives the Android Beta process a receipt for each scheduled proxy or rule provider refresh attempt, including retries. Only the consent generation and success flag cross the bridge. Manual updates, initial reads, filesystem callbacks and superseded attempts are excluded. This patch follows the provider commit guard.

[`rule-snapshot.patch`](rule-snapshot.patch) publishes a complete rule strategy atomically on refresh. Traffic matching, count queries and API serialization can overlap automatic refreshes outside the app lock. The pinned code races under `go test -race ./providerbridge -run TestRuleSnapshotDuringRefresh`. This patch keeps parsing, empty lists, rule order and failure handling unchanged.

[`fake-ip-pool-scope.patch`](fake-ip-pool-scope.patch) prevents DNS replies and reverse mappings from using addresses outside the active pool. Mihomo clones pools and opens the shared cache while preparing a new configuration, before an app-level cleanup would be safe. Candidate creation is read-only. Memory reuse requires matching allocation bounds. Persistent records use masked prefix sub-buckets within the existing address family. A cache miss rechecks and commits both directions and the cursor in one transaction. Unscoped entries have no trustworthy prefix, so the first run starts cold and leaves the older cache intact. An explicit family flush clears all its scopes. A failed allocation returns DNS SERVFAIL without invalidating old mappings. Run `go test -race ./component/fakeip` and the wrapper's `TestRuntimeConsumers` to check switching, persistence and reloads.

[`ntp-ownership.patch`](ntp-ownership.patch) prevents an old UDP response or service shutdown from overwriting the replacement clock. Cancellation alone does not invalidate a pending reply. The service checks ownership under the replacement lock and clears the previous offset on replacement or disable. Status exposes only activation, response and system-write failure flags. The wrapper's `TestRuntimeConsumers` drives two loopback servers in reverse reply order with system clock writes disabled.

[`legacy-bind.patch`](legacy-bind.patch) shares the app's existing named-listener socket reservation code with the legacy listener constructors. A failed TCP bind had left a live UDP worker before the constructor returned, beyond the reach of wrapper cleanup. VMess stops its service on startup failure. Unchanged TUIC requests retain the listener even when its effective datagram limit differs from the requested one.

[`embedded-controller.patch`](embedded-controller.patch) exposes the existing private HTTP router and socket binding to the app. The app must verify ownership before acknowledgement and defer Serve until dependencies pass. The global background start function in the pinned dependency supports neither.

[`atomic-access.patch`](atomic-access.patch) publishes immutable inbound prefix lists together and synchronizes the authentication store and log threshold with background readers. [`atomic-resolver.patch`](atomic-resolver.patch) publishes resolver roles, service, mapper and hosts together. The wrapper lock cannot protect readers in the pinned dependency. Run [the host reload race test](../../../scripts/test_runtime_reload_race.sh) after patching.

The Android build and the [Mihomo update workflow](../../../.github/workflows/mihomo-core-update.yml) apply these patches. See the [core validation script](../../../scripts/validate_mihomo_core.sh) for the corresponding tests.

The rest of the upgrade checks are documented in the [development guide](../../../docs/development.md).

[`relay-trust.patch`](relay-trust.patch) carries the originating profile's root certificate pool from the GOST Relay adapter into its deferred TCP and UDP TLS handshakes. Without it, an offline check can use the active profile's trust settings. The field is internal to the dialer. Recheck [both directions of a profile switch](../../runtime_relay_test.go) after changing the pinned adapter or transport.
