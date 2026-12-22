# M3 工单：网络与 VPN（含 M2 两项减法收口）

> 所属分支：`refactor/tools-v2`（基于 M2 提交 `7ac18639`）  
> 前置依据：[CHARTER.md](../CHARTER.md)、[SPEC.md](../SPEC.md)  
> 视觉与交互标杆：`lib/views/config/dns_page.dart` + `lib/views/config/config_dialogs.dart` + `lib/views/config/config_field_tile.dart`（M1.5 已定版）。  
> **严格单模块停步**：完成 M3 全部检查、组件截图与 Profile APK 构建并推送后立刻停止，**严禁**提前改造 M4（`ConfigView` / `general.dart`）或 M5（`AdvancedConfigView` / `profiles.dart`）。

---

## 本模块目标

1. **Task 0（M2 两项减法收口）**：落实用户真机体验后的精简决定——移除工具首页独立的「配置管理 → 我的修改与 YAML」入口，移除备份页外层与恢复预览弹窗重复的「恢复策略」设置项。
2. **Task 1（全新 `NetworkPage`）**：以 M1.5 标杆视觉与交互重做「网络与 VPN」页，清晰分层呈现 **订阅级网络配置**（`ipv6`、`sniffer.enable`，支持单订阅 / 所有订阅覆写、自动补全、回改自动清除）与 **本机 Android VPN 设置**（VPN 接管、VPN IPv6、系统代理、绕过域名、允许绕过、智能暂停、协议栈、路由模式与 CIDR、只读原生 `VpnReceipt` 状态）。
3. **Task 2（收编删除旧网络页）**：彻底解耦首页快捷卡并删除旧 `lib/views/config/network.dart`（548 行）与 `lib/views/config/network_settings.dart`（389 行），保持**仪表盘（Dashboard）视觉与行为零改动**。

---

## Task 0：M2 两项用户反馈减法收口

### 0.1 移除工具首页独立的「配置管理 → 我的修改与 YAML」
- **移除**：
  - 删除 `lib/views/config/my_overrides_page.dart` 与 `test/views/my_overrides_page_test.dart`。
  - 从 `lib/views/tools.dart` 移除 `配置管理` 分组（一级目录变为 4 组：`运行工具` / `网络连接` / `代理与分流` / `应用与维护`），同时从 `lib/views/tools_icons.dart` 与 `_keywords` 中移除 `ToolGlyph.overrides`。
  - `_destination('mode')` 暂指向 `ToolGlyph.config`（M5 将统一指向「流量与规则」）。
  - 更新 `test/views/tools_home_test.dart` 与 `test/views/tools_settings_test.dart`（如涉及）。
- **必须保留（供 M4「高级设置」复用）**：
  - 保留 `lib/views/config/yaml_override_actions.dart`、`lib/views/config/override_labels.dart`、`lib/providers/override_scope.dart` 及其测试，**不要删除**（它们将在 M4 直接挂载进「高级设置 → 配置源码与高级覆写」）。

### 0.2 移除备份页外层重复的「恢复策略」行
- `lib/views/backup_and_restore.dart`：
  - 移除页面外层「恢复选项」中的 `恢复策略` 行（同时清理 renewal `_settings` 和 legacy `ListView` 中的该行）、`_handleUpdateRestoreStrategy` 方法与未再使用的 `RestoreStrategyDialog`（合并/覆盖选择已统一收口在 `BackupRestorePreviewDialog` 内当场选择）。
  - **保留** `AppSettingProps.restoreStrategy` 模型字段（JSON 向后兼容），仅作 `BackupRestorePreviewDialog` 的初始选中值（默认 `RestoreStrategy.override` 或沿用已存值）。
  - 若「恢复选项」分组下仅剩「恢复出厂设置」，可将其分组标题保留或改为「重置」/「恢复选项」，保持视觉清爽。
  - 更新 `test/views/tool_detail_test.dart` 与 `test/views/backup_dialogs_test.dart`，验证备份页不再出现外层「恢复策略」行，且 `BackupRestorePreviewDialog` 的合并/覆盖切换与恢复流程正常。

