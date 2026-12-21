# 运行配置字段核对

[7350 逐项清单](field-inventory.tsv) · [统计与边界](#7350-可复核字段表)

## 首轮差异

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

## 7350 可复核字段表

基线为 `21122ee3`。打开[完整 TSV 表](field-inventory.tsv)，按路径、值类型、表单、原始默认值、合成策略、证据上限和协议分支筛选。星号表示动态名称或列表位置。默认值来自固定版本 `DefaultRawConfig()` 的 JSON 桥接结果，`rule` 映射为 `rules`。未声明、显式 null、空列表和零值分开表示。协议构造器可在解码后再决定默认值。没有对应公开读数时，不能据字段表宣称运行效果。

|证据上限|路径数|取值和限制|
|---|---:|---|
|运行|27|同一会话、进程、版本及摘要下的 General 快照。保活禁用时仍展示保存的秒数。|
|解析|41|DNS 14，另含 TUN、TUIC、NTP、实验项、控制器、嗅探、缓存与 iptables。只说明内核接受的参数，不能断言系统 VPN 已建立。|
|仅比对|5|UA 与四个资源地址在 Go 内比较当前值和解析值，只返回布尔结果。|
|仅计数|5|规则、子规则、监听器、规则提供方和隧道，详情显示解析数量。|
|预计|1,183|缺少可安全回读的单值。按合成结果展示，旧提交和草稿单列。|

合计 1,261 条记录，含 1,104 个候选键和 157 条集合元素路径。每项的实际来源由运行时[路径归属](../../lib/services/mihomo_config/runtime_origin.dart)计算。页面在编辑详情中沿订阅原文、内核缺省、规范化、脚本结果、应用补全、全局、预计提交和有效回包逐层查询。具名列表按名称匹配，重排时不会用旧索引恢复别人的值。普通有序列表整体记录。出现同名冲突、来源变化或提供方消失时需要复核，不能据旧位置重放。

### 补全取舍

- 保留上表的移动端默认行为，包括核心 IPv6、并发、统一延迟、日志、进程判断、保活与资源。对已提供的继承字段保留显式 false、0、空字符串和与默认相同的选择。用户主动固定的同值也能跨更新保留。旧设置文件中自动序列化的默认值不推定为明确选择。
- 自动混合端口优先保证本地代理可用，检查其余代理端口、数字监听与范围、启用的 DNS 监听和本地控制器。未测试同机其他应用的端口占用。安全默认继续限制局域网暴露，控制器仅允许回环地址。Android 管理的六个 TUN 字段、选择缓存、外部界面与 HTTP 缓存路径不提供直接改写。
- DNS 来源沿用已启用的订阅、用户选择预设、自动补全三种。只修改预设拥有的字段。启用全局覆写时仍由单独订阅覆写优先。DNS 专页的预设编辑仅针对当前订阅，全局 DNS 字段在运行配置页调整。顶层关闭 IPv6 时保留 DNS 请求意图。VPN 地址族独立。
- 不自动添加不存在的分流策略。规则由订阅、明确的附加规则或自定义模式产生。跨订阅新增子键仅合并该叶子。替换有序规则后上游变化按冲突处理。未知键由原文合并层保全，内核是否消费该键另计。

### 复现

1. 在已按仓库流程应用补丁的固定内核副本执行 `cd core && CGO_ENABLED=0 go test -run TestRuntimeContract .`。该测试比对[脱敏契约](../../core/testdata/runtime_contract.json)。仅在主动升级并完成复审时设置 `SLCLASH_WRITE_RUNTIME_CONTRACT=1` 更新文件。
2. 在仓库根目录执行 `python3 tool/runtime_schema.py --check`。图形控件、弱类型、协议分支和时间单位的边界见[控件记录](controls-results.md)。
3. 执行 `flutter test --no-pub test/mihomo/runtime_inventory_test.dart test/mihomo/runtime_review_test.dart test/mihomo/runtime_origin_test.dart`。使用 `SLCLASH_RECORD_FIELDS=1` 可重建 TSV；默认检查现有文档是否与代码相符。
