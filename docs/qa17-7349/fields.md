# 运行配置字段索引

对应 Mihomo 子模块 `0455d0d`。运行 `python3 tool/runtime_schema.py --check` 可检查 [字段表](../../lib/services/mihomo_config/runtime_schema.dart) 是否与当前源码一致。升级内核时去掉 `--check` 可重新生成。

## 怎么看

- 表单和 YAML 共用一份草稿。默认跟随订阅，缺项使用规范化或应用补全值。锁定项仅显示或走对应的专用设置。
- “运行”来自同一份配置的内核 General 快照。“解析”来自生效配置的 DNS 解析结构。“提交”只表示能查看提交内容，无法独立证明该选项在 Android 上产生效果。
- 规则、节点协议与监听器的可用字段由具体类型决定。表单提供联合候选，未识别字段仍可按类型编辑。保存前校验无法证明远程资源一定可达。

| 顶层 YAML 键 | 类型 | 最高可核对层级 | 处理方式 |
|---|---|---|---|
| `allow-lan` | bool | 运行 | 默认关闭，显式开启才放行 |
| `authentication` | list | 提交 | 跟随，可覆写 |
| `bind-address` | string | 运行 | 跟随，可覆写 |
| `clash-for-android` | map | 提交 | 跟随，可覆写 |
| `disable-keep-alive` | bool | 提交 | 跟随，可覆写 |
| `dns` | map | 部分解析 | 订阅启用时优先，支持预设。内核 IPv6 关闭限制 AAAA |
| `etag-support` | bool | 提交 | 跟随，可覆写 |
| `experimental` | map | 提交 | 跟随，可覆写 |
| `external-controller` | string | 提交 | 默认关闭，仅允许回环地址 127.0.0.1:9090 |
| `external-controller-cors` | map | 提交 | 跟随，可覆写 |
| `external-controller-pipe` | string | 提交 | 平台管理，清空 |
| `external-controller-routing-mark` | int | 提交 | 跟随，可覆写 |
| `external-controller-tls` | string | 提交 | 平台管理，清空 |
| `external-controller-unix` | string | 提交 | 平台管理，清空 |
| `external-doh-server` | string | 提交 | 跟随，可覆写 |
| `external-ui` | string | 提交 | 平台管理，清空 |
| `external-ui-name` | string | 提交 | 跟随，可覆写 |
| `external-ui-url` | string | 提交 | 平台管理，清空 |
| `find-process-mode` | string | 运行 | 跟随，可覆写 |
| `geo-auto-update` | bool | 运行 | 内核字段。嵌入模式不会自动注册独立程序定时器 |
| `geo-update-interval` | int | 运行 | 内核小时数，与资源页周期分开 |
| `geodata-loader` | string | 运行 | 跟随，可覆写 |
| `geodata-mode` | bool | 运行 | 跟随，可覆写 |
| `geosite-matcher` | string | 运行 | 跟随，可覆写 |
| `geox-url` | map | 提交 | 跟随，可覆写 |
| `global-client-fingerprint` | string | 提交 | 跟随，可覆写 |
| `global-ua` | string | 提交 | 跟随，可覆写 |
| `hosts` | map | 提交 | 跟随，可覆写 |
| `inbound-mptcp` | bool | 运行 | 跟随，可覆写 |
| `inbound-tfo` | bool | 运行 | 跟随，可覆写 |
| `interface-name` | string | 运行 | 平台管理，清空 |
| `iptables` | map | 提交 | 跟随，可覆写 |
| `ipv6` | bool | 运行 | 跟随，可覆写 |
| `keep-alive-idle` | int | 提交 | 跟随，可覆写 |
| `keep-alive-interval` | int | 提交 | 跟随，可覆写 |
| `lan-allowed-ips` | list | 提交 | 跟随，可覆写 |
| `lan-disallowed-ips` | list | 提交 | 跟随，可覆写 |
| `listeners` | list | 提交 | 跟随，可覆写 |
| `log-level` | string | 运行 | 跟随，可覆写 |
| `mixed-port` | int | 运行 | 缺失或为零时在配置内从 7890 向上避让端口 |
| `mode` | string | 运行 | 跟随，可覆写 |
| `ntp` | map | 提交 | 跟随，可覆写 |
| `port` | int | 运行 | 跟随，可覆写 |
| `profile` | map | 提交 | store-selected 由应用管理 |
| `proxies` | list | 提交 | 跟随，可覆写 |
| `proxy-groups` | list | 提交 | 跟随，可覆写 |
| `proxy-providers` | map | 提交 | HTTP 缓存路径由应用管理 |
| `redir-port` | int | 运行 | 跟随，可覆写 |
| `routing-mark` | int | 运行 | 跟随，可覆写 |
| `rule-providers` | map | 提交 | HTTP 缓存路径由应用管理 |
| `rules` | list | 提交 | 跟随，可覆写 |
| `secret` | string | 提交 | 跟随，可覆写 |
| `skip-auth-prefixes` | list | 提交 | 跟随，可覆写 |
| `sniffer` | map | 提交 | 跟随，可覆写 |
| `socks-port` | int | 运行 | 跟随，可覆写 |
| `ss-config` | string | 提交 | 跟随，可覆写 |
| `sub-rules` | map | 提交 | 跟随，可覆写 |
| `tcp-concurrent` | bool | 运行 | 跟随，可覆写 |
| `tls` | map | 提交 | 跟随，可覆写 |
| `tproxy-port` | int | 运行 | 跟随，可覆写 |
| `tuic-server` | map | 提交 | 跟随，可覆写 |
| `tun` | map | 提交 | Android 管理 enable、device、dns-hijack、stack、route-address、auto-route。其他子键保留，实际 VPN 参数另看 Android |
| `tunnels` | list | 提交 | 跟随，可覆写 |
| `unified-delay` | bool | 运行 | 跟随，可覆写 |
| `vmess-config` | string | 提交 | 跟随，可覆写 |