---

## Task 1：全新「网络与 VPN」页（`NetworkPage` + `network_editors.dart`）

新建文件（单文件严格 **≤ 450 行**，不拆超长 `part`）：
- `lib/views/config/network_page.dart`（主页面、状态读取与分组布局）
- `lib/views/config/network_editors.dart`（居中弹层编辑器 + `VpnReceipt` 状态解析与详情弹窗）
- 可选：`lib/views/config/config_override_actions.dart`（如需抽离与 `DnsPage._edit` 等价的单/全局覆写写入与「改回继承值自动清除」公共 helper，≤ 100 行；若抽离，`DnsPage` 测试须全通过，或仅由 `NetworkPage` 及后续 M4/M5 使用）。

### 1.1 顶部栏与范围切换（对齐 M1.5 标杆）
- 标题：`网络与 VPN`（英文：`Network & VPN`），返回按钮用 `SlAppBarIconButton(icon: SurgeIcons.back)`。
- 顶部右侧文字按钮（不用晦涩纯图标）：
  - 有当前订阅时显示 `YAML`：点击弹出居中 `ConfigYamlDialog`，展示当前生效 YAML 中网络相关片段（`ipv6`、`sniffer`、`tun`）。
  - 当前作用范围存在 `ipv6` 或 `sniffer.enable` 覆写时显示 `清空覆写`：点击弹出居中 `CommonDialog`（`renewal: useR50` + `configDialogActions`），明确说明仅清空当前范围的网络覆写（不影响 DNS 与本机 VPN 开关）。
- 顶部范围条：
  - **有当前订阅时**：渲染 `ConfigScopeBar`（`当前订阅 · <订阅名>` / `所有订阅`），切换后仅影响「订阅网络配置」分组。
  - **无当前订阅时**：不阻断整页！隐藏 `ConfigScopeBar` 与 `YAML` 按钮，「订阅网络配置」分组操作 `所有订阅` 共用覆写（带一句轻提示「当前未选择订阅，以下修改将作为所有订阅共用设置」），下方本机 VPN / 智能暂停 / 路由与协议栈**全部可正常操作**。

### 1.2 分组结构与字段规范（全部复刻 M1.5 轻盈卡片 + 英文小字副标题）

#### 分组 1：订阅网络配置（受 `ConfigScopeBar` 范围控制）
1. **代理 IPv6**（`ipv6`，`ConfigSwitchTile`）
   - 副标题：默认显示 `ipv6`；若当前生效配置中 `dns.ipv6` 配置意图为开但因 `ipv6=false` 受限，或为了与下方 VPN IPv6 区分，可补充一句简短说明（例如 `ipv6 · 决定代理内核是否支持 IPv6，关闭时 DNS IPv6 解析不生效`；保持简洁 1–2 行，无黑话）。
   - 来源标签：订阅缺省时由管道注入移动端默认 `false` 显示 `自动补全`；覆盖后显示 `已修改` / `共用设置`；**在当前订阅将其拨回与继承值相同时自动 `clearField`，消灭残留 `已修改`**。长按可恢复原值/清除覆写。
2. **流量嗅探**（`sniffer.enable`，`ConfigSwitchTile`）
   - 副标题：`sniffer.enable`（缺省归 `coreDefault` 静默不贴「自动补全」标签）。
   - 同上支持当前订阅 / 所有订阅覆写、回改自动清除、长按恢复。

#### 分组 2：Android VPN（这台手机）
> 本分组与下方分组均为设备级设置，在「当前订阅」与「所有订阅」视图下均直接可见，分组标题清晰标明「这台手机」或「本机」，不给用户造成「切到当前订阅就找不到 VPN 开关」的困惑。

1. **VPN 接管**（`vpnProps.enable`，`ConfigSwitchTile`）
   - 副标题：`通过 Android VPN 接管设备流量`（关闭时仅为本地代理模式）。
