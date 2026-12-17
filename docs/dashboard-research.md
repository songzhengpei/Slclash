# 仪表盘 · 数据来源与首页取舍

2026-12-17，Android arm64。依据 [Mihomo 官方 API](https://wiki.metacubex.one/api/)、项目锁定的 [v1.19.34（0455d0d2）][mihomo]、[本地补丁](../core/patches/mihomo/README.md)和 [Go 包装层](../core/hub.go)核对。**首版候选无需新增 Mihomo 补丁，也无需开启外部控制端口。** 以下区分已有数据、需新增的包装层能力和产品提案。实机效果与用户定版另记。

## D02 · 现行布局与数据口径

首卡显示原生会话、接入类型和运行时长。下卡的 [13 个组件](../lib/views/dashboard/dashboard_modules.dart)均可长按调整顺序、插入、替换、互换或移除。速率、双线和累计组成「流量趋势」。精选依次为流量趋势、三站、出口、连接与内核。监控预设偏向流量和规则，节点预设偏向策略、健康和代理集。组件库单独标示示例数据，浏览预览不启动检测。

点「完成」写入本机 `dashboard.modules.v3`，空数组表示主动移除全部。没有 v3 时优先读取 v2 原顺序，在最前补原固定流量图，原 v2 空数组也曾显示这张图。只有 v1 时保留原两项及顺序，再补上原固定流量图和出口条。无有效偏好时使用精选。移除流量趋势仅改变显示，不关闭其他组件共用的采样。

| 组件 | 来源与阅读限制 |
| --- | --- |
| 三站延迟、网络出口 | [网络检测组件](../lib/views/dashboard/widgets/overview_blocks.dart)复用原有检测。站点逐列显示站标、延迟和路径，点任一站重测整组。出口复用已有网络检测结果，点按主动刷新。检测路径只代表该请求，不能外推为所有访问的出口。 |
| 图内峰值、订阅信息 | [可选组件](../lib/views/dashboard/dashboard_modules_rows.dart)从双线共用的样本窗口提取上下行最大值，未采样不沿用旧峰值，移除流量趋势时显示为速率峰值。订阅取当前配置的已有额度、到期与最近更新时间。 |
| 连接与内核、活跃流量排行、规则活动 | [Go 汇总](../core/dashboard_insights.go)按字段选读。[采样器](../lib/providers/dashboard_insights.dart)仅在前台仪表盘活动且已运行时按需读取，多个组件共享一个请求，完成约 5 秒后再采。活跃连接统计 TCP、UDP 和未分类项，进程 RSS 读取失败时省略。排行仅累加当前活跃连接建立以来的上下行，按末端出站汇总取前三，不把访问域名、地址和进程清单传给首页。规则只统计当前顶层规则包装器命中次数，规则集和复合类型归入其他。缺少计数时不猜测。三者独立于代理流量开关。 |
| 策略延迟、节点健康、代理集 | 使用当前配置所拥有的运行时数据。展示前三个策略组所选节点的已有延迟。不额外启动测速、健康观测或订阅更新。健康按运行时叶子节点和当前来源的缓存区分达标、未达标、未测、过期。代理集按更新时间降序最多列出三条。 |
| 一周用量、上次会话 | [本机历史](../lib/services/dashboard_archive.dart)复用前台仪表盘成功取得的累计快照，按「仅代理」「含直连」分别保留七天差值和会话累计，不另设后台轮询。跨日无法拆分的部分不计入单日，缺样不当成零。原生明确停止后展示上一会话截至末次有效采样的数据，智能暂停只保存现场。数据不等同计费账单。 |

历史随运行时读数在本机生成，与是否摆出历史组件无关。首次、约每 30 秒、离开仪表盘、转后台、暂停或停止时保存 `dashboard.history.v1`。仅保存汇总数字与时间，不保存节点名、目标地址或请求明细。清除应用数据后无法恢复。下文保留数据来源与首轮取舍，D01 的四选二布局已撤回。

## 可以展示什么

| 信息 | 来源、口径与成本 |
| --- | --- |
| 接入类型、代理状态、时长 | 复用 [Android 网络变化](../lib/manager/connectivity_manager.dart)与[会话同步](../lib/providers/action.dart)。Wi-Fi、移动网络等是接入类型。只有 VPN 标记时不猜底层网络。内核可预载，启停和智能暂停由[原生会话](architecture.md)确认。 |
| 速率、累计、峰值 | [`/traffic`][server] 每秒推送 `up/down` 和 `upTotal/downTotal`。已有 `getTrafficSnapshot` 同时返回速率和 `totalUp/totalDown`，保留「仅统计代理 / 含直连流量」。[曲线历史](../lib/services/overview_traffic_history.dart)最多收 60 个有效前台样本。上下行各取可见样本最大值，称「图内峰值」，不保证覆盖连续一分钟。 |
| 订阅剩余、到期日 | 当前[配置](../lib/models/profile.dart)保存下载响应的 `subscription-userinfo`。有总量时按总量减上传和下载，剩余最低为零。到期独立判断。缺失不显示为用尽或永久。反映上次同步，不额外刷新。[代理集][provider] 也可能自带额度，不能与主订阅相加。 |
| 三站延迟、节点与策略 | 复用[现有三站检测](../lib/views/dashboard/widgets/network_overview_card.dart)的路径、时效、前台与会话校验。[`/proxies`、`/group`][api] 可查策略及已有记录，主动测延迟与 Provider 健康检查会发请求，不能替代三站。节点统计若扩展，使用 [getRuntimeLeafProxies](../lib/core/controller.dart) 并核实当前订阅归属。 |
| 活跃连接、进程内存 | [`/connections`][connections] 提供累计及完整连接列表，支持单次快照或 WebSocket。现有 `getConnections` 会序列化明细。仅显示数量时，建议 Go 包装层用 [Manager.Range][manager] 遍历计数，耗时随活跃连接数增长，不传域名、地址或进程名。内核所在进程的 RSS 可用 `Manager.Memory()`，读取失败可能保留旧值。[`/memory`][server] 流首次固定为零，`oslimit` 也为零，不能计算占用百分比。 |
| 规则、DNS、出口、排行 | [`/rules`][rules] 的可选 `extra` 含顶层规则命中数和时间，未命中不等于拦截。[`/dns/query`][dns] 发起解析，不提供历史成功率。公网出口需[外部查询](../lib/common/http.dart)。当前连接快照无法还原全天用量或已结束的短连接，七日用量单独取累计差值。 |

## 同类首页实际展示什么

开源项目链接固定到调研时的提交。闭源产品依据公开功能说明，未推断其内部接口。

| 产品 | 首页、编辑与数据来源 |
| --- | --- |
| [Surge iOS 6](https://www.nssurge.com/surge-ios-6/) | 首卡启动。首页可选、排序活动、网络、外部 IP、带宽、DNS、用量、流量排行、策略延迟和事件。停用时回看上次会话。其[脚本面板](https://manual.nssurge.com/tools/panel.html)位于策略选择页，不能据此断言首页靠脚本取数。 |
| Loon iOS | [仪表页图解](https://doc.repcz.link/loon/UI/)展示开关、分流模式和可排序快捷方式。发布记录确认[拖入快捷方式](https://t.me/LoonNews/481)及[长按配置磁块](https://t.me/LoonNews/1915)。请求详情在进入后查看。 |
| [Clash Meta for Android][cmfa] | 启停入口兼看已转发流量，运行时显示模式，配置名和 Provider 入口按状态出现。[主页面逻辑][cmfa-data]分别查询服务与当前配置。 |
| [FlClash 手机布局][fl] | [编辑时增删、按住拖动排序][fl-edit]。[卡片目录][fl-grid]包含当前出站、网速、模式、连接、内存和今日用量等。[今日用量][fl-usage]依赖独立历史统计。 |
| [MetaCubeXD 概览][meta] | 速率、累计、活跃连接、内存共六个读数，另有趋势和 TCP/UDP 分布。[三路 WebSocket][meta-data]分别提供速率、连接快照与内存，客户端计算连接数。 |
| [Zashboard 概览][zash] | [按卡片显隐、排序][zash-edit]。[曲线][zash-data]使用指标流和活跃连接数，[订阅用量][zash-usage]来自 Provider，[公网 IP][zash-ip]由可选外部接口查询。 |

## 同类首页对当前设计的影响

1. **固定第一卡。** 参考 Surge 和 CMFA，把启停、状态、接入类型与会话时长排在一起，保留模式和双选择入口。三种状态共用位置，暂停明确显示恢复语义。没有可靠的上次会话记录时不仿做历史摘要。
2. **第二卡可以原位编辑。** 参考 Loon、FlClash 和 Zashboard 的替换与排序方式。流量图和其他组件一样可以长按移动、移除和替换。点卡面选中，再点进入组件库。未选中时手柄旁的空白也应能选中。组件信息自然向下延伸，浏览和编辑保持数据连续，允许恢复精选组合。
3. **内核运行按需读取。** 借鉴 MetaCubeXD 的连接数和内存，改用 Go 包装层返回聚合值。编辑预览不触发检测，不把连接数标为请求总数，不把进程 RSS 标为整机内存。

## 读数和切换

- [会话行](../lib/views/dashboard/widgets/surge_dashboard_hero.dart)始终显示状态及接入类型，仅在已连接时补充有效的会话时长。按分钟读数，不足一分钟单列。恢复后从原会话起点算，包含智能暂停时段。只有 VPN 接入标记时显示「接入未知」。
- [订阅信息](../lib/views/dashboard/dashboard_modules_rows.dart)读取当前配置。有总量显示剩余，只有正用量显示已用，其余按可用性展示最近更新。有效到期日优先，缺失时展示设置的自动更新间隔、手动更新或本地文件。更新间隔表示配置值，不推断下次成功同步时间。
- [统计范围](../lib/providers/action.dart)跟随最后一次有效累计。还没有累计样本时按当前设置显示。切换范围立即清除速率、曲线历史和峰值，旧请求失效。暂停期间原累计和范围成对保留，等新范围的有效累计到达再替换。停止不额外读取内核。切换流量范围不重启独立的连接和内存采样。
- [峰值](../lib/views/dashboard/widgets/overview_traffic_chart.dart)和曲线共用最近最多 37 个可见样本。上下行分别取最大值，暂停、断开或无样本时不沿用旧峰值。
- 偏好未读完或未选三站时，[下卡](../lib/views/dashboard/widgets/network_overview_card.dart)不挂载三站检测。点按任一站触发三站整组重测，长按进入编辑。统计组件在编辑时保留已绘制的读数快照，避免数据源释放后高度突然改变。

[api]: https://wiki.metacubex.one/api/
[mihomo]: https://github.com/MetaCubeX/mihomo/tree/0455d0d28c4526937380505153e65a843d8612e8
[server]: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/hub/route/server.go#L349-L444
[connections]: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/hub/route/connections.go
[manager]: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/tunnel/statistic/manager.go
[rules]: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/hub/route/rules.go
[dns]: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/hub/route/dns.go
[provider]: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/adapter/provider/provider.go
[cmfa]: https://github.com/MetaCubeX/ClashMetaForAndroid/blob/7d82b6ca8f35d16db7b19dcf5d6aded4e5f89088/design/src/main/res/layout/design_main.xml
[cmfa-data]: https://github.com/MetaCubeX/ClashMetaForAndroid/blob/7d82b6ca8f35d16db7b19dcf5d6aded4e5f89088/app/src/main/java/com/github/kr328/clash/MainActivity.kt
[fl]: https://github.com/chen08209/FlClash/blob/dc3f620159197a3bfeb99f6d70185266d314de42/lib/views/dashboard/dashboard.dart
[fl-edit]: https://github.com/chen08209/FlClash/blob/dc3f620159197a3bfeb99f6d70185266d314de42/lib/views/dashboard/flow.dart
[fl-grid]: https://github.com/chen08209/FlClash/blob/dc3f620159197a3bfeb99f6d70185266d314de42/lib/views/dashboard/grid.dart
[fl-usage]: https://github.com/chen08209/FlClash/blob/dc3f620159197a3bfeb99f6d70185266d314de42/lib/views/dashboard/widgets/usage_today.dart
[meta]: https://github.com/MetaCubeX/metacubexd/blob/f1a41bd093131909c6113867a32bddaad451ee2c/packages/ui/pages/overview.vue
[meta-data]: https://github.com/MetaCubeX/metacubexd/blob/f1a41bd093131909c6113867a32bddaad451ee2c/packages/ui/composables/useWebSocket.ts
[zash]: https://github.com/Zephyruso/zashboard/blob/a35833eec890c2aaa2bfe5f8797892a6998b4c78/src/views/OverviewPage.vue
[zash-edit]: https://github.com/Zephyruso/zashboard/blob/a35833eec890c2aaa2bfe5f8797892a6998b4c78/src/components/overview/OverviewCardSettingsDialog.vue
[zash-data]: https://github.com/Zephyruso/zashboard/blob/a35833eec890c2aaa2bfe5f8797892a6998b4c78/src/assembly/overview.ts
[zash-usage]: https://github.com/Zephyruso/zashboard/blob/a35833eec890c2aaa2bfe5f8797892a6998b4c78/src/components/overview/ProviderTrafficOverview.vue
[zash-ip]: https://github.com/Zephyruso/zashboard/blob/a35833eec890c2aaa2bfe5f8797892a6998b4c78/src/components/overview/IPCheck.vue
