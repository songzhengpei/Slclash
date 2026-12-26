# SlClash 进阶链路排查记录（批次 5 ~ 9）

本文档承接 [stability-issues.md](stability-issues.md)（批次 1 ~ 4 界面与基础功能摸底，`STAB-001`~`STAB-025`），记录 `fix/vpn-stability` 分支上跨页面生命周期、配置合成/覆写引擎、后台自动化/持久化、Android 原生双进程服务与 Go 内核包装层的排查结果。遵循相同的**选项 A（先全量摸底不改业务代码）+ 四维来源归属**原则。

---

## 进阶问题总览

| 编号 | 批次 | 问题摘要 | 严重度 | 归属速览（FlClash 继承 / 上游已修 / Mihomo / SlClash） | 状态 |
| --- | --- | --- | --- | --- | --- |
| [STAB-026](#stab-026-clash-DeepLink-在-MaterialApp-外层调用-contexttypography-必现崩溃) | 批次 5 | `Application._initLink` 在 `MaterialApp` 之外调用 `context.typography.body`，每条 `clash://` DeepLink 100% 崩溃；`link.dart` 监听无 `onError` | **高** | 否（`51e24ef` 用 `TextStyle` 正常） / ➖ 上游正常 / 否 / **本仓排版重构引入** | 已写测试复现，待修复 |
| [STAB-027](#stab-027-HomePage-移动端硬编码深色状态栏与导航栏图标暗色模式不可见) | 批次 5 | `HomePage` 移动端 `AnnotatedRegion` 写死 `statusBarIconBrightness/systemNavigationBarIconBrightness: Brightness.dark`，覆盖外层暗色模式浅色图标 | **高** | 否 / ➖ 不适用 / 否 / **本仓外观重构引入** | 已写测试复现，待修复 |
| [STAB-028](#stab-028-启动初始化在免责声明同意前抢跑联网且拒接后仍标-isAttach-为真) | 批次 5 | `_initApp()` 在 `handleDisclaimer()` 前先触发订阅自动更新与版本检查；免责声明返回 `false` 时 `attach()` 仍设 `isAttach = true` | 中-高 | 是（`51e24ef:state.dart` L316-325） / **是**（`main` 重构启动序） / 否 / 本仓 `attach()` 记账放大 | 已写测试复现，待修复 |
| [STAB-029](#stab-029-BackBlock-用单一布尔值嵌套-SystemBackBlock-卸载其一即提前解锁返回) | 批次 5 | `BackBlock` 非引用计数，嵌套 `SystemBackBlock` 卸载内层即把 `backBlockProvider` 置 `false`；`dispose` 帧回调无容器存活检查 | 中 | 是（`51e24ef`） / **是**（`main` 移除 `SystemBackBlock`） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-030](#stab-030-订阅-20-分钟定时更新缺异常兜底与-mounted-检查) | 批次 5 | `Application._autoUpdateProfilesTask` 单次异常即永久断链；`dispose` 后异步完成仍续期泄露新定时器 | 中 | 是（`51e24ef:application.dart` L85-90） / 部分（`main` 补了 `mounted` 检查） / 否 / 否 | 已代码确认，待修复 |

---

## 批次 5：启动、生命周期与外部入口排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：应用根生命周期与 DeepLink（[application.dart](../lib/application.dart)、[link.dart](../lib/common/link.dart)、[subscription_link.dart](../lib/common/subscription_link.dart)）、主容器与底栏/系统栏（[home.dart](../lib/pages/home.dart)）、扫码页（[scan.dart](../lib/pages/scan.dart)）、系统返回拦截（[pop_scope.dart](../lib/widgets/pop_scope.dart)、[app.dart](../lib/providers/app.dart)）、全局管理器（`lib/manager/`：`app_manager`、`core_manager`、`connectivity_manager`、`status_manager`、`theme_manager`、`tile_manager`、`vpn_manager`、`android_manager`）、冷启动挂载（[state.dart](../lib/state.dart)）与 Android 宿主（[HostActivity.kt](../android/app/src/main/kotlin/com/follow/clash/HostActivity.kt)、[AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml)）。
- **自动化验证**：
  - 既有套件：`startup_attachment_test`、`subscription_scan_test`、`startup_disclaimer_test`（**4 项通过**）；
  - 新增批次 5 审计测试：[test/batch5_lifecycle_entry_audit_test.dart](../test/batch5_lifecycle_entry_audit_test.dart)（**6 项通过**，覆盖基线 + `STAB-026`~`STAB-029` 复现）。
- **确认主链路正常的部分**：`SubscriptionLink.parse` 协议与控制字符校验、`ScanPage` 相机重试与文本二维码解析、`CoreManager` 前后台/页面可见性日志与请求流租约控制、`TileManager` 快捷操作透传、`StatusManager` 消息队列与去重、`HostActivity` `onNewIntent` `setIntent(intent)` 传递。

### STAB-026: `clash://` DeepLink 在 `MaterialApp` 外层调用 `context.typography` 必现崩溃

- **代码定位**：[lib/application.dart](../lib/application.dart#L312-L337)、[lib/theme/typography/typography_context.dart](../lib/theme/typography/typography_context.dart#L6-L13)、[lib/common/link.dart](../lib/common/link.dart#L19-L29)
- **现象与复现**：`ApplicationState` 位于 `MaterialApp` 之上，其 `context` 对应的 `Theme.of(context)` 是默认 fallback 主题，**未注册 `SurgeTypography` 扩展**。`_initLink()` 收到任何 `clash://install-config`、`clashmeta://` 或 `flclash://` 一键导入链接时，执行 `context.typography.body` 必然抛出 `AssertionError`（Debug）/ `Null check operator used on a null value`（Release），一键导入订阅 100% 崩溃；另 `link.dart` `uriLinkStream.listen` 未传 `onError`。
- **自动化复现**：[batch5_lifecycle_entry_audit_test.dart](../test/batch5_lifecycle_entry_audit_test.dart) 中 `STAB-026` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef:application.dart` L70 与 `main` L98 均用 `TextStyle(color: ...)` 不崩溃；仅 `link.dart` 无 `onError` 继承）｜上游已修 **➖ 上游正常**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓排版重构误在 `MaterialApp` 外层调用 `context.typography`）**。

### STAB-027: `HomePage` 移动端硬编码深色状态栏与导航栏图标，暗色模式不可见

- **代码定位**：[lib/pages/home.dart](../lib/pages/home.dart#L84-L94)（对比 [lib/application.dart](../lib/application.dart#L73-L86)、[lib/manager/theme_manager.dart](../lib/manager/theme_manager.dart#L29-L56)）
- **现象与复现**：外层 `Application` 与 `ThemeManager` 均正确按明暗主题计算 `iconBrightness`，但内层 `HomePage` 移动端包裹了一层硬编码 `statusBarIconBrightness: Brightness.dark` / `systemNavigationBarIconBrightness: Brightness.dark` 的 `AnnotatedRegion`，导致暗色模式下深黑背景叠加黑色系统栏图标，时间/电量/信号几乎不可见。
- **自动化复现**：[batch5_lifecycle_entry_audit_test.dart](../test/batch5_lifecycle_entry_audit_test.dart) 中 `STAB-027` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef` 与 `main` 均无此硬编码）｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓底栏外观改造引入）**。

### STAB-028: 启动初始化在免责声明同意前抢跑联网，且拒绝后仍标 `isAttach = true`

- **代码定位**：[lib/state.dart](../lib/state.dart#L410-L455)
- **现象与复现**：`_initApp()` 先异步发起 `autoUpdateProfiles()` 和 `autoCheckUpdate()`，之后才 `await _handleFailedPreference()` 与 `if (!await handleDisclaimer()) return;`。首次启动未同意免责声明即已发出网络请求，且可能与免责声明弹窗竞态；若用户未同意导致早退，`attach()` 仍将 `isAttach = true` 并记录 `DiagnosticEvent.appReady`。
- **自动化复现**：[batch5_lifecycle_entry_audit_test.dart](../test/batch5_lifecycle_entry_audit_test.dart) 中 `STAB-028` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:state.dart` L316-325 一致）｜上游已修 **是**（`main` 重构启动序）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大（本仓新增 `attach()` `isAttach` / `appReady` 记账未区分早退）**。

### STAB-029: `BackBlock` 用单一布尔值，嵌套 `SystemBackBlock` 卸载其一即提前解锁返回

- **代码定位**：[lib/providers/app.dart](../lib/providers/app.dart#L320-L333)、[lib/widgets/pop_scope.dart](../lib/widgets/pop_scope.dart#L47-L77)
- **现象与复现**：`BackBlock` 仅保存单个 `bool` 而非引用计数。多个 `SystemBackBlock` 同时存在时，卸载内层即调用 `unBackBlock()` 将全局置为 `false`，使外层阻断失效；另 `dispose()` 的帧回调未校验容器是否已释放。
- **自动化复现**：[batch5_lifecycle_entry_audit_test.dart](../test/batch5_lifecycle_entry_audit_test.dart) 中 `STAB-029` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef` 一致）｜上游已修 **是**（`main` 移除 `SystemBackBlock`）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-030: 订阅 20 分钟定时更新缺异常兜底与 `mounted` 检查

- **代码定位**：[lib/application.dart](../lib/application.dart#L339-L346)
- **现象与复现**：`_autoUpdateProfilesTask()` 在 `Timer` 回调内直接 `await autoUpdateProfiles(); _autoUpdateProfilesTask();`。一旦单次调用抛异常，递归定时器链即永久中断；若等待期间 `ApplicationState` 已 `dispose`，完成后仍会创建新的 20 分钟定时器泄露。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:application.dart` L85-90 一致）｜上游已修 **部分已修**（`main` L118-120 已加 `if (!mounted) return;`，未加 `try/finally`）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### 批次 5 实机必测清单（Android 真机）

1. **DeepLink 一键导入**：在浏览器/Telegram 点击 `clash://install-config?url=...&name=...`（冷启动与热后台两种状态），验证弹出确认框并成功添加订阅。
2. **暗色模式系统栏**：切换深色模式，检查首页与二级页顶部状态栏（时间/电量/信号）与底部导航栏图标是否清晰可见。
3. **首次启动与前后台恢复**：清除数据首次打开，核对免责声明同意前无弹窗抢跑；开启 VPN 后杀 UI 进程或切后台 5 分钟返回，核对 UI 与 `:remote` 会话自动对齐。
4. **扫码页权限与相册**：拒绝相机权限后用「从相册选择」扫订阅二维码；授权相机后切后台再返回验证相机正常恢复。