2. **VPN IPv6 接管**（`vpnProps.ipv6`，`ConfigSwitchTile`）
   - 副标题：`允许 VPN 虚拟网卡接管应用 IPv6 流量（独立于上方代理 IPv6）` —— 彻底厘清「代理内核 IPv6 / DNS IPv6 / 手机 VPN IPv6」三层语义！
3. **系统代理**（`vpnProps.systemProxy`，`ConfigSwitchTile`）
   - 副标题：`向系统广播 HTTP 代理供支持代理的应用使用`。
4. **绕过域名**（`networkProps.bypassDomain`，`ConfigSelectTile`）
   - 右侧摘要：`未设置` 或 `N 项`，副标题展示前 2–3 条省略预览。
   - 点击弹出居中磨砂 `ConfigListDialog`（`addLabel: '添加域名或网段'`，带 `onReset`「恢复默认」恢复 `defaultBypassDomain`，校验非空无空白字符）。
5. **允许绕过**（`vpnProps.allowBypass`，`ConfigSwitchTile`）
   - 副标题：`允许应用主动绕过 VPN 直连`。
6. **VPN 连接状态**（只读 `ConfigSelectTile`，数据源：`SettingsFence.vpn` / `VpnReceipt`）
   - 读取方式：页面打开及运行状态（`isStartProvider` / `settingsApplyProvider` / `vpnSettingProvider`）变化时异步调用 `service?.freshSettingsFence()`（支持构造参数或 Provider 注入，方便单测 stub），不轮询死循环、不阻塞首屏。
   - 摘要映射（严禁使用黑话词，严禁透出包名、IP、域名或原始异常堆栈）：
     - 未运行且无失败原因 → `未运行`
     - 存在 `failure`：
       - `permission` → `缺少 VPN 权限`
       - `establish` → `VPN 接口建立失败`
       - `revoked` → `VPN 权限已撤销`
       - `listener` → `代理端口监听失败`
       - `tun` → `TUN 启动失败`
     - 运行中且 `enable == false` → `仅代理运行中`
     - 运行中且 `establishedVpn(receipt)` → `已接管`（若 `receipt['ipv6'] == true` 显示 `已接管 · IPv6`）
     - 其他运行中暂未拿到回执 → `等待确认`
   - 点击弹出居中磨砂 `CommonDialog`（标题：`VPN 连接状态`，含「刷新」按钮与「关闭」按钮），结构化展示已验证事实：
     - 接口状态（已建立 / 未建立 / 具体失败原因人话说明）
     - 协议栈（`mixed` / `system` / `gvisor`）
     - IPv6 接管（已开启 / 未开启）
     - 路由条数（`N 条`）
     - 系统代理状态（`off` 未启用 / `attached` 已附加到 VPN / `associated` 已关联 / `unsupported` 当前系统不支持 / `unverified` 暂无法确认）
     - 应用范围（`all` 全部应用 / `allow` 仅选中 + 生效/跳过计数 / `exclude` 排除所选 + 生效/跳过计数）
     - 允许绕过（已开启 / 未开启）
     - 常规 DNS 接管说明（轻提示：VPN 运行时自动接管设备常规 DNS 请求）。

#### 分组 3：智能暂停（这台手机）
1. **智能暂停**（`vpnProps.smartAutoStop`，`ConfigSwitchTile`）
   - 副标题：`命中可信网络或触发应用时自动暂停整机代理`。
2. 当 `smartAutoStop == true` 时在同组卡片内展开两项：
   - **可信网络**（`vpnProps.smartAutoStopNetworks`，`ConfigSelectTile`）：
     - 摘要：`未设置` 或前几项预览。
     - 点击弹出居中磨砂 `ConfigListDialog`（需在 `lib/views/config/config_dialogs.dart` 给 `ConfigListDialog` 增加可选 `final String Function(String)? normalize;` 参数，确保 `config_dialogs.dart` 仍 ≤ 500 行），接入既有 `NetworkMatcher.normalizeInput` 归一化与 `NetworkMatcher.isValidInput` 校验（提示：`请输入有效的 IPv4 地址或 CIDR 网段`，`hint: '例如 192.168.100.0/24'`）。
   - **触发应用**（`vpnProps.smartAutoStopApplications`，`ConfigSelectTile`）：
     - 右侧直接复用既有 `NetworkTriggerPreview`（保留 `lib/views/config/network_trigger_preview.dart`，点击跳转既有 `SmartPauseApplicationsPage`）。

