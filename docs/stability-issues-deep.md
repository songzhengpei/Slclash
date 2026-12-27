# SlClash 进阶链路排查记录（批次 5 ~ 9）

本文档承接 [stability-issues.md](stability-issues.md)（批次 1 ~ 4，`STAB-001`~`STAB-025`），记录 `fix/vpn-stability` 分支上批次 5 ~ 9 的进阶链路、原生服务与 Go 内核排查（`STAB-026`~`STAB-046`）；批次 10 ~ 12 核心主链路排查见 [stability-issues-core-pipeline.md](stability-issues-core-pipeline.md)。遵循相同的**选项 A（先全量摸底不改业务代码）+ 四维来源归属**原则。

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
| [STAB-039](#stab-039-Android-Q-进程识别因-createUnresolved-地址恒空全线失效且空包列表崩溃) | 批次 8 | `Core.parseInetSocketAddress` 返回 `createUnresolved`（`.address` 恒为 `null`），`VpnService` 要求地址非空才查 `getConnectionOwnerUid`，Android 10+ 进程规则 100% 失效；`getPackagesForUid?.first()` 空数组崩溃 | **高** | 否（`51e24ef`/`main` 均用 `InetAddress.getByName` 与 `firstOrNull`） / ➖ 上游正常 / 否 / **本仓重构引入** | 已写测试复现，待修复 |
| [STAB-040](#stab-040-AppPlugin-吞掉未知-ActivityResult通知权限挂起无释放且应用列表永久无锁缓存) | 批次 8 | `onActivityResult` 对未知 `requestCode` 无条件 `return true` 吞掉其它插件回调；Activity 卸载不释放通知权限等待导致 VPN 启动锁死；`packages` 永不刷新且并发无锁 | **高** | 部分（`packages` 缓存继承 `51e24ef`） / ➖ 回调吞没为本仓引入 / 否 / **本仓新增权限逻辑引入** | 已写测试复现，待修复 |
| [STAB-041](#stab-041-双进程解绑与插件协程生命周期隐患无防护-unbindService与-Scope-泄漏) | 批次 8 | `Ext.bindServiceFlow` 主线程 `unbindService` 无 `runCatching`；`ServicePlugin` 脱离引擎不取消 `CoroutineScope` 且 `handleSyncState` 强解包无兜底；`TempActivity` 泄漏协程域 | 中-高 | 部分（`unbindService` 继承 `51e24ef`） / ➖ `ServicePlugin` 上游正常 `cancel` / 否 / **本仓删掉 `cancel()` 并引入 `TempActivity`** | 已写测试复现，待修复 |
| [STAB-042](#stab-042-SuspendModule-漏监听-Doze-广播且-TileService-后台非原子访问-qsTile) | 批次 8 | `SuspendModule` 仅监听亮/灭屏未监听 `ACTION_DEVICE_IDLE_MODE_CHANGED`，进入 Doze 时无法挂起内核；`TileService` 在 `Dispatchers.Default` 非原子读写 `qsTile` | 中 | 否（`51e24ef` 有 Doze 监听且用 `qsTile?.apply`） / ➖ 上游正常 / 否 / **本仓改造引入** | 已写测试复现，待修复 |
| [STAB-043](#stab-043-Go-异步-goroutine-与-updateConfigLocked-缺-recover-与空指针强转防护) | 批次 9 | `handleChangeProxy`、`quickSetup`、`handleGetCountryCode` 派生 goroutine 无 `recover()`，且 `*params.GroupName`/`*params.ProxyName`/`group.(*adapter.Proxy)`/`currentConfig.General` 无判空，可击穿 `:remote` 进程 | **高** | 是（`51e24ef:core/hub.go`、`common.go`、`lib.go`） / **是**（`main` 重写内核架构） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-044](#stab-044-handleStartLog-与-handleStopLog-无锁读写全局-logSubscriber-存在数据竞争与重复关闭崩溃) | 批次 9 | 全局 `logSubscriber` 在并发 `invokeAction` 协程间无互斥锁读写，快速切换日志页/前后台可触发数据竞争与重复 `log.UnSubscribe` 崩溃 | **高** | 是（`51e24ef:core/hub.go` L35,L412-436） / **是**（`main` 重写内核架构） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-045](#stab-045-handleMaterializeProfileSnapshot-调用完整-configParse-却从不关闭-Providers-持续泄漏后台协程) | 批次 9 | 离线快照直接调用 `config.Parse(buf)` 却从不 `Close()` `cfg.Providers`/`cfg.RuleProviders`，也不隔离 `tailscale`/`easytier`/`rematch`，持续泄漏后台拉取/测活协程 | **高** | 否 / ➖ 不适用 / 否（`config.Parse` 启动 Provider 属内核常态） / **本仓新增离线快照引入** | 已写测试复现，待修复 |
| [STAB-046](#stab-046-handleGetProxies-与-handleAsyncTestDelay-缺空-Provider-防护与零超时兜底及补丁维护面提示) | 批次 9 | `handleGetProxies`/`handleAsyncTestDelay` 遍历 `providers` 漏判 `p == nil`，延迟测试无 `Timeout <= 0` 兜底与 `recover()`；11 补丁中 `protocol-network-handover.patch`（69 KB）升级面最宽 | 中 | 部分（`handleAsyncTestDelay` 继承 `51e24ef`） / **是**（`main` 重写） / 否 / `handleGetProxies` Provider 遍历与 11 补丁为本仓新增 | 已写测试复现，待修复 |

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

---

## 批次 8：Android 原生双进程与 VPN 桥接层排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：主进程桥接与状态机（[Service.kt](../android/app/src/main/kotlin/com/follow/clash/Service.kt)、[State.kt](../android/app/src/main/kotlin/com/follow/clash/State.kt)、[ServicePlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt)、[AppPlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt)、[TilePlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/TilePlugin.kt)、[CoreInvocation.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/CoreInvocation.kt)、[TileService.kt](../android/app/src/main/kotlin/com/follow/clash/TileService.kt)、[TempActivity.kt](../android/app/src/main/kotlin/com/follow/clash/TempActivity.kt)、[BroadcastReceiver.kt](../android/app/src/main/kotlin/com/follow/clash/BroadcastReceiver.kt)）、公共绑定工具（[common/Service.kt](../android/common/src/main/java/com/follow/clash/common/Service.kt)、[common/Ext.kt](../android/common/src/main/java/com/follow/clash/common/Ext.kt)）、JNI 桥接（[Core.kt](../android/core/src/main/java/com/follow/clash/core/Core.kt)）与 `:remote` 服务（[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)、[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt)、[ForegroundAppObserver.kt](../android/service/src/main/java/com/follow/clash/service/ForegroundAppObserver.kt)、[VpnProcessRecovery.kt](../android/service/src/main/java/com/follow/clash/service/VpnProcessRecovery.kt)、[NotificationModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/NotificationModule.kt)、[SuspendModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/SuspendModule.kt)、[ModuleLoader.kt](../android/service/src/main/java/com/follow/clash/service/modules/ModuleLoader.kt)）。
- **说明**：分应用代理间歇断连已专题记录于 [stability-issues.md#STAB-001](stability-issues.md#stab-001-分应用代理模式运行一段时间后网络断连重启清后台后恢复)，本批次聚焦其余独立缺陷。
- **自动化验证**：
  - 既有套件：`test/plugins/`（**35 项通过**）；
  - 新增批次 8 审计测试：[test/batch8_android_native_bridge_audit_test.dart](../test/batch8_android_native_bridge_audit_test.dart)（**7 项通过**，含 JVM 实测 `InetSocketAddress.createUnresolved(...).getAddress() == null` 与 `STAB-039`~`STAB-042` 复现）。
- **确认主链路正常的部分**：`CoreInvocation` 单终端超时/断连原子收口、`ServiceDelegate` `BindAttemptOwnership` 代际防串台、`VpnService` `systemProxy` 挂载与多用户回退、`ForegroundAppObserver` 锁屏冻结与时间回拨重置、`ModuleLoader` 重载实例化隔离。

### STAB-039: Android Q+ 进程识别因 `createUnresolved` 地址恒空全线失效，且空包列表崩溃

- **代码定位**：[android/core/src/main/java/com/follow/clash/core/Core.kt](../android/core/src/main/java/com/follow/clash/core/Core.kt#L22-L41)、[android/service/src/main/java/com/follow/clash/service/VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt#L240-L273)、[core/lib.go](../core/lib.go#L105-L115)
- **现象与复现**：`Core.parseInetSocketAddress()` 统一返回 `InetSocketAddress.createUnresolved(host, port)`，按 Java 标准库语义其 `.address` **恒为 `null`**。而 `VpnService.resolverProcess()` 要求 `source.address != null && target.address != null` 才调用 `connectivity.getConnectionOwnerUid()`，同时 Go 侧在 API >= 29 恒传 `uid = -1`，导致 Android 10–16 上 `getConnectionOwnerUid` 成为**永久不可达死代码**，所有 `PROCESS-NAME`/`PROCESS-PATH` 规则与连接进程归属 100% 失效。另 `getPackageNameForUid()` 调用 `getPackagesForUid(uid)?.first()`，遇到空数组会抛 `NoSuchElementException`。
- **自动化复现**：[batch8_android_native_bridge_audit_test.dart](../test/batch8_android_native_bridge_audit_test.dart) 中 `STAB-039` 已通过 `javac`/`java` 实测并校验三端链路。
- **四维来源归属**：继承 FlClash **否**（`51e24ef` 与 `main` 均用 `InetSocketAddress(InetAddress.getByName(host), port)` 与 `?.firstOrNull()`）｜上游已修 **➖ 上游正常**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓重写地址解析与空安全检查引入）**。

### STAB-040: `AppPlugin` 吞掉未知 `ActivityResult`、通知权限挂起无释放且应用列表永久无锁缓存

- **代码定位**：[android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt#L84)（及 L475-491、L528-559、L669-714）
- **现象与复现**：
  1. `onActivityResult()` 末尾无条件 `return true`（L713），即使 `requestCode` 既非 VPN 授权也非安装权限；按 Flutter 插件链机制，排在 `AppPlugin` 之后的插件（如 `file_picker`、`image_picker`）收不到结果将永久挂起。
  2. `onDetachedFromActivity()` / `onDetachedFromEngine()` 释放了 `pendingVpnConsent` 与 `installPermission`，却漏掉 `invokeRequestNotificationCallback()`；若通知权限弹窗期间 Activity 重建/销毁，`State.handleStartService()` 会永久挂起并锁死 `pendingStartEpoch`。
  3. `packages` 列表整个引擎生命周期永不刷新且在 `Dispatchers.Default` 并发无锁读写。
- **自动化复现**：[batch8_android_native_bridge_audit_test.dart](../test/batch8_android_native_bridge_audit_test.dart) 中 `STAB-040` 已复现。
- **四维来源归属**：继承 FlClash **部分**（`packages` 永久缓存继承 `51e24ef`）｜上游已修 **➖ `onActivityResult` 吞没与通知协程挂死为本仓引入**（`51e24ef` L317 正确 `return false`）｜继承 Mihomo **否**｜SlClash 引入 **是（本仓新增安装权限分支与挂起封装引入）**。

### STAB-041: 双进程解绑与插件协程生命周期隐患（无防护 `unbindService` 与 `Scope` 泄漏）

- **代码定位**：[android/common/src/main/java/com/follow/clash/common/Ext.kt](../android/common/src/main/java/com/follow/clash/common/Ext.kt#L189-L194)、[android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt#L32-L58)（及 L231-238）、[android/app/src/main/kotlin/com/follow/clash/TempActivity.kt](../android/app/src/main/kotlin/com/follow/clash/TempActivity.kt#L14-L64)
- **现象与复现**：`Ext.bindServiceFlow()` 的 `awaitClose` 在主线程直接调用 `unbindService(connection)` 无 `runCatching`，连接已失效时会抛出 `IllegalArgumentException: Service not registered` 直接崩主进程；`ServicePlugin.onDetachedFromEngine()` 未取消自身 `CoroutineScope` 且 `handleSyncState()` 强解包 `call.arguments<String>()!!` 并在协程内缺异常兜底回复；`TempActivity` 每次快捷磁贴/通知动作均创建未取消的 `SupervisorJob` 作用域。
- **自动化复现**：[batch8_android_native_bridge_audit_test.dart](../test/batch8_android_native_bridge_audit_test.dart) 中 `STAB-041` 已复现。
- **四维来源归属**：继承 FlClash **部分**（`Ext.kt` `unbindService` 继承 `51e24ef`）｜上游已修 **➖ `ServicePlugin` 脱离引擎 `scope.cancel()` 在 `51e24ef` 与 `main` 均存在**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓改为委托作用域丢了 `cancel()` 并新增 `TempActivity`）**。

### STAB-042: `SuspendModule` 漏监听 Doze 广播，且 `TileService` 后台非原子访问 `qsTile`

- **代码定位**：[android/service/src/main/java/com/follow/clash/service/modules/SuspendModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/SuspendModule.kt#L38-L65)、[android/app/src/main/kotlin/com/follow/clash/TileService.kt](../android/app/src/main/kotlin/com/follow/clash/TileService.kt#L20-L51)
- **现象与复现**：`SuspendModule` 仅注册了 `ACTION_SCREEN_ON`/`ACTION_SCREEN_OFF`，未监听 `PowerManager.ACTION_DEVICE_IDLE_MODE_CHANGED`；息屏瞬间 `isDeviceIdleMode` 必为 `false`，后续系统进入 Doze 时永远不会收到事件，导致 `Core.suspended(true)` 基本不会触发。另 `TileService` 在 `Dispatchers.Default` 线程非原子执行 `if (qsTile != null) { qsTile.state = ...; qsTile.updateTile() }`，下拉面板收起瞬间存在 NPE 与线程安全风险。
- **自动化复现**：[batch8_android_native_bridge_audit_test.dart](../test/batch8_android_native_bridge_audit_test.dart) 中 `STAB-042` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef:SuspendModule.kt` L33 监听了 `ACTION_DEVICE_IDLE_MODE_CHANGED`，`51e24ef`/`main` `TileService.kt` 均用 `qsTile?.apply`）｜上游已修 **➖ 上游正常**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓改造引入）**。

### 批次 8 实机必测清单（Android 真机）

1. **进程规则命中验证**：添加 `PROCESS-NAME,com.android.chrome,REJECT`（或直连/指定组），在 Android 10+ 真机用 Chrome 访问页面并查看「连接」页的进程名列，确认当前是否完全为空。
2. **文件/相册回调不被吞没**：冷启动后先触发任意插件文件选择或相册扫码，再触发 VPN 授权弹窗与取消，验证所有 `ActivityResult` 均正常返回不卡死。
3. **通知权限弹窗旋转/返回**：Android 13+ 首次点启动弹出通知权限框时按 Home 或旋转屏幕再切回，验证后续点启动是否被 `pendingStartEpoch` 永久锁死。
4. **通知栏与快捷磁贴反复切换**：连点 Quick Settings 磁贴开关 10 次、划掉通知栏并测试停止按钮，验证无 `Service not registered` 或 `TileService` 崩溃。

---

## 批次 9：Go 内核包装层与 11 个 Mihomo 补丁排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：Go 包装层与 CGO 桥接（[core/hub.go](../core/hub.go)、[core/action.go](../core/action.go)、[core/action_callback.go](../core/action_callback.go)、[core/common.go](../core/common.go)、[core/lib.go](../core/lib.go)、[core/bride.go](../core/bride.go)、[core/dns_handover.go](../core/dns_handover.go)、[core/media_check.go](../core/media_check.go)、[core/media_batch.go](../core/media_batch.go)、[core/media_offline.go](../core/media_offline.go)、[core/proxy_select.go](../core/proxy_select.go)、[core/platform/procfs.go](../core/platform/procfs.go)、[core/tun/tun.go](../core/tun/tun.go)）、JNI 桥接（[android/core/src/main/cpp/core.cpp](../android/core/src/main/cpp/core.cpp)）与全部 11 个 Mihomo 补丁（[core/patches/mihomo/README.md](../core/patches/mihomo/README.md)、[mihomo_patcher.dart](../plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart)）。
- **自动化验证**：
  - 注：当前容器环境未检出 `core/Clash.Meta` 子模块，故 `go test ./...` 无法编译依赖 `github.com/metacubex/mihomo` 的包；仓库级补丁清单、哈希与顺序已通过 `scripts/check_repo_health.py` 校验（`PASS: 11 patches`）；
  - 新增批次 9 审计测试：[test/batch9_go_core_patches_audit_test.dart](../test/batch9_go_core_patches_audit_test.dart)（**7 项通过**，覆盖 11 补丁对齐校验 + 基线 + `STAB-043`~`STAB-046` 复现）。
- **确认主链路正常的部分**：
  - C++ JNI（[core.cpp](../android/core/src/main/cpp/core.cpp)）对 `getTraffic*` 返回的 `C.CString` 均正确 `free_string`，局部引用与全局引用释放完整；
  - `action_callback.go` 以 `sync.Once` + 190s 兜底保证单次回调与 JNI 引用释放；`media_batch.go` / `media_offline.go` 正确隔离离线探测、限制并发（`mediaWorkerLimit = 10`）并主动 `Close()` 内联 Provider；
  - 11 个 Mihomo 补丁均附独立 Go 单测与明确退出条件，其中 `vpn-runtime-hooks.patch`、`dns-network-handover.patch`（按 `NetworkGeneration` 惰性失效缓存、singleflight 及 DoH/DoT/DoQ 连接）、`mixed-listener-startup.patch` 与 `https-redirect-guard.patch` 边界处理扎实。

### STAB-043: Go 异步 goroutine 与 `updateConfigLocked` 缺 `recover()` 与空指针/强转防护

- **代码定位**：[core/hub.go](../core/hub.go#L260-L299)（及 L638-649）、[core/lib.go](../core/lib.go#L270-L279)、[core/common.go](../core/common.go#L219-L221)
- **现象与复现**：`handleAction()` 虽有顶层 `defer recover()`，但 `handleChangeProxy()`、`handleGetCountryCode()` 与 CGO 导出 `quickSetup()` 均派生独立 `go func()` 且**未加 `defer recover()`**。其中 `handleChangeProxy()` 未判空直接解引用 `*params.GroupName` / `*params.ProxyName` 并无检查强转 `group.(*adapter.Proxy)`；`updateConfigLocked()` 未判 `currentConfig == nil` 直接读取 `currentConfig.General`；`handleGetCountryCode()` 未判 `net.ParseIP(ip) == nil`。任一异常调用均可引发未捕获 Go panic 直接击穿 `:remote` VPN 进程。
- **自动化复现**：[batch9_go_core_patches_audit_test.dart](../test/batch9_go_core_patches_audit_test.dart) 中 `STAB-043` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:core/hub.go`、`common.go`、`lib.go` 一致）｜上游已修 **是**（`main` 已整体重写内核架构）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-044: `handleStartLog` 与 `handleStopLog` 无锁读写全局 `logSubscriber`，存在数据竞争与重复关闭崩溃

- **代码定位**：[core/hub.go](../core/hub.go#L38)、[L586-L636](../core/hub.go#L586-L636)（对比 [core/lib.go](../core/lib.go#L30-L31) `eventListenerLock`）
- **现象与复现**：`invokeAction` 每次调用都在新 goroutine 中分发。`handleStartLog()` 与 `handleStopLog()` 对包级变量 `logSubscriber` 的判空、反订阅（`log.UnSubscribe`）与赋值**完全无互斥锁保护**。高频切换日志页或前后台状态切换时易触发 Go 数据竞争，并对同一订阅 channel 执行两次 `log.UnSubscribe` 导致关闭已关闭 channel 崩溃。
- **自动化复现**：[batch9_go_core_patches_audit_test.dart](../test/batch9_go_core_patches_audit_test.dart) 中 `STAB-044` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:core/hub.go` L35, L412-436 一致）｜上游已修 **是**（`main` 已整体重写内核架构）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-045: `handleMaterializeProfileSnapshot` 调用完整 `config.Parse` 却从不关闭 `Providers`，持续泄漏后台协程

- **代码定位**：[core/hub.go](../core/hub.go#L754-L838)（对比 [core/media_offline.go](../core/media_offline.go#L200-L222)）
- **现象与复现**：`media_offline.go` 在离线解析时特意剔除 `health-check`、`defer Close()` 并通过 `isolatedMediaAdapter` 拦截会注册全局 DNS 客户端的 `tailscale`/`easytier`/`rematch`。而 `handleMaterializeProfileSnapshot()` 直接调用完整 `config.Parse(buf)` 解析离线配置以读取代理组快照，返回后**从未关闭 `cfg.Providers` 与 `cfg.RuleProviders`**，导致每次快照物化都在 `:remote` 进程中永久泄漏 Mihomo 定时拉取与健康检查后台 goroutine 及定时器。
- **自动化复现**：[batch9_go_core_patches_audit_test.dart](../test/batch9_go_core_patches_audit_test.dart) 中 `STAB-045` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**（`config.Parse` 启动 Provider 属标准行为，调用方需负责清理）｜SlClash 引入 **是（本仓新增离线快照接口引入）**。

### STAB-046: `handleGetProxies` / `handleAsyncTestDelay` 缺空 Provider 防护与零超时兜底（附 11 补丁维护面审计）

- **代码定位**：[core/hub.go](../core/hub.go#L161-L168)、[L360-L423](../core/hub.go#L360-L423)、[core/patches/mihomo/](../core/patches/mihomo/README.md)
- **现象与复现**：
  1. `handleGetProxies()`（L162）与 `handleAsyncTestDelay()`（L381）遍历 `tunnel.Providers()` 时均漏判 `if p == nil`，与同文件 `proxiesCacheSourcesChanged`（L227）及 `media_batch.go`（L206）不一致。
  2. `handleAsyncTestDelay()` 的 `mBatch.Go` 回调缺 `recover()`，且 `time.Duration(params.Timeout)` 未处理 `Timeout <= 0`（传入 0 会立即超时返回 `-1`）。
  3. 11 个补丁中 `protocol-network-handover.patch`（69 KB，横跨 14+ 协议）与 `provider-commit-guard.patch`（21 KB）升级冲突面最广，后续升级 Mihomo 时需严格按 [docs/mihomo-upgrade.md](mihomo-upgrade.md) 逐项复核能否随上游退场。
- **自动化复现**：[batch9_go_core_patches_audit_test.dart](../test/batch9_go_core_patches_audit_test.dart) 中 `STAB-046` 已复现。
- **四维来源归属**：继承 FlClash **部分**（`handleAsyncTestDelay` 继承 `51e24ef`）｜上游已修 **是**（`main` 重写内核）｜继承 Mihomo **否**｜SlClash 引入 **部分（`handleGetProxies` Provider 遍历与 11 补丁为本仓新增）**。

### 批次 9 实机与集成必测清单（Android 真机 / 带子模块环境）

1. **带 Mihomo 子模块全量 `go test`**：在检出并打好 11 个补丁的 `core/Clash.Meta` 环境中运行 `scripts/validate_mihomo_core.sh` 与 `go test -race ./...`，重点抓 `handleStartLog`/`handleStopLog` 并发竞态。
2. **日志页高频进出压测**：在真机连续 20 次快速切换日志页与前后台，观察 `:remote` 进程是否出现 panic 或日志流断联。
3. **含 Provider 订阅反复快照物化**：在未启动 VPN 时反复预览/切换含 `proxy-providers` 的订阅 10 次，通过 `adb shell` / `getMemory` 观测 `:remote` 内存与 goroutine 数量是否持续增长。
4. **热更新与切节点异常边界**：验证配置未就绪时触发热设置更新、空字段切换节点时 `:remote` 进程不崩溃并能正常返回错误。




