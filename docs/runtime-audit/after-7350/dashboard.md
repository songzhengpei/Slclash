# 首页 H01–H12 复核

对应[路径清单](../routes.md#首页与前后台)。使用合成订阅、受控回包、模拟生命周期和本地偏好。保留圆章、星阵、微光、纯文字启停、选择器、七种组件规格和原位编辑。未更改启停、智能暂停、检测调度或统计口径。

## 修复与复现

- H01 [移动主页](../../../lib/pages/home.dart)原先固定要求深色系统栏图标，覆盖了应用按背景选色的设置。现在按主页背景亮度选择图标。组件测试检查传给系统的样式。Android 实际绘制的状态栏与手势区仍需在设备上观察。
- H08 [出口读数](../../../lib/views/dashboard/widgets/overview_blocks.dart)在完成检测且没取得地址时一律显示「超时」。[检测状态](../../../lib/providers/app.dart)的空响应、请求异常和硬超时都会产生这一结果。现在显示「检测失败」，点按可重试。三站检测有明确的延迟状态，超时仍单独显示。
- [组合测试](../../../test/views/dashboard/home_ui_contract_test.dart)在蓝白、灰黑两套主题的明暗两档分别以 320 dp、1.35 倍字号和 384 dp、1 倍字号打开首页。加载主控、连接卡和失败的出口卡，检查系统栏图标和失败提示，再点按重试，核对仅发起一次强制重试。临时对照样张用 Noto Sans CJK SC 和 SlIcon。测试引擎不支持 M05 折射，底栏回退到 M04。样张不含系统绘制的图标。

## 路径证据

|路径|自动检查与观察|设备复验|
|---|---|---|
|H01 底栏|[快速切页](../../../test/widgets/surge_nav_timing_test.dart)穿过空页与长列表，点选索引跟随目标，再点已选项回顶。另核对四种主题的系统栏设置。|加载真实页面后连续返回，检查深色图标对比度、折射与刷新率变化。|
|H02 主控|[启停](../../../test/views/dashboard/hero_pill_presentation_test.dart)模拟等待、未确认回退、智能暂停和重试，核对按钮锁定、确认后的状态和窄屏位置。[恢复回调](../../../test/views/dashboard/app_resume_test.dart)在再次离页后不追加刷新。|授权与撤权、可信网络触发、显式停止后不自动恢复、微光与减弱动画。|
|H03 策略与节点|主控覆盖长组名、模式切换和弹层。[关闭节点页](../../../test/views/dashboard/node_sheet_exit_test.dart)和[选组失败](../../../test/common/proxy_group_selection_test.dart)分别检查返回与回滚。|空组、系统键盘、同编号换源和设备选择回执的连续操作。|
|H04 编辑|[原位编辑](../../../test/views/dashboard/dashboard_modules_test.dart)先长按再移动，抬手后再次拖动，检查位置、取消还原、保存和重试。|真机触控阈值、系统手势抢占、杀进程再读。|
|H05 组件库|编辑测试覆盖互换、半行补位、移除至空和放弃。[组件行](../../../test/views/dashboard/dashboard_module_rows_test.dart)检查预览不启动探测。|真实偏好迁移、底栏与最后一项避让。|
|H06 流量|组件行和[统计范围](../../../test/providers/dashboard_traffic_scope_test.dart)核对待采样时的横线、有效零、暂停保留累计和跨会话清空。[曲线](../../../test/views/dashboard/overview_traffic_chart_test.dart)核对采样展示。|进程重连后的首样、实际计数器与曲线。|
|H07 连接与内核|组件行从 A 切到 B，等待归属，拒收 A 的迟到连接数，核对 B 的有效零和重连值。|真实进程重启、内存和协议计数。|
|H08 出口|[并发查询](../../../test/common/beta_lookup_test.dart)仅按同一地址补充归属。[切换路径](../../../test/providers/dashboard_exit_lifecycle_test.dart)取消旧轮，重连后可再测。组件检查历史标记、离线隐藏和失败重试。|跨 Wi-Fi 与移动网、同类网络切换和 IPv6 长地址。|
|H09 三站|组件行模拟全超时，点 YouTube 再测三站，核对单站超时、断网与离页。[探测生命周期](../../../test/views/dashboard/overview_latency_host_lifecycle_test.dart)检查隐藏行不探测，释放后取消排队的重测。|实际混合端口、分流路径和后台网络切换。|
|H10 一周用量|[账本](../../../test/services/dashboard_insights_test.dart)模拟跨日与计数器回退。组件行检查缺样本、零值、切换统计范围后的日期和总计。|连续七天、时区变化、真实午夜换日。|
|H11 健康|组件行核对无缓存、部分有效样本、大字和打开详情无新探测。[批次测试](../../../test/providers/health_observation_batch_test.dart)核对失败冷却与空回包。|实际提供方归属、慢节点冷却与媒体检测任务队列。|
|H12 订阅|组件行切换过期订阅与总量为零的订阅，核对已用量、到期日和未知额度，避免推断无限或剩余。|经授权的真实响应头、无限套餐标记和更新时间。|