#### 分组 4：路由与协议栈（这台手机）
1. **TUN 协议栈**（`patchClashConfig.tun.stack`，`ConfigSelectTile`）
   - 副标题：`tun.stack`，右侧值显示当前栈名（如 `mixed` / `gvisor` / `system`）。
   - 点击弹出居中磨砂 `ConfigOptionDialog<TunStack>`，选项严格通过 `tunStacksForMihomoVersion(globalState.mihomoVersion)` 获取，每项配简短清晰说明（`mixed` 推荐兼容 / `system` 系统栈性能高 / `gvisor` 用户态栈兼容性好）。
   - **红线**：绝不暴露无效的 `tun.mtu`。
2. **路由模式**（`networkProps.routeMode`，`ConfigSelectTile`）
   - 副标题：`决定哪些网段进入 VPN`，右侧值显示 `Intl.message('routeMode_${routeMode.name}')`。
   - 点击弹出居中磨砂 `ConfigOptionDialog<RouteMode>`（绕过私有地址 / 自定义路由）。
3. **自定义路由地址**（`patchClashConfig.tun.routeAddress`，仅 `routeMode != RouteMode.bypassPrivate` 时显示，`ConfigSelectTile`）
   - 副标题：`tun.route-address`，摘要显示条目数或前几项预览。
   - 点击弹出居中磨砂 `ConfigListDialog`，接入既有 `validateRouteCidr` 校验（`hint: '例如 192.168.1.0/24 或 2001:db8::/32'`）。

### 1.3 交互与反馈红线（继承 M1.5）
- 全部二级选择、列表输入、YAML 预览、VPN 状态详情、清空确认均使用居中磨砂 `CommonDialog`（`configDialogActions`），**禁止**任何 `showModalBottomSheet` 或底部 `SnackBar`。
- 状态反馈走 App 原生顶部 `SettingsApplyFeedback`（`globalState.showNotifier`），不要自造底部黑条。
- 仅面向 Android 手机，不渲染桌面专属项（`TUNItem`、`SystemProxyItem`、`AutoSetSystemDnsItem` 不进入 `NetworkPage`）。

---

## Task 2：彻底收编删除旧 `network.dart` 与 `network_settings.dart`

1. 更新 `lib/views/tools.dart`：`网络与 VPN` 入口直接打开 `const NetworkPage()`（不再包一层 `CommonScaffold` + `NetworkListView`）。
2. 解耦 `lib/views/dashboard/widgets/quick_options.dart`：
   - 审查 `VpnButton`、`TUNButton`、`SystemProxyButton` 此前对 `network.dart` 中 `VPNItem`、`VpnSystemProxyItem`、`TunStackItem`、`TUNItem`、`AutoSetSystemDnsItem`、`SystemProxyItem`、`BypassDomainItem` 的依赖。
   - 在 `lib/views/dashboard/widgets/quick_options.dart` 内（或同目录私密小组件）内聚这些极简弹窗开关，**保持 Dashboard 卡片与快捷弹层视觉与交互 100% 不变**（遵守 `AGENTS.md` 对已确认参照区域的保护）。
3. **删除旧文件**：
   - 删除 `lib/views/config/network.dart`（548 行）
   - 删除 `lib/views/config/network_settings.dart`（389 行）
   - 保留 `lib/views/config/network_trigger_preview.dart`（100 行）并被 `NetworkPage` 复用。
