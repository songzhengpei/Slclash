# 仪表盘组件与统计口径

主控卡显示 Android 已确认的 VPN 会话。动作执行中保留上一次确认的状态，由右上角按钮反馈进度。模式槽、策略组与节点分别读取当前生效配置和运行时选择。视觉细节见[界面基线](ui-guidelines.md#主控卡与仪表盘编排)。

## 组件布局

[组件目录和初始顺序](../lib/views/dashboard/dashboard_modules.dart)定义 9 项，前 7 项为默认布局。长按进入编辑，点卡面替换，再次按住拖动排序。半宽卡落单时保留空位。完成后保存，取消或系统返回丢弃草稿。

| 顺序 | 组件 | 宽度 | 读数与边界 |
| --- | --- | --- | --- |
| 1 | 流量趋势 | 整行 | [曲线](../lib/views/dashboard/widgets/overview_traffic_chart.dart)最多显示 37 个样本。上下行共用刻度，各自计算窗口峰值。详情使用打开时的读数，长按移动查点。 |
| 2 | 连接与内核 | 半行 | [Go 汇总](../core/dashboard_insights.go)统计活跃连接及 TCP、UDP 等分类。内核内存取 Go 的 HeapInuse + StackInuse。详情中的服务进程 RSS 单独读取，两者可能重叠，不可相加。 |
| 3 | 出口网络 | 半行 | [出口检测](../lib/common/request.dart)按首个有效响应显示地址和地区。机构名只从相同 IP 的结果补充。切换网络、配置或代理路径后不沿用旧出口。 |
| 4 | 节点健康 | 半行 | 按运行时叶子节点与本地记录汇总达标、异常、未测和过期。进入首页不会触发健康检测。 |
| 5 | 三站延迟 | 半行 | 展示各站请求的路径和耗时。点任一站重测整组。布局未加载或已移除该组件时不启动探测。 |
| 6 | 规则命中 | 半行 | [规则统计](../core/dashboard_insights.go)在规则模式按规则声明的目标归类。策略组当前选中直连也仍计入策略组。命中次数和流量字节分开看。 |
| 7 | 今日用量 | 半行 | 显示当前统计范围内本机记录的当日流量。没有可归属的采样区间时保留缺失状态。 |
| 可添加 | 订阅 | 半行 | 按可用字段显示剩余量、已用量或最近更新。到期日优先，缺失时显示更新设置或本地文件标记。 |
| 可添加 | 一周用量 | 整行 | [本机记录](../lib/services/dashboard_archive.dart)按日展示最近七天和覆盖天数。零与缺测分开，跨日无法拆分的差值不分配给某一天。 |

## 更新与恢复

- [SetupAction](../lib/providers/actions/setup_action.dart)在应用前台、会话运行且选中仪表盘时每秒读取一次流量。弹层遮挡或编辑锁定暂停扫光与曲线补间，继续接收数据。切到其他主页面后每 5 秒更新运行时长，停止流量读取。返回仪表盘立即恢复每秒采样，丢弃过期响应。进入后台停止界面计时。
- 改变统计范围会清空速率、曲线历史和峰值。暂停时累计与旧范围成对保留，收到新范围的有效累计后再一起替换。停止时不额外读取内核。连接与内存由[独立采样器](../lib/providers/dashboard_insights.dart)按需读取。
- 用量历史按统计范围保存在本机 `dashboard.history.v1`。记录来自累计读数的差值，与是否放置用量组件无关。只保存汇总值和时间，无法据此还原节点或请求明细。
- 布局保存在 `dashboard.modules.v4`。已有顺序和主动保存的空列表会保留。迁移旧布局时过滤已退役的组件，损坏的设置回退到默认布局。

## 回归检查

[布局与编辑](../test/views/dashboard/dashboard_modules_test.dart) · [主控动画](../test/views/dashboard/hero_link_path_test.dart) · [曲线](../test/views/dashboard/overview_traffic_chart_test.dart) · [采样范围](../test/providers/dashboard_traffic_scope_test.dart) · [汇总读数](../test/services/dashboard_insights_test.dart)