可核对解析值的 DNS 子键包括 `cache-algorithm`、`cache-max-size`、`enable`、`enhanced-mode`、`fake-ip-ttl`、`ipv6`、`ipv6-timeout`、`listen`、`prefer-h3`、`use-hosts`、`use-system-hosts`。

## 嵌套字段

以下是表单的候选路径，`*` 表示列表元素或动态名称。数量按路径统计，同名字段可能出现在多个协议。

| 路径 | 候选数 | 子键 |
|---|---:|---|
| `clash-for-android` | 2 | `append-system-dns`、`ui-subtitle-pattern` |
| `dns` | 27 | `cache-algorithm`、`cache-max-size`、`default-nameserver`、`direct-nameserver`、`direct-nameserver-follow-policy`、`enable`、`enhanced-mode`、`fake-ip-filter`、`fake-ip-filter-mode`、`fake-ip-range`、`fake-ip-range6`、`fake-ip-ttl`、`fallback`、`fallback-filter`、`fallback-lazy-query`、`ipv6`、`ipv6-timeout`、`listen`、`listen-routing-mark`、`nameserver`、`nameserver-policy`、`prefer-h3`、`proxy-server-nameserver`、`proxy-server-nameserver-policy`、`respect-rules`、`use-hosts`、`use-system-hosts` |
| `dns/fallback-filter` | 5 | `domain`、`geoip`、`geoip-code`、`geosite`、`ipcidr` |
| `experimental` | 4 | `dialer-ip4p-convert`、`fingerprints`、`quic-go-disable-ecn`、`quic-go-disable-gso` |
| `external-controller-cors` | 2 | `allow-origins`、`allow-private-network` |
| `geox-url` | 4 | `asn`、`geoip`、`geosite`、`mmdb` |
| `iptables` | 4 | `bypass`、`dns-redirect`、`enable`、`inbound-interface` |
| `listeners/*` | 141 | `aead-method`、`allow-insecure`、`alpn`、`authentication-timeout`、`auto-detect-interface`、`auto-redirect`、`auto-redirect-input-mark`、`auto-redirect-iproute2-fallback-rule-index`、`auto-redirect-output-mark`、`auto-route`、`bbr-profile`、`certificate`、`cipher`、`client-auth-cert`、`client-auth-type`、`congestion-controller`、`custom-table`、`custom-tables`、`cwnd`、`decryption`、`device`、`disable-http-mask`、`disable-icmp-forwarding`、`disable-mtu-discovery`、`dns-hijack`、`dns-mode`、`down`、`ech-key`、`enable-pure-downlink`、`endpoint-independent-nat`、`exclude-dst-port`、`exclude-dst-port-range`、`exclude-interface`、`exclude-mac-address`、`exclude-package`、`exclude-src-port`、`exclude-src-port-range`、`exclude-uid`、`exclude-uid-range`、`fallback`、`file-descriptor`、`grpc-service-name`、`gso`、`gso-max-size`、`handshake-timeout`、`http-mask-mode`、`httpmask`、`icmp-timeout`、`ignore-client-bandwidth`、`include-android-user`、`include-interface`、`include-mac-address`、`include-package`、`include-uid`、`include-uid-range`、`inet4-address`、`inet4-route-address`、`inet4-route-exclude-address`、`inet6-address`、`inet6-route-address`、`inet6-route-exclude-address`、`initial-connection-receive-window`、`initial-stream-receive-window`、`iproute2-rule-index`、`iproute2-table-index`、`jls-config`、`jls-upstream`、`kcp-tun`、`key`、`listen`、`loopback-address`、`masquerade`、`max-connection-receive-window`、`max-datagram-frame-size`、`max-idle-time`、`max-realms`、`max-realms-per-ip`、`max-stream-receive-window`、`max-udp-relay-packet-size`、`mekya-config`、`mkcp-config`、`mode`、`mtu`、`mux-option`、`name`、`network`、`obfs`、`obfs-max-packet-size`、`obfs-min-packet-size`、`obfs-opts`、`obfs-password`、`padding-max`、`padding-min`、`padding-scheme`、`password`、`path-root`、`port`、`private-key`、`processors-per-channel`、`proxy`、`psk`、`quic-versions`、`reality-config`、`realm-name-pattern`、`realm-opts`、`recv-window`、`recv-window-conn`、`recvmsgx`、`res-tls`、`route-address`、`route-address-set`、`route-exclude-address`、`route-exclude-address-set`、`routing-mark`、`rule`、`sendmsgx`、`shadow-tls`、`simple-obfs`、`ss-option`、`stack`、`strict-route`、`table-type`、`target`、`tcp-idle-timeout`、`tlsmirror-config`、`token`、`traffic-pattern`、`transport`、`trusted-proxy-header`、`type`、`udp`、`udp-mtu`、`udp-timeout`、`up`、`user-hint-is-mandatory`、`username`、`users`、`version`、`ws-path`、`xhttp-config`、`zero-rtt` |
| `listeners/*/httpmask` | 3 | `disable`、`mode`、`path-root` |
| `listeners/*/jls-config` | 7 | `alpn`、`dest`、`enable`、`proxy`、`rate-limit`、`sni`、`users` |
| `listeners/*/jls-config/users/*` | 2 | `password`、`username` |
| `listeners/*/jls-upstream` | 4 | `addr`、`proxy`、`rate-limit`、`sni` |
| `listeners/*/kcp-tun` | 26 | `acknodelay`、`autoexpire`、`conn`、`crypt`、`datashard`、`dscp`、`enable`、`framesize`、`interval`、`keepalive`、`key`、`mode`、`mtu`、`nc`、`nocomp`、`nodelay`、`parityshard`、`ratelimit`、`rcvwnd`、`resend`、`scavengettl`、`smuxbuf`、`smuxver`、`sndwnd`、`sockbuf`、`streambuf` |
| `listeners/*/mekya-config` | 11 | `enable`、`h2-pool-size`、`kcp`、`max-request-size`、`max-simultaneous-write-connection`、`max-write-delay`、`max-write-duration-ms`、`max-write-size`、`packet-writing-buffer`、`polling-interval-initial`、`url` |
| `listeners/*/mekya-config/kcp` | 10 | `congestion`、`downlink-capacity`、`enable`、`header`、`mtu`、`read-buffer`、`seed`、`tti`、`uplink-capacity`、`write-buffer` |
| `listeners/*/mkcp-config` | 10 | `congestion`、`downlink-capacity`、`enable`、`header`、`mtu`、`read-buffer`、`seed`、`tti`、`uplink-capacity`、`write-buffer` |
| `listeners/*/mux-option` | 2 | `brutal`、`padding` |
| `listeners/*/mux-option/brutal` | 3 | `down`、`enabled`、`up` |
| `listeners/*/reality-config` | 8 | `dest`、`limit-fallback-download`、`limit-fallback-upload`、`max-time-difference`、`private-key`、`proxy`、`server-names`、`short-id` |
| `listeners/*/reality-config/limit-fallback-download` | 3 | `after-bytes`、`burst-bytes-per-sec`、`bytes-per-sec` |
| `listeners/*/reality-config/limit-fallback-upload` | 3 | `after-bytes`、`burst-bytes-per-sec`、`bytes-per-sec` |
| `listeners/*/realm-opts` | 13 | `alpn`、`certificate`、`enable`、`fingerprint`、`name-cert-verify`、`private-key`、`proxy`、`realm-id`、`server-url`、`skip-cert-verify`、`sni`、`stun-servers`、`token` |
| `listeners/*/res-tls` | 7 | `dest`、`enable`、`min-record-len`、`password`、`proxy`、`rate-limit`、`restls-script` |
| `listeners/*/shadow-tls` | 8 | `enable`、`handshake`、`handshake-for-server-name`、`password`、`strict-mode`、`users`、`version`、`wildcard-sni` |
| `listeners/*/shadow-tls/handshake` | 2 | `dest`、`proxy` |
| `listeners/*/shadow-tls/handshake-for-server-name/*` | 2 | `dest`、`proxy` |
| `listeners/*/shadow-tls/users/*` | 2 | `name`、`password` |
| `listeners/*/simple-obfs` | 2 | `enable`、`mode` |
| `listeners/*/ss-option` | 3 | `enabled`、`method`、`password` |
| `listeners/*/tlsmirror-config` | 8 | `connection-enrolment`、`defer-instance-derived-write-time`、`dest`、`explicit-nonce-ciphersuites`、`primary-key`、`proxy`、`sequence-watermarking-enabled`、`transport-layer-padding` |
| `listeners/*/tlsmirror-config/connection-enrolment` | 2 | `primary-egress-outbound`、`primary-ingress-outbound` |
| `listeners/*/tlsmirror-config/defer-instance-derived-write-time` | 2 | `base-nanoseconds`、`uniform-random-multiplier-nanoseconds` |
| `listeners/*/tlsmirror-config/transport-layer-padding` | 1 | `enabled` |
| `listeners/*/users/*` | 5 | `alterId`、`flow`、`password`、`username`、`uuid` |
| `listeners/*/xhttp-config` | 21 | `host`、`mode`、`no-sse-header`、`path`、`sc-max-buffered-posts`、`sc-max-each-post-bytes`、`sc-stream-up-server-secs`、`seq-key`、`seq-placement`、`session-key`、`session-placement`、`uplink-chunk-size`、`uplink-data-key`、`uplink-data-placement`、`uplink-http-method`、`x-padding-bytes`、`x-padding-header`、`x-padding-key`、`x-padding-method`、`x-padding-obfs-mode`、`x-padding-placement` |
| `ntp` | 6 | `dialer-proxy`、`enable`、`interval`、`port`、`server`、`write-to-system` |
| `profile` | 2 | `store-fake-ip`、`store-selected` |
| `proxies/*` | 219 | `accept-dns`、`accept-routes`、`aead-method`、`alpn`、`alterId`、`amnezia-wg-option`、`auth`、`auth-key`、`auth-str`、`authenticated-length`、`bbr-profile`、`brutal-opts`、`ca`、`cert`、`certificate`、`cipher`、`client-fingerprint`、`client-metadata`、`comp-lzo`、`congestion-controller`、`control-url`、`custom-table`、`custom-tables`、`cwnd`、`data-ciphers`、`data-ciphers-fallback`、`dev`、`dhcp`、`dialer-proxy`、`disable-kcp-input`、`disable-mtu-discovery`、`disable-p2p`、`disable-quic-input`、`disable-reuse`、`disable-sni`、`dns`、`down`、`down-speed`、`ech-opts`、`enable-encryption`、`enable-exit-node`、`enable-kcp-proxy`、`enable-pure-downlink`、`enable-quic-proxy`、`enabled`、`encrypted-hello`、`encryption`、`encryption-algorithm`、`ephemeral`、`exit-node`、`exit-node-allow-lan-access`、`exit-nodes`、`fast-open`、`fingerprint`、`flow`、`forward`、`global-padding`、`grpc-opts`、`h2-opts`、`handshake-mode`、`handshake-timeout`、`headers`、`health-check`、`heartbeat-interval`、`hop-interval`、`host-key`、`host-key-algorithms`、`hostname`、`http-mask`、`http-mask-host`、`http-mask-mode`、`http-mask-multiplex`、`http-mask-tls`、`http-opts`、`httpmask`、`identity-secret`、`idle-session-check-interval`、`idle-session-timeout`、`initial-connection-receive-window`、`initial-stream-receive-window`、`instance-name`、`interface-name`、`ip`、`ip-stack`、`ip-version`、`ipv4`、`ipv6`、`jls-opts`、`keep-alive-interval`、`key`、`key-direction`、`latency-first`、`listeners`、`local-private-key`、`local-public-key`、`low-bandwidth`、`mapped-listeners`、`max-connection-receive-window`、`max-connections`、`max-datagram-frame-size`、`max-open-streams`、`max-stream-receive-window`、`max-streams`、`max-udp-relay-packet-size`、`mekya-opts`、`min-idle-session`、`min-streams`、`mkcp-opts`、`mode`、`mptcp`、`mtu`、`multiplex`、`multiplexing`、`mux`、`name`、`name-cert-verify`、`network`、`network-name`、`network-secret`、`no-listener`、`obfs`、`obfs-max-packet-size`、`obfs-min-packet-size`、`obfs-opts`、`obfs-param`、`obfs-password`、`obfs-protocol`、`only-tcp`、`orbit`、`packet-addr`、`packet-encoding`、`padding`、`padding-max`、`padding-min`、`password`、`path-root`、`peer-info`、`peers`、`persistent-keepalive`、`physical-mtu`、`ping`、`ping-restart`、`planet`、`plugin`、`plugin-opts`、`port`、`port-range`、`ports`、`primary-port`、`private-key`、`private-key-passphrase`、`private-mode`、`proto`、`protocol`、`protocol-param`、`proxy-networks`、`psk`、`public-key`、`quic`、`quic-versions`、`reality-opts`、`realm-opts`、`recv-window`、`recv-window-conn`、`reduce-rtt`、`refresh-server-ip-interval`、`remote-dns-resolve`、`remote-trace-level`、`remote-trace-target`、`request-timeout`、`restls-opts`、`reuse`、`routing-mark`、`secondary-port`、`secure-mode`、`server`、`servername`、`shadow-tls-opts`、`skip-cert-verify`、`sni`、`ss-opts`、`state-dir`、`statistic`、`table-type`、`target-rematch-name`、`target-sub-rule`、`tcp-fallback-mode`、`tcp-fallback-relay`、`tfo`、`tld-dns-zone`、`tls`、`tls-auth`、`tls-crypt`、`tls-crypt-v2`、`tlsmirror-opts`、`token`、`traffic-pattern`、`tran-window`、`transport`、`type`、`udp`、`udp-mtu`、`udp-over-stream`、`udp-over-stream-version`、`udp-over-tcp`、`udp-over-tcp-version`、`udp-relay-mode`、`up`、`up-speed`、`uri`、`username`、`uuid`、`version`、`workers`、`ws-headers`、`ws-opts`、`xhttp-opts`、`xudp`、`zero-rtt` |
| `proxies/*/amnezia-wg-option` | 30 | `content-padding-addition`、`disable-cookies`、`h1`、`h2`、`h3`、`h4`、`header-protection-key`、`i1`、`i2`、`i3`、`i4`、`i5`、`itime`、`j1`、`j2`、`j3`、`jc`、`jmax`、`jmin`、`keepalive-timeout`、`max-handshake-attempts`、`random-trailers`、`reject-after-time`、`rekey-after-time`、`rekey-timeout`、`s1`、`s2`、`s3`、`s4`、`version` |
| `proxies/*/brutal-opts` | 3 | `down`、`enabled`、`up` |
| `proxies/*/ech-opts` | 3 | `config`、`enable`、`query-server-name` |
| `proxies/*/grpc-opts` | 6 | `grpc-service-name`、`grpc-user-agent`、`max-connections`、`max-streams`、`min-streams`、`ping-interval` |
| `proxies/*/h2-opts` | 2 | `host`、`path` |
| `proxies/*/http-opts` | 3 | `headers`、`method`、`path` |
| `proxies/*/httpmask` | 6 | `disable`、`host`、`mode`、`multiplex`、`path-root`、`tls` |
| `proxies/*/ip-stack` | 2 | `congestion-controller`、`mode` |
| `proxies/*/jls-opts` | 2 | `password`、`username` |
| `proxies/*/mekya-opts` | 10 | `h2-pool-size`、`kcp`、`max-request-size`、`max-simultaneous-write-connection`、`max-write-delay`、`max-write-duration-ms`、`max-write-size`、`packet-writing-buffer`、`polling-interval-initial`、`url` |
| `proxies/*/mekya-opts/kcp` | 9 | `congestion`、`downlink-capacity`、`header`、`mtu`、`read-buffer`、`seed`、`tti`、`uplink-capacity`、`write-buffer` |
| `proxies/*/mkcp-opts` | 9 | `congestion`、`downlink-capacity`、`header`、`mtu`、`read-buffer`、`seed`、`tti`、`uplink-capacity`、`write-buffer` |
| `proxies/*/orbit/*` | 2 | `seed`、`world` |
| `proxies/*/peers/*` | 6 | `allowed-ips`、`port`、`pre-shared-key`、`public-key`、`reserved`、`server` |
| `proxies/*/plugin-opts` | 45 | `acknodelay`、`alpn`、`autoexpire`、`certificate`、`conn`、`crypt`、`datashard`、`dscp`、`ech-opts`、`fingerprint`、`force-tls12`、`framesize`、`headers`、`host`、`interval`、`keepalive`、`key`、`mode`、`mtu`、`mux`、`name-cert-verify`、`nc`、`nocomp`、`nodelay`、`parityshard`、`password`、`path`、`private-key`、`ratelimit`、`rcvwnd`、`resend`、`restls-script`、`scavengettl`、`skip-cert-verify`、`smuxbuf`、`smuxver`、`sndwnd`、`sockbuf`、`streambuf`、`tls`、`username`、`v2ray-http-upgrade`、`v2ray-http-upgrade-fast-open`、`version`、`version-hint` |
| `proxies/*/plugin-opts/ech-opts` | 3 | `config`、`enable`、`query-server-name` |
| `proxies/*/reality-opts` | 3 | `public-key`、`short-id`、`support-x25519mlkem768` |
| `proxies/*/realm-opts` | 12 | `alpn`、`certificate`、`enable`、`fingerprint`、`name-cert-verify`、`private-key`、`realm-id`、`server-url`、`skip-cert-verify`、`sni`、`stun-servers`、`token` |
| `proxies/*/restls-opts` | 3 | `password`、`restls-script`、`version-hint` |
| `proxies/*/shadow-tls-opts` | 2 | `password`、`version` |
| `proxies/*/ss-opts` | 3 | `enabled`、`method`、`password` |
| `proxies/*/tlsmirror-opts` | 7 | `connection-enrolment`、`defer-instance-derived-write-time`、`embedded-traffic-generator`、`explicit-nonce-ciphersuites`、`primary-key`、`sequence-watermarking-enabled`、`transport-layer-padding` |
| `proxies/*/tlsmirror-opts/connection-enrolment` | 2 | `primary-egress-outbound`、`primary-ingress-outbound` |
| `proxies/*/tlsmirror-opts/defer-instance-derived-write-time` | 2 | `base-nanoseconds`、`uniform-random-multiplier-nanoseconds` |
| `proxies/*/tlsmirror-opts/embedded-traffic-generator` | 1 | `steps` |
| `proxies/*/tlsmirror-opts/embedded-traffic-generator/steps/*` | 10 | `connection-ready`、`connection-recall-exit`、`h2-do-not-wait-for-download-finish`、`headers`、`host`、`method`、`name`、`next-step`、`path`、`wait-time` |
| `proxies/*/tlsmirror-opts/embedded-traffic-generator/steps/*/headers/*` | 3 | `name`、`value`、`values` |
| `proxies/*/tlsmirror-opts/embedded-traffic-generator/steps/*/next-step/*` | 2 | `goto-location`、`weight` |
| `proxies/*/tlsmirror-opts/embedded-traffic-generator/steps/*/wait-time` | 2 | `base-nanoseconds`、`uniform-random-multiplier-nanoseconds` |
| `proxies/*/tlsmirror-opts/transport-layer-padding` | 1 | `enabled` |
| `proxies/*/ws-opts` | 6 | `early-data-header-name`、`headers`、`max-early-data`、`path`、`v2ray-http-upgrade`、`v2ray-http-upgrade-fast-open` |
| `proxies/*/xhttp-opts` | 25 | `download-settings`、`headers`、`host`、`mode`、`no-grpc-header`、`path`、`reuse-settings`、`sc-max-each-post-bytes`、`sc-min-posts-interval-ms`、`seq-key`、`seq-placement`、`session-key`、`session-length`、`session-placement`、`session-table`、`uplink-chunk-size`、`uplink-data-key`、`uplink-data-placement`、`uplink-http-method`、`x-padding-bytes`、`x-padding-header`、`x-padding-key`、`x-padding-method`、`x-padding-obfs-mode`、`x-padding-placement` |
| `proxies/*/xhttp-opts/download-settings` | 20 | `alpn`、`certificate`、`client-fingerprint`、`ech-opts`、`fingerprint`、`headers`、`host`、`jls-opts`、`name-cert-verify`、`path`、`port`、`private-key`、`reality-opts`、`restls-opts`、`reuse-settings`、`server`、`servername`、`shadow-tls-opts`、`skip-cert-verify`、`tls` |
| `proxies/*/xhttp-opts/download-settings/ech-opts` | 3 | `config`、`enable`、`query-server-name` |
| `proxies/*/xhttp-opts/download-settings/jls-opts` | 2 | `password`、`username` |
| `proxies/*/xhttp-opts/download-settings/reality-opts` | 3 | `public-key`、`short-id`、`support-x25519mlkem768` |
| `proxies/*/xhttp-opts/download-settings/restls-opts` | 3 | `password`、`restls-script`、`version-hint` |
| `proxies/*/xhttp-opts/download-settings/reuse-settings` | 6 | `c-max-reuse-times`、`h-keep-alive-period`、`h-max-request-times`、`h-max-reusable-secs`、`max-concurrency`、`max-connections` |
| `proxies/*/xhttp-opts/download-settings/shadow-tls-opts` | 2 | `password`、`version` |
| `proxies/*/xhttp-opts/reuse-settings` | 6 | `c-max-reuse-times`、`h-keep-alive-period`、`h-max-request-times`、`h-max-reusable-secs`、`max-concurrency`、`max-connections` |
| `proxy-groups/*` | 24 | `default-selected`、`disable-udp`、`empty-fallback`、`exclude-filter`、`exclude-type`、`expected-status`、`filter`、`hash-key`、`hidden`、`icon`、`include-all`、`include-all-providers`、`include-all-proxies`、`interval`、`lazy`、`max-failed-times`、`name`、`proxies`、`strategy`、`timeout`、`tolerance`、`type`、`url`、`use` |
| `proxy-providers/*` | 15 | `age-secret-key`、`dialer-proxy`、`exclude-filter`、`exclude-type`、`filter`、`header`、`health-check`、`interval`、`override`、`path`、`payload`、`proxy`、`size-limit`、`type`、`url` |
| `proxy-providers/*/health-check` | 6 | `enable`、`expected-status`、`interval`、`lazy`、`timeout`、`url` |
| `proxy-providers/*/override` | 16 | `additional-prefix`、`additional-suffix`、`dialer-proxy`、`down`、`interface-name`、`ip-version`、`mptcp`、`name-cert-verify`、`override-expr`、`proxy-name`、`routing-mark`、`skip-cert-verify`、`tfo`、`udp`、`udp-over-tcp`、`up` |
| `proxy-providers/*/override/proxy-name/*` | 2 | `pattern`、`target` |
| `rule-providers/*` | 11 | `behavior`、`format`、`header`、`interval`、`path`、`path-in-bundle`、`payload`、`proxy`、`size-limit`、`type`、`url` |
| `sniffer` | 11 | `enable`、`force-dns-mapping`、`force-domain`、`override-destination`、`parse-pure-ip`、`port-whitelist`、`skip-domain`、`skip-dst-address`、`skip-src-address`、`sniff`、`sniffing` |
| `sniffer/sniff/*` | 2 | `override-destination`、`ports` |
| `tls` | 6 | `certificate`、`client-auth-cert`、`client-auth-type`、`custom-certifactes`、`ech-key`、`private-key` |
| `tuic-server` | 12 | `alpn`、`authentication-timeout`、`certificate`、`congestion-controller`、`cwnd`、`enable`、`listen`、`max-idle-time`、`max-udp-relay-packet-size`、`private-key`、`token`、`users` |
| `tun` | 51 | `auto-detect-interface`、`auto-redirect`、`auto-redirect-input-mark`、`auto-redirect-iproute2-fallback-rule-index`、`auto-redirect-output-mark`、`auto-route`、`congestion-controller`、`device`、`disable-icmp-forwarding`、`dns-hijack`、`dns-mode`、`enable`、`endpoint-independent-nat`、`exclude-dst-port`、`exclude-dst-port-range`、`exclude-interface`、`exclude-mac-address`、`exclude-package`、`exclude-src-port`、`exclude-src-port-range`、`exclude-uid`、`exclude-uid-range`、`file-descriptor`、`gso`、`gso-max-size`、`icmp-timeout`、`include-android-user`、`include-interface`、`include-mac-address`、`include-package`、`include-uid`、`include-uid-range`、`inet4-route-address`、`inet4-route-exclude-address`、`inet6-address`、`inet6-route-address`、`inet6-route-exclude-address`、`iproute2-rule-index`、`iproute2-table-index`、`loopback-address`、`mtu`、`processors-per-channel`、`recvmsgx`、`route-address`、`route-address-set`、`route-exclude-address`、`route-exclude-address-set`、`sendmsgx`、`stack`、`strict-route`、`udp-timeout` |
