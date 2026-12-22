# M4 工单：端口与局域网 + 高级设置（含顶部作用范围提示体系 + 工具首页文案重审）

> 所属分支：`refactor/tools-v2`（基于 M3.5 提交 `601a94e5`）  
> 前置依据：[CHARTER.md](../CHARTER.md)、[SPEC.md](../SPEC.md)  
> 视觉与交互标杆：`lib/views/config/dns_page.dart` + `lib/views/config/network_page.dart` + `lib/views/config/config_dialogs.dart` + `lib/views/config/config_field_tile.dart`。  
> **严格单模块停步**：完成 M4 全部功能、清理旧 `ConfigView`/`general.dart`、检查、4 张组件截图与 ARM64 Profile APK 构建并推送后立刻停止，**严禁**提前改动 M5（`AdvancedConfigView` 扁平化、`profiles.dart` 移除 `more → 覆写`、流量与规则页）。

---

## 本模块目标

1. **Task 0（跨页统一升级）**：
   - **顶部作用范围提示体系**：升级 `SettingsApplyQueue` + `SettingsApplyFeedback`，让 **DNS、网络与 VPN、端口与局域网、高级设置、覆写 YAML** 等所有修改在顶部轻提示中明确说明是「仅影响当前订阅」还是「全局覆写（所有订阅）」还是「本机设置」，且停运态连续多次修改也不静默吞提示。
   - **工具首页一级菜单重审**：重做 `lib/views/tools.dart` 的左侧标题与右侧总结性文案，消灭 `VPN 模式` / `Fake-IP` / `7890` 等片面文案，并将「高级设置」正式接入「代理与分流」分组。
2. **Task 1（全新 `PortsPage`）**：重做「端口与局域网」页（混合端口与自动避让、独立 HTTP/SOCKS 端口、允许局域网连接与无认证风险提示、**仅当前订阅**的脱敏局域网认证账号、本机回环控制端口）。
3. **Task 2（全新 `AdvancedPage`）**：重做「高级设置」页（Android 有效核心内核参数：统一延迟、TCP 并发、进程匹配、保活间隔、日志级别、地理数据加载器、全局 UA；`所有订阅` 视图收纳本机「测速链接」；`当前订阅` 视图底部挂载 M2 保留的 `YamlOverrideActions`：「查看最终生效 YAML / 查看订阅原文 / 覆写 YAML（高级）」）。
4. **Task 3（彻底清理旧配置页）**：删除旧 `lib/views/config/config.dart`（49 行）与 `lib/views/config/general.dart`（979 行），净删千行旧代码。

---

## Task 0：顶部作用范围提示体系 + 工具首页文案重审

### 0.1 顶部作用范围提示体系（覆盖 DNS / 网络 / 端口 / 高级 / 覆写 YAML）
- 在 `lib/services/settings/settings_apply_queue.dart` 中：
  - 新增 `enum SettingsEditScope { currentProfile, allProfiles, device }`；
  - `SettingsApplyStatus` 新增两个向后兼容的可选字段：`final SettingsEditScope? scope;` 与 `final int revision;`（默认 `scope = null`、`revision = 0`，不破坏任何既有单测）。
  - 在 `SettingsApplyQueue.change(Config previous, Config next)` 中，直接通过真实 diff 自动推断本次修改的作用范围（单源真相，不靠页面手工传参、零失步风险）：
    - 仅 `configOverrides.profiles` 变化 → `SettingsEditScope.currentProfile`
    - 仅 `configOverrides.global` 变化 → `SettingsEditScope.allProfiles`
    - 仅 `vpnProps` / `networkProps` / `patchClashConfig.tun` 等本机运行字段变化 → `SettingsEditScope.device`
    - 其他混合变化 → `null`
  - 发出 `applying`、`applied`、`deferred` 状态时携带最新的 `scope` 与当前 `_revision`（注意：`deferred` 仍由 `_deferred()` 发出，但把 `revision: _revision` 与 `scope: _lastScope` 带上）。
