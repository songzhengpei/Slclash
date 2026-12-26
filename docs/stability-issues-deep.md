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
| [STAB-031](#stab-031-JS-覆写引擎每次执行泄漏-QuickJS-原生运行时且缺少返回值类型保护) | 批次 6 | `handleEvaluate` 每次创建 `getJavascriptRuntime()` 从不 `dispose()`，反复应用/刷新配置持续泄漏原生内存；非 `Map` 返回值直抛 `TypeError` | **高** | 是（`51e24ef:javascript.dart` 完全一致） / **是**（`main` 移除该文件） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-032](#stab-032-配置合成管道缺少异常-YAML-类型防护导致抛出原始-TypeErrorNoSuchMethodError) | 批次 6 | `synthesizeEffectiveConfig` 与 `_makeRealProfileTask` 对 `dns`/`nameserver`/`proxy-providers`/`sniffer`/`listeners`/`rules` 多处未校验直接强转或下标索引 | **高** | 部分（`rules` 强转继承 `51e24ef:task.dart` L224） / **是**（`main` 重构） / 否 / **管道主体为本仓新增** | 已写测试复现，待修复 |
| [STAB-033](#stab-033-批量更新订阅无单条错误隔离且并发更新-finally-误清活跃加载态) | 批次 6 | `updateProfiles()` 串行无 `try/catch`，首条失败即中断后续全部订阅；`updateProfile()` `finally` 无条件清 `isUpdatingProvider` 覆盖并发更新加载态 | 中-高 | 是（`51e24ef:action.dart` L885-911） / **是**（`main` `profiles.dart` L138 补 `catchError`） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-034](#stab-034-标准覆写规则-MATCH-占位符在无-MATCH-兜底订阅中落盘为无效目标) | 批次 6 | 订阅不含 `MATCH` 规则时，`addedRules` 中目标为 `MATCH` 的占位规则无法替换，原样落盘 `...,MATCH` 导致内核校验拒载 | 中 | 是（`51e24ef:task.dart` L227-261） / **是**（`main` 重构规则合成） / 否（内核拒绝未知目标属预期） / 否 | 已写测试复现，待修复 |
| [STAB-035](#stab-035-MediaCheckCachepurgeExpired-永不清理过期健康样本且历史评分无-TTL-截断) | 批次 7 | `purgeExpired()` 仅在 `samples.isEmpty` 时删条目且不裁剪过期样本，超过 7 天 TTL 的旧节点永久滞留并持续计为「历史稳定低延迟」 | 中-高 | 否 / ➖ 不适用 / 否 / **本仓新增（媒体健康缓存）** | 已写测试复现，待修复 |
| [STAB-036](#stab-036-SmartAutoStopManager-在-Android-网络切换时无防抖无并发锁无异常兜底) | 批次 7 | `Connectivity` 流无 `onError`，Android 每次网络事件直接 `unawaited(reevaluateNow())`，无防抖/无并发锁/无 `try/catch` | 中-高 | 否 / ➖ 不适用 / 否 / **本仓新增（智能暂停）** | 已写测试复现，待修复 |
| [STAB-037](#stab-037-RulesDaoputProfileDisabledRule-误用-added-场景且覆盖恢复遗漏空集与快照清理) | 批次 7 | `putProfileDisabledRule` 误传 `RuleScene.added`；`Database.restore` 全空跳过覆盖；`restoreProfilesOnly` 空 links 丢 rules 且不删快照 | 中 | 部分（`rules.dart` 与 `restore` 继承 `51e24ef`） / **是**（`main` 移除该接口并重写恢复） / 否 / `restoreProfilesOnly` 为本仓新增 | 已写测试复现，待修复 |
| [STAB-038](#stab-038-PreferencesgetConfig-缺反序列化容错且初始化失败后永久锁死为-null) | 批次 7 | `getConfig()` 调用 `Config.fromJson` 无 `try/catch`，字段损坏直抛异常；`_internal()` 异常永久完成 `Completer(null)` 永不重试 | 中 | 是（`51e24ef:preferences.dart` L11-80） / **是**（`main` 重写） / 否 / 否 | 已写测试复现，待修复 |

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

---

## 批次 6：配置合成、订阅刷新与覆写引擎排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：配置合成与差异引擎（[config_pipeline.dart](../lib/services/mihomo_config/config_pipeline.dart)、[config_overrides.dart](../lib/services/mihomo_config/config_overrides.dart)、[effective_config.dart](../lib/services/mihomo_config/effective_config.dart)、[runtime_config_patch.dart](../lib/services/mihomo_config/runtime_config_patch.dart)、[source_config.dart](../lib/services/mihomo_config/source_config.dart)、[structural_config_diff.dart](../lib/services/mihomo_config/structural_config_diff.dart)）、规则/代理组与覆写执行（[task.dart](../lib/common/task.dart)、[javascript.dart](../lib/common/javascript.dart)、[setup_action.dart](../lib/providers/actions/setup_action.dart)）、订阅原子提交与并发栅栏（[profiles_action.dart](../lib/providers/actions/profiles_action.dart)、[profile_source_commit.dart](../lib/services/profile_source_commit.dart)、[profile_source_journal.dart](../lib/services/profile_source_journal.dart)、[profile_source_mutation.dart](../lib/services/profile_source_mutation.dart)）、运行时设置提交契约（[settings_commit.dart](../lib/services/settings/settings_commit.dart)、[settings_contract.dart](../lib/services/settings/settings_contract.dart)、[settings_apply_queue.dart](../lib/services/settings/settings_apply_queue.dart)）。
- **自动化验证**：
  - 既有套件：`test/mihomo/`、`test/settings/`、`profile_source_mutation_test`、`profile_source_core_readiness_test`（**301 项通过**，3 项 skip）；
  - 新增批次 6 审计测试：[test/batch6_config_overwrite_audit_test.dart](../test/batch6_config_overwrite_audit_test.dart)（**7 项通过**，覆盖合成基线 + `STAB-031`~`STAB-034` 复现）。
- **确认主链路正常的部分**：`ProfileSourceMutationOwner` 按订阅 ID 隔离串行与代际取代、`_ProfileSourceJournal` 两阶段 WAL 落盘与崩溃恢复、`source_config` 单快照源码保留合并、`settingsApplyKind` / `hotSettingsDelta` 热更新判定与回滚契约。

### STAB-031: JS 覆写引擎每次执行泄漏 QuickJS 原生运行时且缺少返回值类型保护

- **代码定位**：[lib/common/javascript.dart](../lib/common/javascript.dart#L6-L27)（调用点 [lib/providers/actions/setup_action.dart](../lib/providers/actions/setup_action.dart#L1117-L1137)）
- **现象与复现**：`handleEvaluate()` 每次调用均通过 `getJavascriptRuntime()` 新建一个 QuickJS 原生 FFI 运行时，但成功与异常路径**均未调用 `runtime.dispose()`**，启用脚本覆写后每次应用配置、预览、修改设置或定时刷新订阅都会永久泄漏原生堆内存。此外，当用户脚本的 `main(config)` 未返回 `Map`（如漏写 `return config` 返回 `undefined`/`null` 或返回非对象）时，直接执行 `Map<String, dynamic>.from(res.rawResult)` 抛出 `TypeError` 而非安全回退或给出清晰错误。
- **自动化复现**：[batch6_config_overwrite_audit_test.dart](../test/batch6_config_overwrite_audit_test.dart) 中 `STAB-031` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/common/javascript.dart` 完全一致）｜上游已修 **是**（`main` 已移除该文件）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-032: 配置合成管道缺少异常 YAML 类型防护，导致抛出原始 `TypeError`/`NoSuchMethodError`

- **代码定位**：[lib/services/mihomo_config/config_pipeline.dart](../lib/services/mihomo_config/config_pipeline.dart#L102)（及 L119、L131、L199-L206、L235、L261-L267、L299-L303）、[lib/common/task.dart](../lib/common/task.dart#L114)
- **现象与复现**：`synthesizeEffectiveConfig` 预期对非法配置抛出 `FormatException`，但对以下字段缺少类型守卫，直接强转或动态下标索引导致原始运行时异常（`TypeError` / `NoSuchMethodError`）：`dns: false`（标量）、`dns.nameserver: "223.5.5.5"`（字符串而非列表）、`proxy-providers: { sub1: null }`（空键值）、`sniffer.sniff.HTTP: null`、`listeners: ["bad"]`（`mixed-port: 0` 自动选端口时）以及 `_makeRealProfileTask` 中 `rawConfig['rules']` 含非字符串元素（如 `[12345]`）。手搓订阅或局部 `yamlPatch` 书写失误时极易触发。
- **自动化复现**：[batch6_config_overwrite_audit_test.dart](../test/batch6_config_overwrite_audit_test.dart) 中 `STAB-032` 6 组用例全部复现。
- **四维来源归属**：继承 FlClash **部分**（`task.dart` L114 `List<String>.from(rawConfig['rules'])` 继承 `51e24ef:task.dart` L224）｜上游已修 **是**（`main` 已重构）｜继承 Mihomo **否**｜SlClash 引入 **是（`config_pipeline.dart` 主体为本仓新增）**。

### STAB-033: 批量更新订阅无单条错误隔离，且并发更新 `finally` 误清活跃加载态

- **代码定位**：[lib/providers/actions/profiles_action.dart](../lib/providers/actions/profiles_action.dart#L139-L144)、[L166-L168](../lib/providers/actions/profiles_action.dart#L166-L168)、[L255-L258](../lib/providers/actions/profiles_action.dart#L255-L258)
- **现象与复现**：
  1. `updateProfiles()`（「全部更新」）顺序遍历全部远程订阅且**无单条 `try/catch`**（对比 `autoUpdateProfiles()` 有逐条容错）；只要前序任意一条订阅失效/超时/500，后续订阅全部被跳过不会更新。
  2. `updateProfile()` 的 `finally` 无条件将 `isUpdatingProvider(profile.updatingKey)` 设为 `false`，未判断是否 `showLoading == true` 以及当前 `token` 是否仍为最新；当较早的慢请求被取代或静默更新（`showLoading: false`）结束时，会提前关掉当前活跃手动更新的加载状态。
- **自动化复现**：[batch6_config_overwrite_audit_test.dart](../test/batch6_config_overwrite_audit_test.dart) 中 `STAB-033` 已通过本地环回 HTTP 服务完整复现两项问题。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/providers/action.dart` L885-911 一致）｜上游已修 **是**（`main:lib/providers/actions/profiles.dart` L138 已加 `catchError` 隔离单条失败）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-034: 标准覆写规则 `MATCH` 占位符在无 `MATCH` 兜底订阅中落盘为无效目标

- **代码定位**：[lib/common/task.dart](../lib/common/task.dart#L116-L152)
- **现象与复现**：标准覆写模式允许新增规则以 `MATCH` 作为目标占位符，意图替换为订阅末尾 `MATCH,<target>` 的实际出站组。当订阅本身不含 `MATCH` 规则（例如极简节点订阅、仅含规则集或手搓无兜底规则的配置）时，`replacementTarget` 为 `null`，代码直接把 `DOMAIN,xxx,MATCH` 原样写入 `rules`。Mihomo 内核不认 `MATCH` 为合法代理名（仅认 `DIRECT`/`REJECT`/`PASS` 等），配置应用会因 `proxy [MATCH] not found` 失败。
- **自动化复现**：[batch6_config_overwrite_audit_test.dart](../test/batch6_config_overwrite_audit_test.dart) 中 `STAB-034` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/common/task.dart` L227-261 一致）｜上游已修 **是**（`main` 重构规则覆写模型）｜继承 Mihomo **否**（内核拒绝不存在的代理目标属正常语义）｜SlClash 引入 **否**。

### 批次 6 实机必测清单（Android 真机）

1. **JS 脚本覆写稳定性**：配置含脚本覆写的订阅，连续切换/修改设置 20 次并观察内存占用；测试脚本漏写 `return config` 时的错误提示与回退表现。
2. **多订阅「全部更新」容错**：同时添加 1 个失效 URL 订阅与 1 个正常订阅，点击「全部更新」，核对正常订阅是否被连带中断。
3. **手搓/极简订阅标准覆写**：导入不含 `MATCH` 规则的订阅并添加默认目标规则，验证应用配置是否报错。
4. **异常局部 YAML 覆写**：在某订阅的 YAML 补丁中写入 `dns: false` 或空 `proxy-providers` 项，核对错误提示是否可读且不触发未捕获崩溃。

---

## 批次 7：智能暂停、媒体/健康检测与本地数据持久化排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：智能暂停调度与网段匹配（[smart_auto_stop.dart](../lib/providers/smart_auto_stop.dart)、[network_matcher.dart](../lib/common/network_matcher.dart)）、独立定时健康观测与分项缓存（[health_observation.dart](../lib/providers/health_observation.dart)、[media_check_data.dart](../lib/common/media_check_data.dart)、[media_check_store.dart](../lib/common/media_check_store.dart)、[media_health.dart](../lib/common/media_health.dart)、[media_check_source.dart](../lib/common/media_check_source.dart)）、Provider 并发批处理与侧载（[media_probe_batch.dart](../lib/services/providers/media_probe_batch.dart)、[provider_readiness_service.dart](../lib/services/providers/provider_readiness_service.dart)、[provider_side_load.dart](../lib/services/providers/provider_side_load.dart)）、统一备份恢复与本地持久化（[restore_service.dart](../lib/services/backup/restore_service.dart)、[restore_journal.dart](../lib/services/backup/restore_journal.dart)、[unified_backup_service.dart](../lib/services/backup/unified_backup_service.dart)、[safe_zip_reader.dart](../lib/services/backup/safe_zip_reader.dart)、[database.dart](../lib/database/database.dart)、[rules.dart](../lib/database/rules.dart)、[preferences.dart](../lib/common/preferences.dart)）。
- **自动化验证**：
  - 既有套件：`smart_auto_stop_test`、`database_test`、`test/services/providers/`、`test/services/backup/`、`test/services/unified_backup_export/`、`health_observation*`（**279 项通过**）；
  - 新增批次 7 审计测试：[test/batch7_automation_persistence_audit_test.dart](../test/batch7_automation_persistence_audit_test.dart)（**7 项通过**，覆盖基线 + `STAB-035`~`STAB-038` 复现）。
- **确认主链路正常的部分**：`SafeZipReader` 路径穿越/大小炸弹/符号链接校验、`_RestoreJournal` 两阶段提交与回滚、`MediaProbeBatch` 共享槽位 `_ProbeBudget` 手动优先与租约校验、`MediaCheckCacheStore` 串行队列与 owner 隔离、`HealthObservationScheduler` 省电/移动网络/熄屏并发降档与 watchdog 兜底、`NetworkMatcher` 前导零/CIDR 边界校验。

### STAB-035: `MediaCheckCache.purgeExpired()` 永不清理过期健康样本且历史评分无 TTL 截断

- **代码定位**：[lib/common/media_check_data.dart](../lib/common/media_check_data.dart#L202-L218)、[lib/common/media_health.dart](../lib/common/media_health.dart#L69-L109)
- **现象与复现**：健康检测缓存 TTL 为 7 天（`cacheTTLHealth`），但 `purgeExpired()` 判断条目可删的条件是 `allExpired && e.samples.isEmpty` 且**不会先剔除超过 7 天的旧样本**。只要节点曾写入过任意一条健康样本，即使已过期 30 天，`e.samples` 始终非空导致条目永不被清理；同时 `MediaHealthStats.fromSamples()` 未做时间窗口截断，过期数十天的旧绿样本仍被评为 `isStableLowLatency == true` 误导选节点。
- **自动化复现**：[batch7_automation_persistence_audit_test.dart](../test/batch7_automation_persistence_audit_test.dart) 中 `STAB-035` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓新增媒体健康检测缓存）**。

### STAB-036: `SmartAutoStopManager` 在 Android 网络切换时无防抖、无并发锁、无异常兜底

- **代码定位**：[lib/providers/smart_auto_stop.dart](../lib/providers/smart_auto_stop.dart#L208-L248)
- **现象与复现**：`Connectivity().onConnectivityChanged.listen` 未设置 `onError`；在 Android 分支直接调用 `unawaited(reevaluateNow())`，既不像非 Android 分支那样有 2 秒防抖（`_debouncedCheck`），也没有并发重入锁（`_checking`）或 `try/catch`。Wi-Fi/蜂窝切换瞬间产生多条事件时会并发发出多组 `updateSmartPauseConfig` + `reevaluateSmartPause` + `reconcileNativeSession` Binder 调用，若服务瞬时断开抛 `PlatformException` 将变成未捕获异步异常。
- **自动化复现**：[batch7_automation_persistence_audit_test.dart](../test/batch7_automation_persistence_audit_test.dart) 中 `STAB-036` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓新增智能暂停模块）**。

### STAB-037: `RulesDao.putProfileDisabledRule()` 误用 `added` 场景，且覆盖恢复遗漏空集与快照清理

- **代码定位**：[lib/database/rules.dart](../lib/database/rules.dart#L157-L159)、[lib/database/database.dart](../lib/database/database.dart#L141-L232)
- **现象与复现**：
  1. `putProfileDisabledRule(profileId, rule)` 实际传参为 `scene: RuleScene.added` 而非 `RuleScene.disabled`，写入后无法被 `queryProfileDisabledRules` 查出，反而混入 `queryProfileAddedRules`。
  2. `Database.restore(..., isOverride: true)` 在全部列表为空时直接跳过 `batch`，旧表数据与快照未被清空；`Database.restoreProfilesOnly(..., isOverride: true)` 在 `rules` 非空但 `links` 为空时静默丢弃规则，且方法本身不清理 `proxyGroupsSnapshots`（仅靠外层 `RestoreService` 单独补删）。
- **自动化复现**：[batch7_automation_persistence_audit_test.dart](../test/batch7_automation_persistence_audit_test.dart) 中 `STAB-037` 已完整复现三项行为。
- **四维来源归属**：继承 FlClash **部分**（`rules.dart` L150 拼写错误与 `database.dart` L125 继承 `51e24ef`）｜上游已修 **是**（`main` 移除 `putProfileDisabledRule` 并重写恢复逻辑）｜继承 Mihomo **否**｜SlClash 引入 **部分（`restoreProfilesOnly` 为本仓新增）**。

### STAB-038: `Preferences.getConfig()` 缺反序列化容错，且初始化失败后永久锁死为 `null`

- **代码定位**：[lib/common/preferences.dart](../lib/common/preferences.dart#L17-L26)、[L48-L87](../lib/common/preferences.dart#L48-L87)
- **现象与复现**：`getConfigMap()` 捕获了 `json.decode` 异常返回 `null`，但 `getConfig()` 调用 `Config.fromJson(configMap)` 未做 `try/catch`；一旦持久化 JSON 存在版本回退的未知枚举或字段类型损坏，会直接抛出 `TypeError`/`FormatException`。此外 `Preferences._internal()` 在 `SharedPreferences.getInstance()` 异常时永久调用 `sharedPreferencesCompleter.complete(null)` 且无重试机制，导致整个进程生命周期内所有配置读写永久失效。
- **自动化复现**：[batch7_automation_persistence_audit_test.dart](../test/batch7_automation_persistence_audit_test.dart) 中 `STAB-038` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/common/preferences.dart` L11-80 一致）｜上游已修 **是**（`main` 已重写 `preferences.dart`）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### 批次 7 实机必测清单（Android 真机）

1. **智能暂停 Wi-Fi/5G 抖动切换**：开启智能暂停并配置可信网段，连续开关 Wi-Fi 5 次，核对日志无并发重复 `reevaluate` 或未捕获 `PlatformException`，手动「恢复」后不会立即被再次暂停。
2. **智能暂停前台应用触发**：开启使用情况访问权限并配置触发应用，切换至目标应用与返回桌面，核对暂停/恢复与手动覆盖逻辑。
3. **后台健康观测与缓存过期**：开启定时健康观测，切换省电模式/蜂窝网/熄屏验证并发自动降档；对比长期未测旧节点的「稳定低延迟」标记是否随 7 天窗口过期。
4. **多格式备份恢复与跨格式校验**：分别导出并覆盖恢复传统备份、仅订阅备份与 Worker 统一胶囊备份，核对代理组快照、选中状态与设置一致性。


