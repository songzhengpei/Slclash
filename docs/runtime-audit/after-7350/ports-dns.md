# 基本配置、DNS 与监听验证

对应 [任务](tasks.csv) 05、06、09、15、16、25 的 Flutter 部分。只使用合成输入、进程内替身和本机回环服务。下列组件验证不涉及私人订阅、真实 VPN 或外部域名解析。

## 来源与用户操作

|入口和动作|通过判据和证据|限制|
|---|---|---|
|R4 冷启动，偏好 7890、订阅 7892、本订阅固定 8190|7350 无提交记录时读 7890，确认后读 8190。[回归断言](../../../test/providers/basic_preview_test.dart) 修复后两次均为 8190。编辑器使用[只读预览](../../../lib/providers/basic_preview.dart)，不由偏好或运行端口初始化。|没有可用预览时留在未核实状态，点击仅重试。尚未覆盖设备冷启动实耗时。|
|基本配置 → 端口 → 固定当前值、恢复跟随、重置五项|[组件](../../../test/views/ports_dns_contract_test.dart) 先显示预计 8190。恢复跟随后 7890 和 7891 已被配置占用，自动选择 7892。固定产生单项覆写，重置明确写入五个应用默认值。[表单](../../../test/views/settings_groups_test.dart) 覆盖十进制、重复、折叠无效值和同 ID 换源拒绝提交。|自动选择只核对配置内占用。操作系统绑定和 TCP、UDP 实际结果需各自证据。|
|基本配置改端口、DNS 切覆写 → 核对修改 → 取消|两页共用[确认流程](../../../lib/views/config/basic_review.dart)。组件以合成来源列表读取失败进入正式确认窗，禁止保存，未泄露错误标记，取消后存储不变。另测取消保留端口输入和原 IPv6 请求。|成功提交使用[模拟同意](../../../test/views/basic_fixture.dart) 后发布草稿预期值，未证明持久化、应用或撤销。设备级追加系统 DNS 和测速 URL 保持原设置入口。|
|DNS → 来源 → 预设、切换覆写或重置|[来源及重试](../../../test/views/dns_source_test.dart) 和 [20 个预设](../../../test/views/dns_presets_test.dart) 验证订阅时只读、模板和自动补全时可改、未知时无编辑和重置。关覆写保留预设。重置预设与恢复单项跟随分开。|模板先于叶子覆写，显示的预设可能与最终值不同。|
|DNS → 查看内核、解析和 VPN IPv6|[矩阵](../../../test/providers/dns_port_matrix_test.dart) 覆盖三开关八组合、全局叶子遮蔽本地模板、自动补全与独立追加去重、显式空列表。顶层关闭时保留 DNS 开启请求。页面区分预计、解析与建立回执，未收到回执只列 VPN 计划。|未实测 AAAA 查询、外部 IPv6 或 Android 接管。|
|应用内 HTTP → 代理监听|[本地服务](../../../test/common/http_listener_test.dart) 用三个独立回环端口记录实际请求。候选已变为 B，确认 A 时只命中 A。无记录、非回环绑定、端口不符、失败、记录已切换时的迟到回包均阻断。确认 B 后再恢复 A，总命中顺序 A、B、A，目标直连端口零次。停机、暂停和本机地址仍按原路径。|每次打开代理请求都先核对会话。未实测设备 IPC 耗时、网络切换或实际端口竞争。|

## 工具搜索与读数时效

- T01 工具页保留未搜索时的快捷和设置入口。搜索按任务收拢到当前运行、网络与解析、代理与规则、覆写与修改、应用与维护。用「自动端口」「AAAA」「默认出站」「通配地址」「建立回执」「我的修改」「YAML」「上一版」进入原有页面，返回仍保留查询。没有订阅时不自动开启全局编辑。公开协议和静态字段模板支持别名及斜杠路径，定位到集合后才读取当前订阅，搜索索引不使用节点名、用户自定义键或私密值。[工具测试](../../../test/views/tools_settings_test.dart)同时检查空快捷、滚动位置、开发者入口、四主题 320 dp 1.8 倍字号和模拟键盘。
- T13 语言选择使用设置页原有弹窗。切换英语后取消不会改写语言，选择默认恢复系统设置。旧值 `zh_TW` 和 `fr_FR` 只显示受支持的回退文案，取消不会重写偏好。启动器图标另见[图标验证](../tools-results.md)。
- T08、T09 的基本配置和 DNS 共享一次会话回读。之前刷新时 Riverpod 可以保留上一份值。现在统一撤下旧值，30 秒失效后重新采样，不重新执行脚本。切后台、智能暂停或者来源不匹配时不发回读，前台恢复后要求新回包。当前预览与上一次提交的版本不同，标为上一版。[时效测试](../../../test/providers/basic_readback_test.dart)使用模拟时钟和异步回包，覆盖失效、倒序返回、后台迟到、智能暂停先于运行时间清空、恢复和同 ID 换源。实际设备跨进程定时、系统省电和回收仍待复验。

[端口弹窗实操](../../../test/views/ports_dns_contract_test.dart)以合成回读 7892 打开弹窗，输入 8190 后让回读过期。切至后台时到达的 7777 不进入界面，恢复只接受新回包，智能暂停时撤下读数，8190 留在输入框，返回没有写入。工具、时效和端口三份测试在普通参数下共 39 项通过，另按 UI Profile 参数筛选 28 项通过，含四主题大字、八个任务的搜索往返、语言回退和两个时效测试。参数模拟不覆盖实际 APK 的签名、权限和原生通信。

## 图形与复现

[交互样张测试](../../../test/views/ports_dns_contract_test.dart) 显式启用基本配置和 DNS 新版布局，灰黑、蓝白各两种明暗，320 dp × 1.6 和 384 dp × 1 两组字号，均高 830 dp。每组包含基本配置、端口弹窗和 DNS，合计 24 张。加载覆盖所需字形的中文字体后重新截图，已复查按钮与正文。使用 Flutter 测试渲染和调试模式的通用弹窗，未采集系统状态栏、真实键盘或设备截图。

```sh
flutter test --no-pub --concurrency=1 test/views/{tools_settings,tools_shortcuts}_test.dart test/common/{http_listener,http_trust}_test.dart test/providers/{basic_preview,basic_readback,dns_port_matrix}_test.dart test/views/{ports_dns_contract,dns_presets,dns_source,settings_groups}_test.dart test/settings/settings_ui_test.dart
flutter test --no-pub --concurrency=1 --dart-define=dart.vm.profile=true --dart-define-from-file=tool/ui_profile.json --name='port dialog retires|retire old readings|T01|320 dp at 180|language picker shows|R4 |DNS cancellation|port preview, explanation|DNS source, independent' test/views/ports_dns_contract_test.dart test/providers/basic_readback_test.dart test/views/tools_settings_test.dart
flutter test --no-pub --dart-define-from-file=tool/ui_profile.json --dart-define=PORT_SHOTS="$OUT" --dart-define=PORT_FONT="$CJK_FONT" test/views/ports_dns_contract_test.dart
```

截图时 OUT 指向独立输出目录，CJK_FONT 指向本地简体中文 OpenType 字体。未将字体或截图写入仓库。回退界面时保留读者兼容性和会话校验，避免用旧偏好或未经确认的监听恢复路由。