- 在 `lib/widgets/settings_apply_status.dart`（`SettingsApplyFeedback`）中：
  - 将 `deferred` 去重条件升级为 `status.phase == SettingsApplyPhase.deferred && previous?.phase == status.phase && previous?.revision == status.revision`：
    - 同一 `revision` 的重绑/重放依然不刷屏；
    - 停运态下的每一次新编辑（哪怕连续改多个开关或在单订阅/全局之间切换）都会弹出精准的顶部轻提示！
  - 按 `scope` 精确渲染顶部轻提示（严禁底部 `SnackBar`）：
    - **`applied`（运行中已生效）**：
      - `currentProfile` → `仅对当前订阅生效`（英文：`Applied to current profile only`）
      - `allProfiles` → `已作为全局覆写生效（所有订阅）`（英文：`Applied globally to all profiles`）
      - `device` → `本机设置已生效`（英文：`Device settings applied`）
      - `null` → `设置已生效`（英文：`Settings applied`）
    - **`deferred`（未运行时已保存）**：
      - `currentProfile` → `已保存至当前订阅，启动后生效`（英文：`Saved to current profile; applies on start`）
      - `allProfiles` → `已保存为全局覆写（所有订阅），启动后生效`（英文：`Saved globally for all profiles; applies on start`）
      - `device` → `本机设置已保存，启动后生效`（英文：`Device settings saved; applies on start`）
      - `null` → `设置已保存，下次启动或恢复时生效`（英文：`Saved; applies on next start or resume`）
    - **`applying && reconnect`（VPN 重连中）**：
      - `currentProfile` → `正在应用至当前订阅，VPN 将短暂重连`
      - `allProfiles` → `正在应用全局覆写，VPN 将短暂重连`
      - `device` → `正在应用本机设置，VPN 将短暂重连`
      - `null` → `正在应用设置，VPN 将短暂重连`
  - 对于不经过 `SettingsApplyQueue` 的纯本机偏好（例如「测速链接」`appSettingProps.testUrl`），保存成功后直接调用 `globalState.showNotifier(settingsText(context, '本机测速链接已保存', 'Device test URL saved'))`。

### 0.2 工具首页一级菜单全面重审（`lib/views/tools.dart`）
- 按「左侧标题直白清晰 + 右侧总结性文案覆盖核心能力」重审每一行（同步去掉 `tools.dart` 里仅为 `Fake-IP` 摘要保留的弱监听 `effectiveConfigProvider` 复杂度，页面更轻更稳！）：
  - **运行工具**：保持四宫格（请求 · 连接 · 资源 · 日志）
  - **网络连接**：
    - `网络与 VPN` — `IPv6 · 嗅探 · VPN`（英文：`IPv6 · Sniffing · VPN`）
    - `DNS` — `解析 · 策略 · Hosts`（英文：`Resolver · Policy · Hosts`）
    - `端口与局域网` — `代理端口 · 局域网 · 认证`（英文：`Ports · LAN · Auth`） → 打开新 `const PortsPage()`
    - `分应用代理`（英文：`Per-app proxy`） — `!access.enable` 显示 **`全部应用`**（英文：`All apps`），启用时显示 `仅选中` / `排除所选` → 打开既有 `const AccessView()`
  - **代理与分流**：
    - `订阅覆写与脚本` — `规则 · 脚本`（暂保持指向既有 `AdvancedConfigView`，M5 扁平化拆出）
    - `高级设置`（英文：`Advanced`） — `内核参数 · 覆写 YAML`（英文：`Core options · Override YAML`） → 打开新 `const AdvancedPage()`（`tools_icons.dart` 新增对应简洁线条图标 `ToolGlyph.advancedSettings` 或合理复用并区分 `config` / `advanced`）
  - **应用与维护**：
    - `应用程序` — `启动 · 流量统计 · 清理`（英文：`Startup · Traffic · Cache`）
    - `主题` — 保持当前模式状态（`跟随系统` / `浅色` / `深色`）
    - `语言` — 保持当前语言状态（`跟随系统` / `简体中文` / `English`）
    - `备份与恢复` — `WebDAV · 本地导入导出`（英文：`WebDAV · Local files`）
    - `开发者选项`（开启时）— `调试与日志工具`（英文：`Diagnostics & tools`）
    - `关于` — `版本 · 源码 · 许可`（英文：`Version · Source · License`）
- 同步更新 `_destination` 与 `_keywords`：
  - `mixed-port`、`port`、`socks-port`、`allow-lan`、`authentication`、`external-controller` → 命中 `端口与局域网`；
  - `unified-delay`、`tcp-concurrent`、`find-process-mode`、`log-level`、`keep-alive-interval`、`geodata-loader`、`global-ua`、`appSettingProps.testUrl` 以及关键词 `yaml` / `源码` / `覆写 yaml` / `高级设置` → 命中 `高级设置`。

