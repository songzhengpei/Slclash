# Android 页面与弹层施工单

下面列出从 7349 整理的入口和验收动作。7350 的实际覆盖范围分列在以下记录中。只有列出测试或观察的动作有相应证据，未列出的组合仍待验。

- [H01–H12 首页和生命周期](home-results.md)
- [P01–P04、S01–S09、T18 代理、订阅与编辑](profile-results.md)
- [T01、T13 工具首页、搜索和语言](tools-home-results.md)
- [T02–T07、T09–T17 工具专页、桌面图标、恢复和更新](tools-results.md)
- [T08 及 R01–R09 DNS 和运行配置](checks.md#7350-复验)

通用矩阵沿用 384 dp 的灰黑、蓝白明暗与 320 dp 放大字体，输入场景再带软键盘。按钮需可读、可点，返回或点遮罩不得执行确认操作。深色检查禁用态、危险操作、选中反馈与系统栏。动态色、纯黑和减弱动效复查共用控件。只对测试数据执行清空、断开和恢复，真实资料不进样张。

## 首页与前后台

|编号|路径|验收动作与约束|
|---|---|---|
|H01|[主页](../../lib/pages/home.dart) → 四个底栏页|在空订阅和长列表之间快速切换，校验选中项、滚动位置、深色对比与返回路径|
|H02|[主控](../../lib/views/dashboard/widgets/surge_dashboard_hero.dart) → 启停与智能暂停|原生确认前后核对按钮、圆章、星阵、微光；显式停止不被自动恢复覆盖|
|H03|[主控](../../lib/views/dashboard/widgets/surge_dashboard_hero.dart) → 策略与节点选择|长组名、空组、切换失败、取消，核对路径和运行模式；保留纯文字按钮与无阴影选择器|
|H04|[组件编辑](../../lib/views/dashboard/dashboard_modules_editor.dart)|首次长按持续移动不能重排，再次按住才能拖动，系统取消还原，保存后重启复核|
|H05|[组件库](../../lib/views/dashboard/dashboard_module_library.dart)|替换已放置项、插入空位、移除最后一个、返回放弃，检查固定规格和空布局持久化|
|H06|[流量趋势](../../lib/views/dashboard/widgets/overview_traffic_chart.dart)|停止与零流量有区别，后台恢复不跨会话拼接旧样本|
|H07|[连接与内核](../../lib/views/dashboard/dashboard_modules_rows.dart)|冷启动无读数、可用零值、运行中切换订阅和服务重连不串值|
|H08|[网络出口](../../lib/views/dashboard/widgets/overview_blocks.dart#L463)|同时成功、全部失败、旧包晚到、主动重试、切换网络，核对出口地址与归属信息属于同一查询|
|H09|[三站延迟](../../lib/views/dashboard/widgets/overview_latency_bar.dart)|单站超时、三站失败、前后台切换，检查站点顺序、两侧排布与刷新标识|
|H10|[一周用量](../../lib/views/dashboard/dashboard_modules_rows.dart#L282)|跨日、缺样本、切换统计范围，比对图表单位、日期与总计|
|H11|[节点健康](../../lib/views/dashboard/dashboard_modules_rows.dart)|无缓存、慢节点冷却、部分有效样本，大字下小字可读，进入不额外触发媒体检测|
|H12|[订阅组件](../../lib/views/dashboard/dashboard_modules_rows.dart)|流量未知、过期、无限额度、切换订阅，不推造剩余天数或额度|

## 代理、订阅与编辑

|编号|路径|验收动作与约束|
|---|---|---|
|P01|[代理列表](../../lib/views/proxies/proxies.dart) → 展开与折叠|长组、奇数尾项、单列双列反复切换、选中定位和长按节点，保持已定版行距和吸顶|
|P02|[显示设置](../../lib/views/proxies/setting.dart) → 筛选与排序|无匹配和恢复全部、排序后选中项、取消设置，保留可发现的恢复入口|
|P03|[提供方](../../lib/views/proxies/providers.dart) → 刷新|异常、空列表、更新中离开，不能混用上轮节点或长期显示加载|
|P04|[代理操作栏](../../lib/views/proxies/proxy_toolbar.dart) → 测速|连点、取消、换配置后旧结果不能覆盖新配置|
|S01|[订阅](../../lib/views/profiles/profiles.dart) → 管理菜单|空列表、切换、更新、删除、更新全部。取消删除不改文件或当前选择|
|S02|[添加与编辑](../../lib/views/profiles/edit.dart) → URL 或文件|无效链接、同名、选择器取消、键盘遮挡、退出确认，不能提前写入|
|S03|[扫码](../../lib/pages/scan.dart)|相机拒绝、无效内容、返回。真机验证权限路径|
|S04|[配置预览](../../lib/views/profiles/preview.dart) → [原文编辑](../../lib/pages/profile_preview_editor.dart)|大订阅、未知字段、格式错误、放弃修改、保存。与运行覆写分开核对|
|S05|[节点预览](../../lib/views/profiles/profile_node_preview.dart)|重复名称、来自提供方的叶子、延迟空值与换源，不能混淆预览与运行样本|
|S06|[覆写模式](../../lib/views/profiles/overwrite/overwrite.dart) → [脚本](../../lib/views/profiles/overwrite/script.dart)|未选脚本、重名、切模式、返回和运行失败时保持原状态可恢复|
|S07|[自定义代理组](../../lib/views/profiles/overwrite/custom/groups.dart)|新增、重命名、删除引用中的组与循环引用，错误可定位，取消无副作用|
|S08|[自定义规则](../../lib/views/profiles/overwrite/custom/rules.dart)|顺序、目标失效、全量清除和取消，逐项比对最终规则顺序|
|S09|[媒体检测](../../lib/views/profiles/media_check.dart) → [筛选及控制](../../lib/views/profiles/media_check_controls.dart)|进入不自动启动，GPT、YouTube、健康检查结果和取消互不干扰，报告不记录节点凭据|

## 工具、系统与恢复

|编号|路径|验收动作与约束|
|---|---|---|
|T01|[工具](../../lib/views/tools.dart) → [设置分组](../../lib/views/tools_settings.dart)|快捷入口、返回定位、无订阅与大字滚动。运行配置另见 R01–R09|
|T02|[请求](../../lib/views/connection/requests.dart) → 详情|无结果、长地址、筛选清除、后台恢复，不把过期数据当实时值|
|T03|[连接](../../lib/views/connection/connections.dart) → [单条](../../lib/views/connection/item.dart) 与全部断开|IPv6 地址、链路、空态、确认时切换会话与取消，旧操作不能作用于新会话|
|T04|[资源](../../lib/views/resources.dart)|更新周期、单项失败、重试、来源地址，区分内核配置与应用检查周期|
|T05|[日志](../../lib/views/logs.dart) → [运行体检](../../lib/views/beta_diagnostics.dart)|日志筛选、清除、诊断启停、导出脱敏与渠道可见性，长等待时区分挂起和执行|
|T06|[网络设置](../../lib/views/config/network_settings.dart) → [条件预览](../../lib/views/config/network_trigger_preview.dart)|VPN、IPv6、绕过局域网、权限取消、条件不满足，分开核对系统与内核|
|T07|[应用范围](../../lib/views/access.dart) → [智能暂停应用](../../lib/views/smart_pause_applications.dart)|隐藏应用、搜索、多选、白黑名单切换和权限撤销，不丢失未展示的选择|
|T08|[DNS](../../lib/views/config/dns_source.dart) → [预设](../../lib/views/config/dns_presets.dart)|三种来源、切换与重置确认、只读控制、无订阅、异步回包，联查 R06|
|T09|[基本配置](../../lib/views/config/general.dart) → 端口与重置弹窗|前导零、重复、越界、自动避让、取消、作用范围。核对运行配置与首页|
|T10|[进阶配置](../../lib/views/config/advanced.dart) → [规则](../../lib/views/config/rules.dart) 和 [脚本](../../lib/views/config/scripts.dart)|编辑、重名、保存失败与退出，核对说明与写入顺序|
|T11|[应用设置](../../lib/views/application_setting.dart) → 启动、统计和更新|不同包型的可用项、权限失败和状态回退，核对生效时机|
|T12|[主题](../../lib/views/theme.dart) → 主题模式、动态色、字号|内外圆角、系统跟随、选中对比、极端字号，切换后复查四个一级页|
|T13|[应用图标](../../lib/views/launcher_icon.dart) 与 [语言](../../lib/views/tools.dart)|加载失败、启动器确认、语言切换和取消，复核中英文回退|
|T14|[备份恢复](../../lib/views/backup_and_restore.dart) → 本地文件与恢复策略|仅订阅、含策略、含设置的历史样本分别验证合并和覆盖，预览与实际结果一致|
|T15|[WebDAV](../../lib/views/backup_and_restore.dart) → 认证与文件选择|错密、显示密码、取消、临时文件清理与凭据保留。禁用真实在线写入作测试|
|T16|[恢复出厂设置](../../lib/views/backup_and_restore.dart)|只用一次性测试数据，核对危险提示和取消，逐项检查清除范围|
|T17|[关于](../../lib/views/about.dart) → 检查更新与手动切换|同通道、跨通道、等码、低码、缺元数据、下载失败、安装权限拒绝，测试包与正式渠道分开|
|T18|[编辑器](../../lib/pages/editor.dart) 与 [错误页](../../lib/pages/error.dart)|长文本、搜索替换、格式错误、键盘返回、未保存确认和安全错误信息|
