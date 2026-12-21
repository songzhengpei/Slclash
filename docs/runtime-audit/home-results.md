# 首页、仪表盘与前后台

基线为 beta `3691ac91`，本轮复核对象为同批施工的工作区。对应[页面清单 H01–H12](routes.md#首页与前后台)。保留主控圆章、固定点位的星阵、纯文字启停、无外部投影的选择器、七种组件规格与原位编辑手势。未改 VPN 原生启停策略、媒体检测调度、统计范围或偏好键。

## 复现与改动

- [出口复现](../../test/providers/dashboard_exit_lifecycle_test.dart)使用假 Dio 适配器和受控回包。改前 4 项中 3 项失败。离页又在防抖结束前回来，旧队列仍发出 6 条请求。第二轮等待派发时，第一轮地址已写入状态。网络明确报告离线时仍派发 6 条。修后离页取消队列，换路立即取消旧轮，离线等待重连，三项及原本通过的失败后主动重试均通过。连接类型尚未上报和只报告 VPN 时保留原有检测资格。
- [前后台](../../lib/manager/app_manager.dart)在本次恢复完成原生会话和智能暂停核对后再唤醒采样。连续恢复、核对期间再次离开、帧末回调前离开及释放页面后晚到均用[受控生命周期测试](../../test/views/dashboard/app_resume_test.dart)验证。过期回调没有追加订阅更新或出口重试。未模拟原生服务进程内部的并发。
- [三站检测](../../lib/common/network_diagnostics_session.dart)在取消时释放请求事件监听，丢弃晚到回包，停止派生的路由快照、映射和归属查询。在途 HTTP 读仍靠已有超时结束。归属查询出错时保留本轮已测得的延迟，结束忙碌状态。调试跟踪只记录命中类型、站点、代次和计数等摘要，移除连接明细与代理链。此处脱敏限于三站跟踪。原始应用日志仍需按敏感材料处理。

## 逐项复核

以下均为自动验证，使用假订阅、模拟网络和本地偏好。组件测试能核对文字、状态、布局与交互断言，本轮没有产出新的实机图或真实用户材料。

|路径|操作和实际观察|实机与未覆盖条件|
|---|---|---|
|H01 主页 → 四个底栏页|[主页测试](../../test/widgets/surge_nav_timing_test.dart)用空配置占位页与长列表，间隔 50 ms 改点工具、代理、首页、配置，选中索引跟随目标，最终落在空页。代理页滚动后再点已选项回到顶部。[底栏](../../test/widgets/surge_nav_base_items_test.dart)检查静态明暗、动态色及纯黑的选中语义与对比。|四个实际页面的数据加载、系统返回顺序、折射与变频实测待验。|
|H02 主控 → 启停、智能暂停|[主控](../../test/views/dashboard/hero_pill_presentation_test.dart)核对等待锁、未确认回退、暂停与恢复、失败重试、窄屏按钮和减弱动画。[生命周期意图](../../test/lifecycle_intent_test.dart)模拟准备中停止，旧启动未提交，失败可重试。|原生授权、后台撤权、可信网络与前台应用触发、主动停止后长时观察待验。|
|H03 主控 → 策略组、节点|[入口](../../test/views/dashboard/hero_pill_presentation_test.dart)覆盖长名尾号、三种模式、两侧独立开关弹层与返回。同名组切换订阅后再点旧节点，不写选择预览、不触发出口。目标组消失时取消打开，不回退到首组。[空组](../../test/views/proxies/renewed_empty_test.dart)、[关弹层](../../test/views/dashboard/node_sheet_exit_test.dart)与[选组失败回滚](../../test/common/proxy_group_selection_test.dart)分开验证。|同编号真实换源、系统键盘和 Android 选择回执串联待验。|
|H04 长按下卡 → 编辑|[编辑器](../../test/views/dashboard/dashboard_modules_test.dart)核对长按进入、抬手后拖动、撤销、指针取消回滚、边缘滚动、无障碍操作与保存后位置。失败保存不覆盖旧偏好，可重试。|真机长按阈值、系统抢占与杀进程后恢复待验。|
|H05 编辑 → 组件库|[编排](../../test/views/dashboard/dashboard_modules_test.dart)检查已有项互换、半行补位、移除至空、空布局重读和取消。组件库[示例](../../test/views/dashboard/dashboard_module_rows_test.dart)渲染七种规格，未挂载三站检测或启动连接采样。|真实持久化与重装迁移、整屏明暗和底栏避让待验。|
|H06 流量趋势 → 详情|[组件](../../test/views/dashboard/dashboard_module_rows_test.dart)在未采样、停用和暂停时速率以横线表示，收到有效零才显示 0 B/s，未取得累计时也不显示零。旧会话样本不进入新曲线。[范围测试](../../test/providers/dashboard_traffic_scope_test.dart)核对暂停保留累计和口径、两次切换拒绝旧读数。|真实计数器与跨进程重连后首样、详情与曲线的逐秒核实待验。|
|H07 连接与内核 → 详情|[采样器](../../lib/providers/dashboard_insights.dart)按会话、当前配置、分组归属和内核状态隔离。[组件测试](../../test/views/dashboard/dashboard_module_rows_test.dart)从 A 的 71 条连接切换至 B，归属未就绪时清空，A 的 93 条晚到不显示。B 的有效零与无数据有别，重新连接后显示新值。|Android 服务重启、真实 RSS 和未分类协议计数待验。|
|H08 网络出口 → 点按重试|[并发来源](../../test/common/beta_lookup_test.dart)核对首个地址优先、同地址补机构、其他地址不混入、部分失败与全部超时。[生命周期](../../test/providers/dashboard_exit_lifecycle_test.dart)覆盖取消、失败后主动重试、重连和同修订短时复用。[组件](../../test/views/dashboard/dashboard_module_rows_test.dart)只在同路径保留标注过的上次结果，离线隐藏旧地址并禁用点按。|Wi-Fi 与移动网切换、同类网络切换、IPv6 长地址及持续弱网的实际成功率待验。|
|H09 三站延迟 → 任一站重测|[三站卡](../../test/views/dashboard/dashboard_module_rows_test.dart)模拟挂起、全部超时、点 YouTube 整组重测、单站超时、断网与离页，各轮按 GitHub、YouTube、ChatGPT 派发。后台、离线、离页和释放后各推进两分钟，均未新增探测。[会话测试](../../test/common/network_diagnostics_test.dart)检查取消后无追加查询、归属异常可收尾、日志哨兵不外露。|真实混合端口、分流路径与网络拥塞时的单站耗时待验。|
|H10 一周用量 → 详情|[本地账本](../../test/services/dashboard_insights_test.dart)模拟跨日间隔、计数器回退和重建，不能归属的跨日差值不计入当天。[组件](../../test/views/dashboard/dashboard_module_rows_test.dart)区分 0 B 和缺样本，切到含直连后不接受仅代理旧数据，新值为 2 天共 5 KB。|连续七天、系统时区变化和实际日期切换时的在屏复核待验。|
|H11 节点健康 → 详情|[统计](../../test/services/dashboard_insights_test.dart)仅计当前叶子并去重，区分达标、异常、未测与过期。[卡片与详情](../../test/views/dashboard/dashboard_module_rows_test.dart)含冷启动、空缓存、混合样本、窄屏放大字体和打开详情只读取一次。[健康调度](../../test/providers/health_observation_batch_test.dart)验证连续三次有效失败会冷却 24 小时，空回包不累积失败，冷却期间不派发。[来源](../../test/common/media_check_source_test.dart)另测同编号换源隔离。|真实 Provider 归属、冷却期间真实任务队列和长时更新频率待验。|
|H12 订阅信息 → 详情|[订阅卡](../../test/views/dashboard/dashboard_module_rows_test.dart)核对未选择、缺总量、超额归零和切换。过期的 A 仍显示真实到期日，切到总量为零的 B 只显示上报的已用量，不推断无限、剩余天数或剩余额度。|需用授权样本比对真实响应头和更新时间。部分计数缺失沿用现有模型默认值。|

## 本轮命令

Flutter 3.44.1 在 Linux 主机分两次执行，分别 466 项和 21 项通过，包含新增 16 项。修改涉及的 14 个 Dart 源文件与测试文件运行 `dart analyze` 未报告问题。未运行整包安装或访问真实节点。

```sh
flutter test --no-pub -r expanded --concurrency=2 \
  test/widgets/surge_nav_timing_test.dart test/views/dashboard \
  test/providers/dashboard_exit_lifecycle_test.dart test/providers/app_test.dart \
  test/common/network_diagnostics_test.dart test/common/beta_lookup_test.dart \
  test/providers/dashboard_traffic_scope_test.dart test/services/dashboard_insights_test.dart \
  test/services/overview_traffic_timing_test.dart test/common/proxy_group_selection_test.dart \
  test/core/runtime_wait_test.dart test/lifecycle_intent_test.dart \
  test/application_lifecycle_ownership_test.dart test/widgets/surge_nav_base_items_test.dart \
  test/views/proxies/renewed_empty_test.dart test/providers/smart_auto_stop_test.dart \
  test/providers/health_observation_test.dart test/views/proxies/delay_lifecycle_test.dart
flutter test --no-pub -r expanded --concurrency=2 \
  test/providers/health_observation_batch_test.dart test/common/media_check_source_test.dart \
  test/services/diagnostics/runtime_signal_test.dart
```

## 复验与长期观察

[7349 旧记录](../qa17-7349/README.md#日志与验证)中有 3 次内核等待超过 300 秒，出口 5 轮中 4 轮成功、1 轮全失败。[等待分类](../../test/core/runtime_wait_test.dart)验证周期读不排队等重连、跨后台和延迟可同时标记。旧记录没有提供本轮改动后的连续观测，本地模拟时间不用于判断耗电、泄漏或真实网络成功率。

按[运行体检](../beta-diagnostics.md)使用获准的标准 Profile 或 Beta，核对两进程记录覆盖、版本和采样时段。按同一版本分别记录第 1、3、7 天的等待分类、出口整轮结果及取消、主动停止与异常恢复。来源报错不能加到整轮失败数。QA17 无体检入口，不代替上述长期验证。

补充静态核对。[原生会话同步](../../lib/providers/action.dart)先记录此前是否运行或暂停，只有从活动状态进入停止时才触发出口刷新。多次返回页面且原生始终报告停止时不再反复探测。系统杀进程后是否产生额外请求仍需看设备日志。