---

## Task 1：全新「端口与局域网」页（`ports_page.dart` + `ports_editors.dart`）

新建文件（每个严格 **≤ 450 行**）：
- `lib/views/config/ports_page.dart`
- `lib/views/config/ports_editors.dart`

### 1.1 顶部栏与范围切换（严格对齐 M1.5 / M3.5）
- 标题：`端口与局域网`（`Ports & LAN`）。
- 顶部右侧：
  - 有当前订阅时显示 `YAML`：点击弹出居中 `ConfigYamlDialog`，仅输出端口与局域网相关生效片段（`mixed-port`、`port`、`socks-port`、`allow-lan`、`external-controller`、`authentication`）；**安全红线：`authentication` 中的密码部分必须在 YAML 预览中脱敏为 `user:••••••`，绝不暴露明文密码！**
  - 当前作用范围存在端口/局域网覆写时显示 `清空覆写`：居中 `CommonDialog` 确认弹窗，说明仅清空当前范围的端口与局域网覆写。
- 顶部 `ConfigScopeBar`（`当前订阅 · <订阅名>` | `所有订阅`；无订阅时自动展示 `所有订阅` 视图并显示顶部轻提示）。

### 1.2 分组与字段规范
- **分组 1：代理端口**
  1. **混合代理端口**（`mixed-port`，当前订阅 & 所有订阅均可配）：
     - 副标题：`mixed-port`；若发生端口避让或自动分配（`field.constraint != null`，例如 `自动选择端口 7892`），在副标题同行/换行显示该提示；
     - 右侧值：配置为 `0` 时显示 `自动 (${field.value})`，否则显示 `${field.configuredValue}`；缺省自动分配时显示 `自动补全` 胶囊。
     - 点击弹出居中磨砂 `CommonDialog` 数字输入（独立 `SurgeField` 标题，支持 `0` 自动分配或 `1024–65535`，检测不与当前生效的 `port`/`socks-port` 冲突；提供「恢复原值 / 清除覆写」）。
  2. **独立 HTTP / SOCKS 端口**（`port`、`socks-port`，**仅当前订阅显示**，避免跨订阅冲突）：
     - 首屏收口为 1 行 `ConfigSelectTile`：副标题 `port · socks-port`（未设置时右侧显示 `未启用`；有非 0 值时预览如 `HTTP 7891 · SOCKS 7892`），长按可同时恢复 `port` 与 `socks-port`。
     - 点击弹出居中磨砂 `CommonDialog`（仿 M3.5 嗅探端口弹窗风格：2 个独立 `SurgeField`：`HTTP 端口 (port)` 与 `SOCKS 端口 (socks-port)`，填 `0` 或留空代表关闭，否则校验 `1024–65535` 且不与 `mixed-port` 及彼此冲突）。
- **分组 2：局域网共享与控制**
  3. **允许局域网连接**（`allow-lan`，当前订阅 & 所有订阅均可配）：
     - 行内开关；副标题 `allow-lan`；当处于 `当前订阅`（或有效预览）且 `allow-lan == true` 且 `authentication` 为空时，副标题温和提示 `allow-lan · 未设置认证账号，同局域网设备可直接连接`。
  4. **局域网认证账号**（`authentication`，**仅当前订阅显示！严禁进入 `所有订阅` 与 `globalAllowedKeys`！**）：
     - 副标题 `authentication`；有账号时预览脱敏用户名（如 `alice · bob`，**绝不显示密码**），右侧显示 `未设置` 或 `N 个账号`。
     - 点击弹出居中磨砂弹窗（列表展示 `username · ••••••` + 删除按钮 + 「添加账号」居中子弹窗含「用户名」与「密码」两个独立 `SurgeField`（密码框 `obscureText: true` 带显隐切换，校验非空、用户名不含 `:` 与空白字符、密码不含空白字符），支持「恢复原值」）。
  5. **本地控制端口**（`external-controller`，当前订阅 & 所有订阅均可配）：
     - 行内开关：开启时若订阅已有合法 `127.0.0.1:<port>` 则沿用，否则写 `127.0.0.1:9090`；关闭时写 `''`。
     - 副标题：`external-controller · 仅监听本机 127.0.0.1`（若原订阅写了非回环地址触发 `field.constraint`，优先展示约束提示）。