4. 更新旧测试：
   - 删除或迁移 `test/views/network_settings_test.dart` 至新 `test/views/network_page_test.dart`。
   - 更新 `test/views/smart_pause_applications_test.dart` 与 `test/settings/settings_ui_test.dart` 中对已删除符号（`SmartAutoStopSection` / `DNSHijackingItem`）的引用，确保保留对智能暂停开关折叠行为与自动 DNS 接管说明的测试覆盖。

---

## Task 3：验证、截图与交付标准

### 自动化测试（新增 `test/views/network_page_test.dart` + 更新既有测试）
必须覆盖：
1. **Task 0 回归**：工具首页为 4 组且无「我的修改与 YAML」；备份页无外层「恢复策略」行且 `BackupRestorePreviewDialog` 恢复策略切换正常。
2. **订阅级字段与来源标签**：
   - 简陋订阅（未写 `ipv6`）：`代理 IPv6` 显示 `自动补全` 且值为关；切换打开后显示 `已修改`；**再拨回关闭后自动清除 `已修改` 恢复 `自动补全`**。
   - 完整订阅（已写 `ipv6: true`、`sniffer.enable: true`）：首屏静默干净无多余标签；切换到 `所有订阅` 编辑共用覆写不污染单订阅。
   - 无订阅状态：页顶不崩溃，本机 VPN / 智能暂停 / 路由设置全部可编辑。
3. **三层 IPv6 区分与联动提示**：`代理 IPv6`（订阅）、`VPN IPv6 接管`（本机）同时可见且独立写入 `configOverrides` 与 `vpnProps.ipv6`。
4. **居中弹窗编辑器**：
   - `绕过域名`、`可信网络`（含 `NetworkMatcher.normalizeInput` 归一化与非法 IP 拦截）、`自定义路由地址`（含 `validateRouteCidr` 校验）全部通过居中 `ConfigListDialog` 编辑并保存。
   - `TUN 协议栈` 与 `路由模式` 通过居中 `ConfigOptionDialog` 选择；切换为自定义路由时展开 `自定义路由地址`。
   - 无 `tun.mtu` 控件，无底部 `SnackBar`。
5. **`VpnReceipt` 状态展示与隐私边界**：
   - 覆盖 `STOPPED`（未运行）、`failure: permission/establish`、`仅代理运行中`、`RUNNING + establishedVpn`（含 `ipv6`、`stack`、`routeCount`、`proxy`、`appsAccepted`/`appsSkipped`）四种状态与详情弹窗渲染；
   - 确认不出现任何敏感包名/IP/黑话文案。
6. **深浅色 + 320 dp 窄屏无溢出**（`tester.takeException() == null`）。

### 必跑检查清单
1. `python3 scripts/check_tools_v2_guardrails.py`（10/10 基线 Mihomo 补丁、0 新增、单文件 ≤ 500 行、0 禁用 UI 黑话）
2. `flutter analyze`（零错误零警告，不放宽规则）
3. 全部新增及受影响 Flutter 测试通过（含 `network_page_test.dart`、`dns_page_test.dart`、`tools_home_test.dart`、`tools_settings_test.dart`、`backup_dialogs_test.dart`、`tool_detail_test.dart`、`smart_pause_applications_test.dart`、`settings_ui_test.dart`）
4. 使用真实测试数据渲染 **4 张组件截图**并自检视觉（深浅色/窄屏对齐 M1.5）：
   - `network_complete.png`（完整订阅 · 网络与 VPN 首页）
   - `network_minimal.png`（简陋订阅 + 智能暂停展开 + 代理 IPv6 自动补全）
   - `network_vpn_receipt.png`（居中 `VPN 连接状态` 详情弹窗）
   - `network_list_dialog.png`（居中 `可信网络` 或 `绕过域名` 清单弹窗）
5. 构建 **ARM64 Profile APK**（校验签名、ABI 与 16 KB 对齐），供用户真机 2 分钟验收。
6. 提交并推送至 `origin/refactor/tools-v2`，汇报 SHA、改动统计、测试/门禁结果、截图与 APK 路径，**停在 M3，等待主审与用户真机验收，严禁开启 M4**。
