# Android VPN 接管参数

订阅的 Mihomo 配置与 Android 建立的 VPN 文件描述符分别有自己的输入。排查时要同时核对生成的 YAML、应用传入的 VpnOptions、Android Builder 和 Go 启动监听器的选项。

| 项目 | 生成的 YAML | Android 实际接管路径 |
|---|---|---|
| MTU | 保留源配置的 `tun.mtu` | Builder 和 Go 文件描述符监听器均使用 9000 |
| DNS 模式 | 保留 `tun.dns-mode`，兼容 `native`、`hijack`、`disabled` | Go 文件描述符监听器的 `DNSMode` 为空字符串。应用单独传入 53 端口劫持地址，旧 `dnsHijacking` 字段不改变此策略 |
| 栈和路由 | 应用持有 `enable`、`device`、`stack`、`dns-hijack`、`route-address`、`auto-route` | 使用应用选定的栈。Android 按地址族设置路由，已启用的族没有指定路由时使用该族默认路由。Go 对该描述符关闭自动路由和接口自动检测 |
| IPv6 | 内核 IPv6 设置限制 AAAA 查询 | VPN 总是建立 IPv4 地址，按生效 YAML 顶层布尔值 `ipv6` 决定是否增加 IPv6 地址、路由与 DNS。缺少规范值才回退到保存的 `vpnProps.ipv6`。嵌套的 `dns.ipv6` 不决定网卡地址族。物理上行网络可以单独是纯 IPv6 |

Android 为 IPv4 分配 `172.19.0.1/30`，DNS 为 `172.19.0.2`。启用双栈后增加 `fdfe:dcba:9876::1/126` 和 DNS `fdfe:dcba:9876::2`。Go 在对应地址族同时收到通配地址与 VPN DNS 地址，均使用端口 53。物理网络提供的系统解析器列表走另一条更新路径。

实现入口为 [Dart 设置](../lib/services/settings/settings_contract.dart)、[AndroidTunPlan](../android/service/src/main/java/com/follow/clash/service/models/VpnOptions.kt) 和 [Go 文件描述符选项](../core/tun/options.go)。调整这些策略时应一起验证 Android 和 Go 选项，并保留源配置字段。宿主机可对照 [Dart 契约测试](../test/settings/settings_contract_test.dart)、[Android 地址族测试](../android/service/src/test/java/com/follow/clash/service/models/AndroidTunPlanTest.kt)和 [Go 选项测试](../core/tun/options_test.go)检查参数与源配置解析。设备实际接管、路径 MTU、系统解析请求、IPv6 出站及换网表现需要独立的真机测试。