- **后端校验加固（`lib/services/mihomo_config/config_overrides.dart`）**：
  - 确认 `authentication`、`port`、`socks-port` **绝不在** `globalAllowedKeys` 中；
  - 校验 `mixed-port` 为 `0 <= v <= 65535`（`0` 或 `1024..65535`）；
  - 校验 `external-controller` 端口范围 `1..65535`（不能接受 `127.0.0.1:99999`）。

---

## Task 2：全新「高级设置」页（`advanced_page.dart` + `advanced_editors.dart`）

新建文件（每个严格 **≤ 450 行**）：
- `lib/views/config/advanced_page.dart`
- `lib/views/config/advanced_editors.dart`

### 2.1 顶部栏与范围切换
- 标题：`高级设置`（`Advanced`）。
- 顶部右侧：当前作用范围存在高级内核项覆写时显示 `清空覆写`（居中 `CommonDialog` 确认弹窗，**明确说明仅清空当前范围的高级设置覆写，不清空覆写 YAML / DNS / 网络 / 端口**）。
- 顶部 `ConfigScopeBar`（`当前订阅 · <订阅名>` | `所有订阅`；无订阅时自动切到 `所有订阅` 视图）。

### 2.2 分组与字段规范（全部已在 `globalAllowedKeys`，两边对齐齐全！）
- **分组 1：连接与性能**（当前订阅 & 所有订阅均显示）：
  1. **统一延迟**（`unified-delay`）— 行内开关，副标题 `unified-delay`
  2. **TCP 并发连接**（`tcp-concurrent`）— 行内开关，副标题 `tcp-concurrent`
  3. **进程匹配模式**（`find-process-mode`）— `ConfigSelectTile`，副标题 `find-process-mode`，居中 `ConfigOptionDialog<String>`：
     - `strict`（严格匹配，推荐）
     - `always`（始终匹配）
     - `off`（关闭）
  4. **保活间隔**（`keep-alive-interval`）— `ConfigSelectTile`，副标题 `keep-alive-interval`，右侧显示 `${v} 秒`（`0` 显示 `关闭`），居中数字输入弹窗（校验 `0–3600` 秒，支持恢复原值）。
- **分组 2：日志与内核参数**（当前订阅 & 所有订阅均显示）：
  5. **日志级别**（`log-level`）— `ConfigSelectTile`，副标题 `log-level`，居中 `ConfigOptionDialog<String>`（`silent` / `error` / `warning` / `info` / `debug`，配简明中文说明）。
  6. **地理数据加载器**（`geodata-loader`）— `ConfigSelectTile`，副标题 `geodata-loader`，居中 `ConfigOptionDialog<String>`（`memconservative` 省内存模式，推荐 / `standard` 标准模式）。
  7. **全局用户代理（UA）**（`global-ua`）— `ConfigSelectTile`，副标题 `global-ua`，居中选项+自定义输入弹窗（常用项：`SlClash`、`clash.meta`、`clash-verge/v2.4.2` + 支持自定义文本输入，非空且不含换行/凭据）。
- **分组 3（仅 `所有订阅` 视图，与 M1.5/M3.5 一致）：测速（本机）**：
  8. **测速链接**（`appSettingProps.testUrl`）— `ConfigSelectTile`，**隐私保护：副标题/右侧仅展示协议+域名摘要（如 `gstatic.com`，隐藏路径与查询参数）**；点击弹出居中磨砂文本输入弹窗（校验合法 `http://` 或 `https://` URL，提供「恢复默认」恢复 `defaultTestUrl`）。
- **分组 4（仅 `当前订阅` 视图且有当前订阅时显示）：配置源码与高级覆写**：
  - 直接复用 M2 保留的 `lib/views/config/yaml_override_actions.dart`（`YamlOverrideActions` + `overrideScopeProvider`）：
  9. **查看最终生效 YAML** — 副标题 `查看合成后的完整运行配置` → `actions.view(original: false)`
  10. **查看订阅原文** — 副标题 `只读查看未修改的订阅源文件` → `actions.view(original: true)`
  11. **覆写 YAML（高级）** — 副标题 `补充编辑其余 Mihomo 高级字段（仅当前订阅）`，右侧显示 `已配置` / `未设置`（有配置时贴 `已修改` 胶囊并支持长按清除）→ `actions.edit()`
