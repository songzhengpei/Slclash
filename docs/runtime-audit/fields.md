# 字段核对 · 首批

基准为 Mihomo 子模块 `0455d0d` 的 `config.DefaultRawConfig()` 及 SlClash 的 [PatchClashConfig](../../lib/models/clash_config.dart)、[合成过程](../../lib/common/task.dart) 和 [最终约束](../../lib/services/mihomo_config/runtime_document.dart)。表中写的是当前行为。是否延续不同于 Mihomo 的默认值，留到补全策略阶段用兼容性和移动端证据判定。此次未改动默认网络行为。

|字段|Mihomo 未填时|应用处理及可编辑意图|最高证据与未验项|
|---|---|---|---|
|`ipv6`|开|原文显式值优先，缺失时应用默认关。与 VPN 是否接管 IPv6 分开|General 运行快照。改变本项时确认页列出 DNS 联动，VPN 接管需实机|
|`dns.ipv6`|关|订阅 DNS 启用且不覆写时取订阅。预设或自动补全先形成 DNS。应用全局与当前覆写后，若内核 IPv6 关则最终限制为关，保留开关意图|DNS 解析快照，缺失显示预计。实际请求响应尚未验证|
|`mixed-port`|0|缺失或零从 7890 起避让已识别的配置端口，显式冲突拒绝|General 监听值。未扫描其他应用端口|
|`tcp-concurrent`|关|显式跟随，缺失时应用开|General。缺省差异需评估并发和耗电|
|`unified-delay`|关|显式跟随，缺失时应用开|General。需核对测速口径|
|`log-level`|info|显式跟随，缺失时应用 error|General。需评估诊断可用性|
|`find-process-mode`|strict|显式跟随，缺失时应用 always|General。Android 进程识别另验|
|`keep-alive-interval`|原始零值|显式跟随，缺失时应用 30 秒|新增 General，秒。需复核平台实际计时|
|`keep-alive-idle`|原始零值|保留规范化值和显式覆写|新增 General，秒。零值与未填写分开|
|`disable-keep-alive`|关|保留规范化值和显式覆写|新增 General。与间隔、空闲时间互斥提示待补|
|`etag-support`|开|保留规范化值和显式覆写|新增 General。资源实际命中另验|
|`sniffer.enable`|关|保留嗅探配置，按子字段覆写|新增 tunnel.IsSniffing，覆盖启用标志，不能断言每个协议的嗅探结果|
|`dns.direct-nameserver-follow-policy`|关|原值与预设外字段按合成保留|新增 DNS 解析值，策略实际命中另验|
|`dns.fallback-lazy-query`|关|与备用解析条件共同核对|新增 DNS 解析值，不能据此推断具体请求已走备用解析|
|`dns.listen-routing-mark`|0|保留原值和显式覆写|新增 DNS 解析值，Android 路由效果另验|

[回读白名单](../../core/effective_runtime.go)从 22 个 General 标量和 11 个 DNS 解析项增加到 27 和 14，按叶子统计。UA、资源 URL、身份信息和内网列表没有加入。投影优先逐字段显示同一份证据中的运行快照或解析值，否则显示已保存配置的预计结果。上次提交保留在详情。发生会话、修订或摘要冲突时丢弃该次读数。

[Go 哨兵测试](../../core/effective_runtime_test.go)覆盖新增值、缺 DNS 和三类敏感内容。[Flutter 证据测试](../../test/mihomo/runtime_evidence_test.dart)覆盖会话、摘要、局部遮蔽与非法草稿等情况。不能由此推出 65 个顶层键和嵌套动态协议均已验收。