- **后端校验加固（`config_overrides.dart`）**：
  - 为 `find-process-mode`、`log-level`、`geodata-loader`、`keep-alive-interval`（`0..3600`）、`global-ua`（安全非空单行文本）加上严格白名单/范围校验。

---

## Task 3：清理旧文件与测试迁移

1. **删除旧文件**：
   - 删除 `lib/views/config/config.dart`（49 行）
   - 删除 `lib/views/config/general.dart`（979 行）
   - 保留 `lib/views/config/settings_groups.dart` 与 `settings_icons.dart`（`application_setting.dart` 与 M5 待替换的 `advanced.dart` 仍依赖它们）。
2. **更新既有测试**：
   - 更新 `test/views/settings_groups_test.dart`（移除已删 `ConfigView` 用例，保留 `AdvancedConfigView` 用例）。
   - 更新 `test/views/tools_home_test.dart` 与 `test/views/tools_settings_test.dart`（对齐新的标题与右侧总结性文案、`PortsPage` 与 `AdvancedPage` 跳转、搜索命中）。
   - 更新 `test/settings/settings_ui_test.dart` 与 `test/settings/settings_apply_queue_test.dart`（覆盖新增的作用范围顶部提示：当前订阅 / 全局覆写 / 本机设置，以及停运态连续修改均触发提示）。

---

## 验证、截图与交付标准

### 新增测试（`test/views/ports_page_test.dart` + `test/views/advanced_page_test.dart`）
必须覆盖：
1. **PortsPage**：
   - `mixed-port` 自动避让提示、自定义端口校验与冲突拦截、改回原值清除 `已修改`；
   - 独立 `port` / `socks-port` 居中双输入框编辑（仅当前订阅可见）；
   - `allow-lan` 开启无认证时的温和风险提示；
   - `authentication` 仅当前订阅可见（`所有订阅` 绝不出现且 `ConfigOverrides.setField('authentication', ...)` 拒绝全局写入）、列表/预览/YAML 均脱敏零明文密码泄漏；
   - `external-controller` 开关仅允许 `127.0.0.1` 回环。
2. **AdvancedPage**：
   - 7 项内核参数在 `当前订阅` 与 `所有订阅` 双视图下均正常展示与保存、改回继承值清除 `已修改`；
   - `测速链接` 仅在 `所有订阅`（本机）视图可见，摘要隐藏路径/参数；
   - 「查看最终生效 YAML / 查看订阅原文 / 覆写 YAML（高级）」仅在 `当前订阅` 视图可见且走通 `YamlOverrideActions`；
   - 320 dp 窄屏 & 深浅色无溢出、零底部 `SnackBar`、零底部 sheet。
3. **作用范围顶部提示**：
   - 运行中改当前订阅 → `仅对当前订阅生效`；改所有订阅 → `已作为全局覆写生效（所有订阅）`；改本机 VPN → `本机设置已生效`；
   - 停运态连续改 2 次（先改当前订阅再改全局覆写）→ 两次均弹出对应范围的「启动后生效」顶部提示，不静默吞掉第 2 次。

### 必跑检查清单
1. `python3 scripts/check_tools_v2_guardrails.py`（10/10 基线 Mihomo 补丁零新增、作用域内单文件 ≤ 500 行、零禁用 UI 黑话）
2. `flutter analyze`（零错误零警告）
3. 全套相关单测与组件测试通过（含 `ports_page_test.dart`、`advanced_page_test.dart`、`dns_page_test.dart`、`network_page_test.dart`、`tools_home_test.dart`、`yaml_override_actions_test.dart`、`settings_ui_test.dart`、`settings_apply_queue_test.dart`、`config_pipeline_test.dart`）
4. 生成 **4 张组件截图**并独立视觉复审：
   - `tools_home_m4.png`（更新后的工具首页：新标题与右侧总结性文案 + 新增高级设置）
   - `ports_current.png`（端口与局域网 · 当前订阅，含脱敏认证账号与端口摘要）
   - `advanced_current.png`（高级设置 · 当前订阅，含内核参数与底部源码/覆写 YAML 入口）
   - `advanced_all.png`（高级设置 · 所有订阅，含共用内核参数与本机测速链接）
5. 构建 **ARM64 Profile APK**（校验签名、ABI、16 KB 对齐），提交并推送至 `origin/refactor/tools-v2`，**停在 M4 等待主审与用户真机验收，严禁提前开启 M5**。
