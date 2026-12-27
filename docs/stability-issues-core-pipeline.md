# SlClash 核心主链路稳定性排查记录（批次 10 ~ 13）

本文档承接 [stability-issues.md](stability-issues.md)（专题与批次 1 ~ 4，`STAB-001`~`STAB-025`）与 [stability-issues-deep.md](stability-issues-deep.md)（批次 5 ~ 9，`STAB-026`~`STAB-046`），聚焦核心主链路（VPN 启停/热切换/崩溃自恢复、网络与 DNS 切换恢复、核心 IPC 与代理组选节点状态机、低层 Binder/JNI/TUN 传输）；批次 14 外部双对标（FlClash 上游 + Bettbox）与全量减法优先修复路线图见 [stability-benchmark-roadmap.md](stability-benchmark-roadmap.md)。遵循相同的**选项 A（只排查记录不改业务代码）+ 四维来源归属**原则。

---

## 核心主链路问题总览

| 编号 | 批次 | 问题摘要 | 严重度 | 归属速览（FlClash 继承 / 上游已修 / Mihomo / SlClash） | 状态 |
| --- | --- | --- | --- | --- | --- |
| [STAB-047](#stab-047-quickSetupAwait-在-NonCancellable-与-runLock-下无超时等待且-watchRuntimeCallback-不释放-settingsGate) | 批次 10 | `quickSetupAwait` 在持有 `State.runLock` 且 `NonCancellable` 下无超时 `suspendCoroutine` 等 Go `quickSetup`，叠加 `watchRuntimeCallback` 永不释放 `settingsGate.busy`，可永久死锁 `:remote` 状态机 | **高** | 部分（Go `quickSetup` 无 `recover`/超时继承 `51e24ef`） / **是**（`main` 重写内核） / 否 / **本仓 `RemoteService` 锁与门控设计放大为永久死锁** | 已写测试复现，待修复 |
| [STAB-048](#stab-048-rollbackStart-成功分支漏清恢复检查点与看门狗导致配置回滚或失活后-15-秒复活-VPN) | 批次 10 | `rollbackStart` 仅在清理失败分支清检查点，成功分支漏调用 `clearRecoveryCheckpoint` 与取消看门狗，`reconfigureSettings` 双重失败或 `smartResume` 失活回滚后 15s 自动复活死 VPN | **高** | 否 / ➖ 不适用 / 否 / **本仓自研恢复检查点引入** | 已写测试复现，待修复 |
| [STAB-049](#stab-049-VpnRecoveryWatchdog-重装计数仅存进程内存可致无限-15s-唤醒死循环且漏判标准清后台) | 批次 10 | `VpnRecoveryWatchdog.triggerRearmsUsed` 为 `:remote` 进程内易失变量，崩溃/FGS 受限时重装上限失效成无限 15s 精确闹钟循环；`onAlarm` 绕过 `TaskRemovalExitGuard` 且后者漏判 `REASON_USER_REQUESTED` | **高** | 否 / ➖ 不适用 / 否 / **本仓自研看门狗与清后台守卫引入** | 已写测试复现，待修复 |
| [STAB-050](#stab-050-VpnService-脱离-RemoteService-吊销漏清理且划后台存在无锁与短命协程截断竞态) | 批次 10 | `VpnService.onRevoke` 脱离 `RemoteService` 时漏清 `delegate`/`options` 且不启 `PhysicalCleanup` 重试；`VpnService.onTaskRemoved` 无锁无 `invalidate` 竞态；`RemoteService.requestTaskRemovalStop` 用 `serviceJob` 易被 `onDestroy` 截断 | **高** | 否（`51e24ef`/`main` 无双服务拆分状态机） / ➖ 不适用 / 否 / **本仓双服务状态机引入** | 已写测试复现，待修复 |
| [STAB-051](#stab-051-SetupAction-对原生-STARTINGSTOPPING-过渡态缺少后续收敛且-handleStop-误启统计定时器) | 批次 10 | Flutter 仅拉取无推送；`initStatus` 遇 `STARTING`/`STOPPING` 一次空转即置 `needInitStatus = false` 退出；`handleStop` 遇 `STOPPING` 重启统计定时器使 UI 假在线 | 中-高 | 否（`51e24ef` 无四态会话模型） / ➖ 不适用 / 否 / **本仓四态会话与单向拉取模型引入** | 已写测试复现，待修复 |
| [STAB-052](#stab-052-NetworkObserveModule-挂在非前台-RemoteService-上销毁保活-VPN-时卸载监听并清空系统-DNS) | 批次 11 | `NetworkObserveModule` 挂在非前台 `RemoteService` 而非 `VpnService`；`RemoteService.onDestroy` 保活 VPN 前先卸载监听并调 `Core.updateDNS("", true)` 清空系统 DNS，后台切换全线失明 | **高** | 否（`51e24ef` 挂 `VpnService`，`main` 为进程单例） / **➖ 上游正常（`main` 更优）** / 否 / **本仓拆分服务迁移模块引入** | 已写测试复现，待修复 |
| [STAB-053](#stab-053-NetworkObserveModule-误用-VPN-作-activeNetwork-固锁弱-Wi-Fi-且临时-IPv6-轮换误杀全量连接) | 批次 11 | 运行期 `connectivity.activeNetwork` 为 VPN 自身，未用 `registerBestMatchingNetworkCallback`，弱 Wi-Fi+5G 固锁 Wi-Fi DNS；`outboundAddresses` 未归一化 `IFA_F_TEMPORARY` 临时 IPv6 导致轮换即断全连接 | **高** | 部分（静态排序继承 `51e24ef`） / **是**（`main` 已改用 `registerBestMatchingNetworkCallback` 与前缀归一化） / 否 / **本仓 `outboundAddresses` 放大** | 已写测试复现，待修复 |
| [STAB-054](#stab-054-dns_handovergo-在网络变更时跳过-ClearCacheResetConnection-且断连恢复被绑定在智能暂停开关) | 批次 11 | `handleUpdateDns` `if networkChanged / else if value != nil` 互斥跳过 `ClearCache` 与 `ResetConnection`；未包裹 UDP/TCP/System DNS；`maybeRecoverNetworkConnections` 强绑定 `smartPauseConfig.closeConnections` | **高** | 否 / ➖ 不适用 / 部分（Mihomo 原生 UDP/TCP/System DNS 不感知代际） / **本仓 `dns_handover.go` 与恢复门控引入** | 已写测试复现，待修复 |
| [STAB-055](#stab-055-多协议切换补丁漏覆盖-WireGuardH2MASQUE纯惰性淘汰残留半开池且直连遇-ErrChanged-无重试) | 批次 11 | 切换补丁漏覆盖 WireGuard/H2/MASQUE；`networkpath.Pool`/`gun`/`anytls`/`xhttp` 纯惰性回收遇半开长连接常驻且持锁 `create()`；直连拨号遇 `ErrChanged` 无重试；`resolveMetadata` 仍传 `context.Background()` | 中-高 | 否 / ➖ 不适用 / 部分（原生协议无代际隔离、路由传 `Background`） / **本仓三份切换补丁边界引入** | 已写测试复现，待修复 |
| [STAB-056](#stab-056-CoreEventManager-与-Service-事件总线缺异常隔离畸形或空事件中断分发并击穿流) | 批次 12 | `CoreEventManager` 与 `Service._internal` 事件分发均无 `try/catch` 隔离；任一监听异常即阻断后续监听，且 `RemoteService` 丢包发送 `null` 事件触发 `json.decode('')` 崩溃 | **高** | 部分（`CoreEventManager` 继承 `51e24ef:event.dart` L30-59） / **是**（`main` 重写核心 API；`51e24ef:service.dart` 原有 `try/catch`） / 否 / **本仓 `service.dart` 缺失 `try/catch` 与批量解析无单条容错放大** | 已写测试复现，待修复 |
| [STAB-057](#stab-057-CoreController-缺空回复与解析保护_connectCore-异常卡死-connecting-且-syncState-无超时) | 批次 12 | `getConnections`/`getDelay`/`getMemory`/`getTraffic` 遇空或异常回复直抛 `FormatException`；`getConfig` 空回复伪造 `Result.success({})`；`_connectCore` 抛异常不复位 `CoreStatus.connecting`；`preload` 对 `syncState` 无超时可锁死单飞 | **高** | 部分（解析缺失与 `_connectCore` 继承 `51e24ef`） / **是**（`main:core.dart` L42-52 异常复位 `disconnected` 并重写 API） / 否 / **本仓 `preload` 单飞无超时 `syncState` 放大** | 已写测试复现，待修复 |
| [STAB-058](#stab-058-选节点状态机-restoreSelectorDefault-抢先改库失同步并发改设置静默回弹且-12s-锁超时致乱序未确认) | 批次 12 | `restoreSelectorDefault` 先写库再提交致拒绝后不同步；热设置推进 `configRevision` 使防抖选节点静默 `expired` 回弹；`SelectionCommit` 仅 1.2s 等 Go `runLock` 叠加 `selectionOrder` 竞争与时钟回拨拒单 | 中-高 | 否（`51e24ef` 为简单防抖） / ➖ 不适用 / 否 / **本仓自研围栏选节点提交状态机引入** | 已写测试复现，待修复 |
| [STAB-059](#stab-059-代理组门控一组为空拒载全量致代理页空白预热-5s-节流跨订阅误跳且-initCore-漏捕异常) | 批次 12 | `_isSnapshotWritableGroups` 要求 `groups.every(all.isNotEmpty)`，单个可选地区/Provider 组为空即拒载整份代理组致页面空白；`_lastPreheatGroupsRefreshAt` 切订阅不重置；`initCore` `unawaited(ensureCurrentProfileReady)` 无异常捕获 | **高** | 否 / ➖ 不适用 / 否 / **本仓自研代理组快照门控与预热调度引入** | 已写测试复现，待修复 |
| [STAB-060](#stab-060-bindServiceFlow-漏处理-onBindingDiedonNullBinding断连后-useService-缓存失败态且空串分片判失败) | 批次 13 | `bindServiceFlow` 漏覆盖 `onBindingDied`/`onNullBinding` 可永久锁死绑定代次；`receiveBroadcastFlow` 缺注销容错；`useService` 断连后直抛旧错误不自重连；空串 `chunkedForAidl` 判失败 | **高** | 部分（`receiveBroadcastFlow` 继承 `51e24ef:Ext.kt` L115；旧 AIDL 绑定在 `51e24ef` 已重构） / **是**（`v0.9.4`/`main:Ext.kt` 已补注销 `try/catch` 并移除 AIDL） / 否 / **本仓多进程 AIDL 与分片协议放大** | 已写测试复现，待修复 |
| [STAB-061](#stab-061-JNI-C-桥接缺空指针与-OOM异常检查且线程附加失败直接-abort) | 批次 13 | `jni_get_string`/`jni_new_string` 缺 `nullptr`/`ExceptionCheck()`/`malloc` 校验，大载荷 OOM 直崩 ART/SIGSEGV；`jni_attach_thread` 失败 `abort()`；`core.cpp` `#else` 桩函数缺 `return` | **高** | 是（继承早期 FlClash；`51e24ef:jni_helper.cpp` L20-48 仅补了 `str == nullptr` 仍无 OOM 检查且 `abort()`） / **是**（`v0.9.4`/`main` 已移除 `jni_helper.cpp`） / 否 / 本仓缺少 `51e24ef` 的 `str == nullptr` 保护 | 已写测试复现，待修复 |
| [STAB-062](#stab-062-limitgo-固锁低软限-75-静默拒连且-tunCallbackLimit-混用致-protect-与-resolveProcess-互饿死) | 批次 13 | `limit.go` 在 `init()` 固锁 Go 抬限前 `RLIMIT_NOFILE.Cur*3/4` 且每次拨号 `dup/close`，超限静默 `errBlocked`；`tunCallbackLimit=4` 混用 `protect`/`resolveProcess` 且 `handleStopTun` 持双锁排空 | **高** | 是（`51e24ef:core/platform/limit.go` L10-42、`core/lib.go` L42-86 完全一致） / **是**（`v0.9.4:limit.go` 懒读+10ms 缓存去 `panic`，`v0.9.4:lib.go` 拆离 `socketProtection` 去 `semaphore(4)`） / 否 / 本仓新增 `bindHome` 共用同一信号量 | 已写测试复现，待修复 |
| [STAB-063](#stab-063-CoreListeners-在-NonCancellable-下无超时等待且-cleanupLocked-停监听失败抛异常泄漏前台服务) | 批次 13 | `invokeCoreLifecycleAction` 在 `NonCancellable` 下无超时 `suspendCoroutine` 等 Go 持双锁可死锁；`cleanupLocked` 中 `check(setCoreListeners(false))` 抛异常跳过 `loader.unload()` 与 `stopSelf()` 泄漏前台通知 | 中-高 | 否（`51e24ef`/`main` 无 `CoreListeners.kt` 与 `CommonService.kt`） / ➖ 不适用 / 否 / **本仓双服务监听器清理协议引入** | 已写测试复现，待修复 |

---

## 批次 10：VPN 启停、配置热切换与崩溃自恢复主状态机排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：`:remote` 主状态机与恢复套件（[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)、[State.kt](../android/service/src/main/java/com/follow/clash/service/State.kt)、[VpnRecoveryCheckpoint.kt](../android/service/src/main/java/com/follow/clash/service/VpnRecoveryCheckpoint.kt)、[VpnRecoveryWatchdog.kt](../android/service/src/main/java/com/follow/clash/service/VpnRecoveryWatchdog.kt)、[VpnProcessRecovery.kt](../android/service/src/main/java/com/follow/clash/service/VpnProcessRecovery.kt)、[CheckpointRecoveryLoop.kt](../android/service/src/main/java/com/follow/clash/service/CheckpointRecoveryLoop.kt)、[RecoveryRevocation.kt](../android/service/src/main/java/com/follow/clash/service/RecoveryRevocation.kt)、[SettingsFence.kt](../android/service/src/main/java/com/follow/clash/service/SettingsFence.kt)、[RuntimeVersions.kt](../android/service/src/main/java/com/follow/clash/service/RuntimeVersions.kt)、[ProfileIpv6.kt](../android/service/src/main/java/com/follow/clash/service/ProfileIpv6.kt)、[TaskRemovalExitGuard.kt](../android/service/src/main/java/com/follow/clash/service/TaskRemovalExitGuard.kt)、[ServiceLifecycle.kt](../android/service/src/main/java/com/follow/clash/service/ServiceLifecycle.kt)、[VpnReceipt.kt](../android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt)、[PhysicalCleanup.kt](../android/service/src/main/java/com/follow/clash/service/PhysicalCleanup.kt)）、Flutter 会话动作与策略（[setup_action.dart](../lib/providers/actions/setup_action.dart)、[session_policy.dart](../lib/providers/actions/session_policy.dart)、[settings_commit.dart](../lib/services/settings/settings_commit.dart)）、Go 候选配置与应用依赖校验（[core/candidate.go](../core/candidate.go)、[core/candidate_dependencies.go](../core/candidate_dependencies.go)、[core/common.go](../core/common.go)）。
- **自动化验证**：
  - 既有套件：`test/lifecycle_intent_test.dart`、`test/providers/action_test.dart`、`test/settings/settings_commit_test.dart`、`test/plugins/service_terminal_semantics_test.dart`（**138 项通过**）；
  - 新增批次 10 审计测试：[test/batch10_vpn_lifecycle_recovery_audit_test.dart](../test/batch10_vpn_lifecycle_recovery_audit_test.dart)（**9 项通过**，覆盖会话策略可执行基线 + `STAB-047`~`STAB-051` 复现）。
- **确认主链路正常的部分**：`SettingsGate` 围栏与代际校验、`RuntimeVersions` WAL 日志原子晋升与恢复、`RecoveryRevocation` 250ms 确认超时与后台指数退避擦除、`core/candidate.go` 7 项标量热更新白名单及失败自动 `restoreDocumentLocked`、`core/candidate_dependencies.go` 循环依赖与 `COMPATIBLE` 占位检测、`settings_commit.dart` 热更新差异匹配与补偿事务。

### STAB-047: `quickSetupAwait` 在 `NonCancellable` 与 `runLock` 下无超时等待，且 `watchRuntimeCallback` 不释放 `settingsGate`

- **代码定位**：[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L984-L1019)（及 L1036、L1743-L1751、L2268-L2279、L2303-L2311）、[CheckpointRecoveryLoop.kt](../android/service/src/main/java/com/follow/clash/service/CheckpointRecoveryLoop.kt#L85)、[core/lib.go](../core/lib.go#L270-L279)（关联 `STAB-043`）
- **现象与复现**：`quickSetupAwait()` 在**已持有 `State.runLock`**（来自 `CheckpointRecoveryLoop` 自恢复或 `binder.quickSetup` 快捷启动）的情况下，以 `withContext(NonCancellable)` 包裹**无超时的 `suspendCoroutine`** 等待 `Core.quickSetup` 回调，并同时调用 `settingsGate.begin()` 置位 `busy = true`。而 Go 侧 `quickSetup` 既无 `actionCallbackLimit` 超时兜底又无 `defer recover()`（见 `STAB-043`）。一旦外部 Provider 拉取卡死或 Go 协程 panic 导致回调未触发，`State.runLock` 与 `settingsGate.busy` 将**永久锁死**，后续所有启停、吊销、划后台、热更新全部挂起在 `STARTING`/不可响应状态，只能强杀应用。另 `watchRuntimeCallback` 超时后仅隔离物理 TUN 但永不释放 `settingsGate.busy`，Go 卡死时也会永久阻塞后续配置变更。
- **自动化复现**：[batch10_vpn_lifecycle_recovery_audit_test.dart](../test/batch10_vpn_lifecycle_recovery_audit_test.dart) 中 `STAB-047` 已复现。
- **四维来源归属**：继承 FlClash **部分**（Go `core/lib.go` `quickSetup` 无超时与无 `recover()` 继承 `51e24ef:core/lib.go` L213-L223）｜上游已修 **是**（`main` 重写内核架构，无 `RemoteService`）｜继承 Mihomo **否**｜SlClash 引入/放大 **是（本仓 `RemoteService` 在 `runLock` + `NonCancellable` 下无超时等待将其放大为 `:remote` 进程级永久死锁）**。

### STAB-048: `rollbackStart` 成功分支漏清恢复检查点与看门狗，导致配置回滚或失活后 15 秒复活 VPN

- **代码定位**：[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L1586-L1603)（调用点 L1555、L2210、L2471）
- **现象与复现**：`rollbackStart()` 在物理停止失败分支调用了 `clearRecoveryCheckpoint("rollback_cleanup_failed")`，但在物理停止**成功分支**直接执行 `clearDelegate(); State.options = null; applySession(stopped)`，**漏掉了 `clearRecoveryCheckpoint()` 与 `VpnRecoveryWatchdog.cancel()`**。当处于 `RUNNING`（检查点已落盘且 15s 看门狗已布防）时，若 `reconfigureSettings()` 切换新配置失败且恢复旧配置也失败（L2210），或 `smartResume()` 检测到 `RUNNING` 但 `!operational` 走回滚停止（L2471），服务虽已过渡到 `STOPPED` 并 `stopSelf()`，但磁盘上的恢复授权与 15s 闹钟仍有效，15 秒后看门狗将自动拉起 `:remote` 复活已失败停止的 VPN。
- **自动化复现**：[batch10_vpn_lifecycle_recovery_audit_test.dart](../test/batch10_vpn_lifecycle_recovery_audit_test.dart) 中 `STAB-048` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef` 与 `main` 均无 `RemoteService` 与检查点看门狗）｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓自研恢复检查点与 `rollbackStart` 引入）**。

### STAB-049: `VpnRecoveryWatchdog` 重装计数仅存进程内存可致无限 15s 唤醒死循环，且漏判标准清后台

- **代码定位**：[VpnRecoveryWatchdog.kt](../android/service/src/main/java/com/follow/clash/service/VpnRecoveryWatchdog.kt#L22-L23)（及 L65-L83）、[AndroidManifest.xml](../android/service/src/main/AndroidManifest.xml#L38-L42)、[TaskRemovalExitGuard.kt](../android/service/src/main/java/com/follow/clash/service/TaskRemovalExitGuard.kt#L9-L34)
- **现象与复现**：
  1. `VpnRecoveryReceiver` 声明在 `android:process=":remote"`，但防死循环上限计数 `triggerRearmsUsed` 只是进程内 `@Volatile var = 0` 未持久化。当 `:remote` 每次被拉起即崩溃/OOM，或 Android 12+ 后台限制导致 `startForegroundService(VpnService)` 失败（此时 `checkpoint.recoveryFailures` 不会自增），进程重建后 `triggerRearmsUsed` 归零，每次 `onAlarm()` 都会通过 `setExactAndAllowWhileIdle` 重新注册 15 秒精确闹钟，形成**穿透 Doze 的无限 15 秒唤醒死循环**。
  2. `onAlarm()` 未先执行 `TaskRemovalExitGuard.applyIfNeeded()` 即重装闹钟并尝试启动 `VpnService`；且 `TaskRemovalExitGuard` 仅匹配 `"swipeupclean"` / `"onekeyclean"` 两个描述子串，完全忽略 Android 11+ 标准 `ApplicationExitInfo.REASON_USER_REQUESTED` 与其他 ROM（AOSP/三星/OPPO/vivo 等）的划后台记录，导致用户划掉后台后 15 秒 VPN 自动复活。
- **自动化复现**：[batch10_vpn_lifecycle_recovery_audit_test.dart](../test/batch10_vpn_lifecycle_recovery_audit_test.dart) 中 `STAB-049` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓自研崩溃自恢复看门狗与清后台守卫引入）**。

### STAB-050: `VpnService` 脱离 `RemoteService` 吊销漏清理，且划后台存在无锁与短命协程截断竞态

- **代码定位**：[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt#L142-L154)（及 L173-L214）、[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L133-L138)（及 L1335-L1356、L2629-L2656）
- **现象与复现**：
  1. `RemoteService.onDestroy()` 在 `RUNNING` 态会主动退出并置空 `State.onVpnRevoked = null` 以保留 VPN。此后若其他 VPN 应用抢占触发 `VpnService.onRevoke()`，进入 `else State.snapshot = snapshot` 分支：**未清理 `State.delegate`/`State.intent`/`State.options`**；若停止监听器失败进入 `STOPPING`，更**不会触发 `PhysicalCleanup.resumeLocked` 重试**，会话僵死在 `STOPPING`。另即使 `RemoteService` 存活，`finishVpnRevocation` 也漏清 `State.options = null`。
  2. `VpnService.onTaskRemoved()` 直接调用 `VpnRecoveryStore(this).clear()`（未调用 `access.invalidate()` 围栏，可能与在途保存竞态）并在 `State.runLock` 外并发 `GlobalState.launch { shutdown("task_removed") }`；同时 `RemoteService.requestTaskRemovalStop()` 使用绑定自身生命周期的 `launch { ... }` 而非 `GlobalState.launch`（对比 `handleStopService` L1280），一旦划后台紧接触发 `RemoteService.onDestroy()` 调用 `serviceJob.cancel()`，正在排队的物理停止协程会被立即取消。
- **自动化复现**：[batch10_vpn_lifecycle_recovery_audit_test.dart](../test/batch10_vpn_lifecycle_recovery_audit_test.dart) 中 `STAB-050` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef:VpnService.kt` L113-L116 与 `main:VpnService.kt` L95-L99 均为单服务直接 `stop()`/`runs.end()` + `stopSelf()`，无 `RemoteService` 双服务拆分）｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓双服务状态机与脱离保活机制引入）**。

### STAB-051: `SetupAction` 对原生 `STARTING`/`STOPPING` 过渡态缺少后续收敛，且 `handleStop` 误启统计定时器

- **代码定位**：[lib/providers/actions/setup_action.dart](../lib/providers/actions/setup_action.dart#L370-L429)（及 L514-L520）、[lib/providers/actions/session_policy.dart](../lib/providers/actions/session_policy.dart#L122-L129)
- **现象与复现**：Android `:remote` 不向 Flutter 主动推送 `SessionSnapshot` 变更，Flutter 仅通过 `reconcileNativeSession()` 被动拉取，而 `STARTING` / `STOPPING` 均映射为 `NativeSessionUiState.pending`（空操作）。当冷启动恰逢原生自恢复或 TUN 热切换（`STARTING`）时，`initStatus()` 置 `globalState.needInitStatus = false`、拉取一次即直接 `return`，**不调度延迟重拉也不触发 `initCore`/`updateGroups`**，恢复完成后仪表盘与代理组仍停在旧状态。当手动停止遇到监听器延迟清理进入 `STOPPING` 时，`handleStop()` 判断 `_sessionState != 'STOPPED'` 后不清理 `startTime` 并调用 `resumeUiStatsTimerIfNeeded()`，重启 1s 流量统计定时器，即使 500ms 后原生已 `STOPPED`，UI 仍假在线直至切后台返回。
- **自动化复现**：[batch10_vpn_lifecycle_recovery_audit_test.dart](../test/batch10_vpn_lifecycle_recovery_audit_test.dart) 中 `STAB-051` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef:lib/providers/action.dart` L157-L215 仅使用二元 `isStart`）｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓四态原生会话与单向拉取同步引入）**。

### 批次 10 实机必测清单（Android 真机）

1. **进程被杀/OOM 后自恢复与防唤醒死循环**：开启 VPN 后用 `adb shell am kill` / 模拟杀 `:remote`，观察 15 秒内是否正常自动拉起；关闭后台自启权限或断网下模拟连续恢复失败，用 `adb shell dumpsys alarm` 核对不会陷入无限 15 秒精确闹钟唤醒循环。
2. **划掉最近任务（AOSP / 三星 / OV / 小米多 ROM）**：开启 VPN 后在最近任务上滑清后台，等待 20 秒核对通知栏与 VPN 钥匙图标不会复活，且 `VpnService` 与核心监听器均已彻底停止。
3. **后台被其他 VPN 抢占吊销**：开启 VPN 并切后台使 `RemoteService` 解绑销毁后，启动另一个 VPN 应用触发 `onRevoke()`，再回到 SlClash 点击重新开启，核对不卡 `STOPPING` 且可一次重连。
4. **运行中热切换订阅/IPv6/路由设置回滚**：VPN `RUNNING` 下故意切到一个失效订阅或冲突端口设置触发回滚，核对失败后要么保持原配置正常联网，要么彻底停止且 15 秒后不幽灵复活。
5. **过渡态冷启与停止收敛**：在自恢复或配置重载瞬间打开应用 / 点击停止，核对 UI 最终自动收敛到真实的 `RUNNING`/`STOPPED` 而非假在线或空白代理组。

---

## 批次 11：网络切换、DNS 切换与断连恢复链路排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：Android 物理网络观测与 DNS 更新（[NetworkObserveModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt)、[NetworkConnectionRecovery.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkConnectionRecovery.kt)、[NetworkDnsUpdates.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkDnsUpdates.kt)、[NetworkUpdateGeneration.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkUpdateGeneration.kt)、[PhysicalNetworkSnapshot.kt](../android/service/src/main/java/com/follow/clash/service/modules/PhysicalNetworkSnapshot.kt)）、Go DNS/网络切换入口（[core/dns_handover.go](../core/dns_handover.go)）与 Mihomo 网络切换补丁（[protocol-network-handover.patch](../core/patches/mihomo/protocol-network-handover.patch)、[anytls-network-handover.patch](../core/patches/mihomo/anytls-network-handover.patch)、[dial-budget.patch](../core/patches/mihomo/dial-budget.patch)、[dns-network-handover.patch](../core/patches/mihomo/dns-network-handover.patch)）。
- **说明**：分应用模式下未设 `setUnderlyingNetworks` 与自环背景见 [stability-issues.md#STAB-001](stability-issues.md#stab-001-分应用代理模式下浏览网页一段时间后断连)，本批聚焦独立网络/DNS 切换与多协议池恢复缺陷并交叉引用。
- **自动化验证**：
  - 既有套件：`test/common/network_diagnostics_test.dart`、`test/common/network_matcher_test.dart`（**49 项通过**）；
  - 新增批次 11 审计测试：[test/batch11_network_handover_recovery_audit_test.dart](../test/batch11_network_handover_recovery_audit_test.dart)（**7 项通过**，覆盖 `NetworkMatcher` 基线 + `STAB-052`~`STAB-055` 复现）。
- **确认主链路正常的部分**：`NetworkUpdateGeneration` 单调票据防旧快照乱序发布、`NetworkDnsUpdates` 区分 `null`（不替换）与 `""`（清空）并在源网络丢失时显式撤销、`NetworkValidationTracker` 识别 Captive Portal 认证通过与校验恢复、`dns-network-handover.patch` 的 `Resolver` 缓存代际与 `singleflight.Reset()` 隔离、`dial-budget.patch` 的取消关闭晚到连接与早期握手超时控制。

### STAB-052: `NetworkObserveModule` 挂在非前台 `RemoteService` 上，销毁保活 VPN 时卸载监听并清空系统 DNS

- **代码定位**：[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L161)（及 L243-L255、L2629-L2656）、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt#L71-L74)、[NetworkObserveModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt#L407-L424)
- **现象与复现**：`VpnService`（前台服务）的 `moduleLoader` 仅挂载 `NotificationModule` 与 `SuspendModule`，而 `NetworkObserveModule` 仅归属非前台的 `RemoteService`。当 UI 解绑或系统回收非前台 `RemoteService` 时，`RemoteService.onDestroy()` 先于 `if (SessionState.keepsRemoteService(...))` 执行 `networkObserveModule.uninstall()`；后者随即注销 `ConnectivityManager.NetworkCallback` 并调用 `Core.updateDNS("", networkChanged = true)`，**在 VPN 仍处于 `RUNNING` 时主动将 Mihomo 系统 DNS 清空**。此后只要 `RemoteService` 未被重新绑定，所有 Wi-Fi ↔ 5G 切换、DNS 变更、连接池代际推进与断连清理全部失明，且 `system` DNS 持续失效。
- **自动化复现**：[batch11_network_handover_recovery_audit_test.dart](../test/batch11_network_handover_recovery_audit_test.dart) 中 `STAB-052` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef:ServiceModules.kt` L26 将 `NetworkObserveModule` 装在前台 `VpnService` 中；`main:NetworkObserver.kt` L46-48 更升级为跨服务生命周期的进程单例 `object NetworkObserver`）｜上游已修 **➖ 上游正常（`main` 更优）**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓拆分 `RemoteService` 时将模块移出 `VpnService` 并在保活退出路径先卸载清空 DNS）**。

### STAB-053: `NetworkObserveModule` 误用 VPN 作 `activeNetwork` 固锁弱 Wi-Fi，且临时 IPv6 轮换误杀全量连接

- **代码定位**：[NetworkObserveModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt#L66-L68)（及 L98-L101、L186、L319-L338、L401-L405）、[NetworkConnectionRecovery.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkConnectionRecovery.kt#L18-L28)（关联 `STAB-001`）
- **现象与复现**：
  1. VPN 运行期 `connectivity.activeNetwork` 返回的是 VPN 自身（非 `NOT_VPN` 候选），导致 `selectOutboundNetwork` 的 `it.networkId != defaultNetworkId` 恒为 `true`，恒退化为静态 `wifi(0) < cellular(4)` 排序；因未使用 Android 12+ `registerBestMatchingNetworkCallback`，当弱 Wi-Fi 仍标 `VALIDATED` 而系统已自动切到 5G 蜂窝路由时，SlClash 仍死守失效 Wi-Fi 的内网 DNS（如 `192.168.1.1:53`）且不触发网络代际切换。同时 `setUnderlyingNetworks` 仍为注释空实现（见 `STAB-001`）。
  2. `NetworkInfo.observeLink()` 直接把所有非 link-local 的 `InetAddress.hostAddress` 写入 `outboundAddresses`，未像上游对 `IFA_F_TEMPORARY` 临时 IPv6 隐私地址按前缀归一化；在开启 IPv6 的 5G/Wi-Fi 网络下，每次系统周期轮换 RFC 4941 临时地址都会触发 `ADDRESS_CHANGED`，无故清空全部活跃连接并推进网络代际。
- **自动化复现**：[batch11_network_handover_recovery_audit_test.dart](../test/batch11_network_handover_recovery_audit_test.dart) 中 `STAB-053` 已复现。
- **四维来源归属**：继承 FlClash **部分**（静态传输类型排序与 `registerNetworkCallback` 继承 `51e24ef:NetworkObserveModule.kt` L35-88）｜上游已修 **是**（`main:NetworkObserver.kt` L25-44 按前缀归一化 `IFA_F_TEMPORARY`，L113-119 在 API 31+ 改用 `registerBestMatchingNetworkCallback`）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大（本仓新增 `outboundAddresses` 原串比对放大 IPv6 误断连）**。

### STAB-054: `core/dns_handover.go` 在网络变更时跳过 `ClearCache`/`ResetConnection`，且断连恢复绑定智能暂停开关

- **代码定位**：[core/dns_handover.go](../core/dns_handover.go#L19-L43)、[dns-network-handover.patch](../core/patches/mihomo/dns-network-handover.patch#L213-L243)、[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L542-L564)
- **现象与复现**：
  1. `handleUpdateDns()` 使用互斥的 `if networkChanged { ... } else if value != nil { ClearCache(); resolver.ResetConnection() }`。网络切换（`networkChanged == true`）时仅调用 `AdvanceNetworkGeneration()` 与 `InvalidateOutboundSessions()`，**跳过 `ClearCache()` 与 `resolver.ResetConnection()`**。而 `dns-network-handover.patch` 仅将 `tls`/`https`/`quic` 包裹为 `newNetworkDNSClient`，未包裹 `default`（UDP/TCP）、`dhcp` 及 `systemClient`，且不主动中断在途挂起 DNS 查询；若新旧网络 DNS 相同（`value == nil`）则旧传输连接与在途查询无法立即重置。
  2. `RemoteService.maybeRecoverNetworkConnections()` 调用 `resetConnections` 与 `closeConnections`，但被门控在 `smartPauseConfig.closeConnections` 上且需排队等待 `State.runLock`；关闭该选项或 `RemoteService` 销毁（`STAB-052`）后，切换网络时不会执行任何主动连接与解析器重置。
- **自动化复现**：[batch11_network_handover_recovery_audit_test.dart](../test/batch11_network_handover_recovery_audit_test.dart) 中 `STAB-054` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**（`main` 在 Rust 内核 `Core.updateNetwork` 统一处理）｜继承 Mihomo **部分**（Mihomo 原生 UDP/TCP/System DNS 客户端不感知代际）｜SlClash 引入 **是（本仓自研 `dns_handover.go` 互斥分支与恢复门控设计引入）**。

### STAB-055: 多协议切换补丁漏覆盖 WireGuard/H2/MASQUE、纯惰性淘汰残留半开池，且直连遇 `ErrChanged` 无重试

- **代码定位**：[protocol-network-handover.patch](../core/patches/mihomo/protocol-network-handover.patch#L1893-L2041)（及 L1212-L1255、L1729-L1744）、[anytls-network-handover.patch](../core/patches/mihomo/anytls-network-handover.patch#L34-L89)、[dial-budget.patch](../core/patches/mihomo/dial-budget.patch#L68-L86)
- **现象与复现**：
  1. `protocol-network-handover.patch` 覆盖了 Hysteria/Hysteria2/TUIC/gRPC/XHTTP/SMUX/SSH/Snell 等 15 类协议，但 **WireGuard**、**VMess/VLESS/Trojan HTTP/2 复用传输 (`transport/vmess/h2.go`)** 与 **MASQUE** 未接入 `networkpath` 代际隔离，切网后仍沿用旧 UDP Bind / H2 连接池。
  2. `networkpath.Pool`、`gun.Client`、`anytls.Client` 与 `xhttp.ReuseManager` 均采用纯惰性淘汰——若存在无读超时的半开长连接且未触发 `closeConnections`（如 `STAB-052`/`STAB-054`），`refs > 0` 会使旧网络客户端及其 QUIC/Keepalive 后台协程长期滞留内存；另 `Pool.acquire()` 持 `p.mu` 锁期间同步调用 `p.create()`。
  3. 拨号跨越网络切换时直接返回 `ErrChanged` / `errNetworkChanged`，常规 `tunnel.retry` 流量可重试，但不经 `tunnel.retry` 的直连调用（健康检测、延迟测试、`DNSDialer`）会直接单次失败；另 `dial-budget.patch` 中 `handleTCPConn`/`handleUDPConn` 仍向 `resolveMetadata` 传入 `context.Background()`，使 `rematchProxy.DialContext` 缺少超时上限。
- **自动化复现**：[batch11_network_handover_recovery_audit_test.dart](../test/batch11_network_handover_recovery_audit_test.dart) 中 `STAB-055` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **部分**（原生 WireGuard/H2/MASQUE 无网络代际隔离，`tunnel.go` 路由传 `context.Background()`）｜SlClash 引入 **是（本仓三份网络切换补丁的覆盖盲区与惰性回收策略）**。

### 批次 11 实机必测清单（Android 真机）

1. **后台回收 `RemoteService` 后切网（核心复测 `STAB-052`）**：开启 VPN 后切后台等待或模拟解绑/销毁 `RemoteService`（保留 `VpnService` 前台通知），随后 Wi-Fi ↔ 5G 切换并观测 `core_update_dns` 日志与网页访问，核对系统 DNS 是否被清空或切网失效。
2. **弱 Wi-Fi + 5G 并存切换**：开启系统「移动数据始终开启 / 智能切网」，走到 Wi-Fi 边缘（Wi-Fi 尚有 1 格未断开、系统已切 5G）核对 DNS 与节点是否卡死在旧 Wi-Fi 网关。
3. **IPv6 5G 长时间运行**：在双栈/IPv6 5G 网络下持续使用 30 分钟以上，观察 `network_handover_close_connections` 是否因临时 IPv6 地址轮换频繁触发 `ADDRESS_CHANGED` 打断长连接（直播/SSH/语音）。
4. **多协议切网恢复对照**：分别使用 Hysteria2、TUIC、AnyTLS、gRPC、XHTTP 与 WireGuard 节点，在视频流/网页加载过程中切换 Wi-Fi ↔ 5G，分别测试 `closeConnections` 开/关两种配置下的恢复耗时与半开假死情况。

---

## 批次 12：核心 IPC 通道、代理组加载与节点切换状态机排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：核心控制器与事件总线（[lib/core/controller.dart](../lib/core/controller.dart)、[lib/core/interface.dart](../lib/core/interface.dart)、[lib/core/lib.dart](../lib/core/lib.dart)、[lib/core/event.dart](../lib/core/event.dart)、[lib/core/event_lease.dart](../lib/core/event_lease.dart)、[lib/core/command_outcome.dart](../lib/core/command_outcome.dart)、[lib/plugins/service.dart](../lib/plugins/service.dart)、[lib/manager/core_manager.dart](../lib/manager/core_manager.dart)）、核心连接与代理组/预热状态机（[lib/providers/actions/core_action.dart](../lib/providers/actions/core_action.dart)、[lib/providers/actions/proxies_action.dart](../lib/providers/actions/proxies_action.dart)）、三端选节点提交协议（[lib/services/selection_commit.dart](../lib/services/selection_commit.dart)、[SelectionCommit.kt](../android/service/src/main/java/com/follow/clash/service/SelectionCommit.kt)、[core/selection.go](../core/selection.go)、[core/effective_runtime.go](../core/effective_runtime.go)）。
- **自动化验证**：
  - 既有套件：`test/core/`、`test/common/proxy_group_selection_test.dart`（**88 项通过**）；
  - 新增批次 12 审计测试：[test/batch12_core_ipc_proxies_state_audit_test.dart](../test/batch12_core_ipc_proxies_state_audit_test.dart)（**7 项通过**，含 `CoreEventManager` / `CoreController` / `CoreHandlerInterface` 可执行复现 + `STAB-056`~`STAB-059` 契约断言）。
- **确认主链路正常的部分**：`CoreCommandOutcome` 区分 `""` 确认成功与 `null` 传输未确认、`CoreEventTypeLease` 引用计数控制日志/请求事件流并在 `CoreStatus` 重连后自恢复、`CoreController.getDashboardTrafficSnapshot` 完整防御畸形 JSON 与负值、`core/effective_runtime.go` 在 `runLock` 内校验摘要后读取运行时标量、`ProfileSwitchCoordinator` 串行协调订阅切换与旧代际丢弃。

### STAB-056: `CoreEventManager` 与 `Service` 事件总线缺异常隔离，畸形或空事件中断分发并击穿流

- **代码定位**：[lib/core/event.dart](../lib/core/event.dart#L41-L90)、[lib/plugins/service.dart](../lib/plugins/service.dart#L131-L150)、[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L2356)
- **现象与复现**：
  1. `CoreEventManager` 单订阅监听回调在遍历 `_listeners` 时**无任何 `try/catch`**。任一监听器抛异常，或某条 `delay`/`log`/`request`/`loaded`/`crash` 事件负载结构异常（例如批量日志中混入 1 条畸形条目），都会立即中断后续所有监听器（`CoreManager`、`NetworkDiagnostics` 等）的事件投递并抛出未捕获异步错误。
  2. `Service._internal()` 的 `case 'event'` 直接执行 `ActionResult.fromJson(json.decode(data))` 无 `try/catch`；而 `RemoteService.kt:L2356` 在分片发送失败时会显式推送 `eventListener.onEvent(id, null, true, null)`，到 Dart 侧变成 `data == ''`，每次分片丢包都会触发 `FormatException`。
- **自动化复现**：[batch12_core_ipc_proxies_state_audit_test.dart](../test/batch12_core_ipc_proxies_state_audit_test.dart) 中 `STAB-056` 已通过真实事件分发复现。
- **四维来源归属**：继承 FlClash **部分**（`CoreEventManager` 无 `try/catch` 继承 `51e24ef:lib/core/event.dart` L30-59；但 `51e24ef:lib/plugins/service.dart` L41-49 原有监听器 `try/catch`）｜上游已修 **是**（`main` 移除旧事件总线，改为强类型 API）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大（本仓 `service.dart` 丢失 `try/catch` 且 `RemoteService` 失败发 `null` 触发空串解码）**。

### STAB-057: `CoreController` 缺空回复与解析保护，`_connectCore` 异常卡死 `connecting` 且 `syncState` 无超时

- **代码定位**：[lib/core/controller.dart](../lib/core/controller.dart#L202-L207)（及 L236-L246、L287-L290、L354-L388、L429-L435）、[lib/core/interface.dart](../lib/core/interface.dart#L274-L277)、[lib/providers/actions/core_action.dart](../lib/providers/actions/core_action.dart#L121-L144)、[lib/core/lib.dart](../lib/core/lib.dart#L88-L102)
- **现象与复现**：
  1. 传输超时或未就绪返回空串/异常文本时，`CoreController.getConnections()` 未判空直接 `json.decode('')` 必抛 `FormatException`；`getDelay()`、`getTraffic()`、`getTotalTraffic()`、`getTrafficSnapshot()`、`getExternalProvider()` 与 `getMemory()` 均未捕获 `FormatException`/`TypeError`（对比 `getDashboardTrafficSnapshot` 有完整防护）；`CoreHandlerInterface.getConfig()` 在传输为 `null` 时伪造返回 `Result.success({})`。
  2. `CoreAction._connectCore()` 先置 `coreStatusProvider = CoreStatus.connecting`，若 `preload()` 抛异常（如 `PlatformException`），`catch (_)` 直接 `rethrow` **未复位为 `CoreStatus.disconnected`**，导致状态永久卡死在 `connecting`。
  3. `CoreLib.preload()` 对 `service.init()` 设了 8 秒超时，却对 `service.syncState()` **未设任何超时**；若原生 `handleSyncState` 异常未回调（见 `STAB-041`），`_connectCoreFuture` 单飞将永久挂起阻塞后续所有核心连接。
- **自动化复现**：[batch12_core_ipc_proxies_state_audit_test.dart](../test/batch12_core_ipc_proxies_state_audit_test.dart) 中 `STAB-057` 已可执行复现解析崩溃与伪造成功，并校验源码契约。
- **四维来源归属**：继承 FlClash **部分**（`getConnections`/`getDelay`/`getTraffic`/`getMemory` 缺失防护与 `_connectCore` 缺复位继承 `51e24ef`）｜上游已修 **是**（`main:lib/providers/actions/core.dart` L42-52 异常复位 `disconnected`，`controller.dart` 重写）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大（本仓 `preload` 新增无超时 `syncState` 单飞链路）**。

### STAB-058: 选节点状态机 `restoreSelectorDefault` 抢先改库失同步，并发改设置静默回弹且 1.2s 锁超时致乱序未确认

- **代码定位**：[lib/providers/actions/proxies_action.dart](../lib/providers/actions/proxies_action.dart#L515-L535)（及 L567-L588、L678-L681）、[lib/services/selection_commit.dart](../lib/services/selection_commit.dart#L20-L23)（及 L75、L108-L152）、[SelectionCommit.kt](../android/service/src/main/java/com/follow/clash/service/SelectionCommit.kt#L115)（及 L169、L191-L201）、[core/selection.go](../core/selection.go#L46-L62)
- **现象与复现**：
  1. `restoreSelectorDefault()` 在提交原生确认**之前**即调用 `updateSelectedMapEntryForProfile(..., '')` 改写持久订阅对象（不同于普通点击使用 `selectionPreviewProvider`），一旦原生拒绝或超时，Flutter 订阅态与 Mihomo 实际选中节点永久脱节。
  2. 点击选节点在防抖或等待配置锁期间，若并发热更新推进了 `configRevision`，`submitSelection()` 判定 `fresh != expected` 返回 `SelectionState.expired`，`_dispatchSelection()` 抑制了提示，用户点击**静默丢失并回弹**。
  3. `SelectionCommit.kt:observeSelection` 仅有 **1.2 秒**超时等待 Go 全局 `runLock`；当 Go 正在执行代理组/Provider/配置更新超过 1.2s 时，写请求超时后立即发起的校验读（`order = N+1`）可能抢先获取 `runLock` 将 `selectionOrder` 推高，直接围栏拦截在途写请求（或写请求晚于 2.4s 落地却未持久化检查点）；另 UI 进程重启遇系统时钟回拨且尚未同步 `sequenceFloor` 时，`intent.seq <= preceding.intent.seq` 会导致同组切节点持续 `unconfirmed`。
- **自动化复现**：[batch12_core_ipc_proxies_state_audit_test.dart](../test/batch12_core_ipc_proxies_state_audit_test.dart) 中 `STAB-058` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef` 仅用简单 `changeProxyDebounce`；`main` 改用 Rust API）｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓自研三端围栏选节点提交协议引入）**。

### STAB-059: 代理组门控一组为空拒载全量致代理页空白，预热 5s 节流跨订阅误跳且 `initCore` 漏捕异常

- **代码定位**：[lib/providers/actions/proxies_action.dart](../lib/providers/actions/proxies_action.dart#L42-L62)（及 L434-L438、L814-L816、L980、L996-L1035、L1158、L1248-L1255）、[lib/providers/actions/core_action.dart](../lib/providers/actions/core_action.dart#L31-L37)（及 L51-L56）
- **现象与复现**：
  1. `_isSnapshotWritableGroups()` 与 `loadGroups()` 的重试条件均要求 `groups.every((g) => g.all.isNotEmpty)`。只要订阅中存在**任意 1 个空组**（例如按地区正则过滤无命中节点的分组，或某个次要外部 Provider 暂时拉取为空），即使其余代理组均正常，整份代理组列表仍会被重试、触发冗余重应用并最终**整体拒载**，在切换订阅清空旧组后直接表现为**代理页空白报错 (`groups empty`)**。
  2. `_preheatComputedGroups()` 的 5 秒节流戳 `_lastPreheatGroupsRefreshAt` 在 `_advanceRuntimeProfile()` 切订阅时**从未清零**，5 秒内连续切换订阅会跳过新订阅预热后的 `updateGroupsDebounce`，导致 `URLTest`/`Fallback` 组当前节点滞后。
  3. `CoreAction.initCore()` 以 `unawaited(ensureCurrentProfileReady(forceApply: true))` 启动后台就绪检查却无 `.catchError`，底层 `connectCore()` 抛 `PlatformException` 时会逃逸为未捕获异步异常。
- **自动化复现**：[batch12_core_ipc_proxies_state_audit_test.dart](../test/batch12_core_ipc_proxies_state_audit_test.dart) 中 `STAB-059` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓自研代理组快照门控、预热调度与异步初始化引入）**。

### 批次 12 实机必测清单（Android 真机）

1. **含空分组/空 Provider 的订阅切换**：准备含 1 个正则无匹配空分组（或 1 个不可达 `proxy-provider`）与多个正常分组的订阅，切换过去后核对代理页是否整页空白报 `groups empty`。
2. **高频切节点 + 并发改设置/刷订阅**：运行中在修改任意配置设置或后台刷新 Provider 的同时连续点击切换代理组节点，核对是否出现静默回弹、1.2s 超时提示「未确认」或 `restoreSelectorDefault` 失败后 UI 与实际出口不一致。
3. **快速连续切换两个订阅（<5s）**：在 5 秒内从订阅 A 切到订阅 B，观察订阅 B 的自动测速组（`URLTest`/`Fallback`）当前节点是否能及时更新而非滞留旧态。
4. **核心断连与异常重连**：开启日志页与连接页，模拟 `:remote` 进程重启或分片事件异常，核对不会卡在 `CoreStatus.connecting`、不会因单条异常事件中断日志/延迟/请求事件流。

---

## 批次 13：低层 Binder/AIDL 传输、JNI 桥接、TUN/FD 限制与核心监听器清理排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：Binder 绑定与分片传输（[common/Ext.kt](../android/common/src/main/java/com/follow/clash/common/Ext.kt)、[common/Service.kt](../android/common/src/main/java/com/follow/clash/common/Service.kt)、[app/Service.kt](../android/app/src/main/kotlin/com/follow/clash/Service.kt)、[CoreChunks.kt](../android/service/src/main/java/com/follow/clash/service/CoreChunks.kt)、[EventChunks.kt](../android/app/src/main/kotlin/com/follow/clash/EventChunks.kt)、[CoreInvocation.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/CoreInvocation.kt)）、JNI C++ 桥接（[core.cpp](../android/core/src/main/cpp/core.cpp)、[jni_helper.cpp](../android/core/src/main/cpp/jni_helper.cpp)、[jni_helper.h](../android/core/src/main/cpp/jni_helper.h)）、Go TUN 与 FD/并发保护（[core/tun/tun.go](../core/tun/tun.go)、[core/tun/address.go](../core/tun/address.go)、[core/tun/options.go](../core/tun/options.go)、[core/platform/limit.go](../core/platform/limit.go)、[core/lib.go](../core/lib.go)、[core/providerbridge/registry.go](../core/providerbridge/registry.go)）、原生核心监听器与辅助组件（[CoreListeners.kt](../android/service/src/main/java/com/follow/clash/service/CoreListeners.kt)、[CommonService.kt](../android/service/src/main/java/com/follow/clash/service/CommonService.kt)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)、[ConflatedPolicyExecutor.kt](../android/service/src/main/java/com/follow/clash/service/ConflatedPolicyExecutor.kt)、[UpdateApk.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/UpdateApk.kt)、[ProviderCacheRetirement.kt](../android/service/src/main/java/com/follow/clash/service/ProviderCacheRetirement.kt)、[FilesProvider.kt](../android/service/src/main/java/com/follow/clash/service/FilesProvider.kt)）。
- **自动化验证**：
  - 既有套件：`test/plugins/service_terminal_semantics_test.dart`（**32 项通过**）；
  - 新增批次 13 审计测试：[test/batch13_low_level_transport_tun_audit_test.dart](../test/batch13_low_level_transport_tun_audit_test.dart)（**5 项通过**，覆盖低层守卫基线 + `STAB-060`~`STAB-063` 复现）。
- **确认主链路正常的部分**：`CoreChunks` 逐片绑定独立 `CompletableDeferred` 与 5s/30s 双超时、`EventChunks` 64 路并发上限与 35s 过期回收、`ConflatedPolicyExecutor` 单消费者最新值合并与代次屏障、`UpdateApk` SHA-256 + ARM64 ELF 头校验与签名一致性检查、`core/providerbridge/registry.go` + `provider-commit-guard.patch` 锁外下载与代次提交守卫、`ProviderCacheRetirement` 符号链接隔离与 40ms 预算控制。

### STAB-060: `bindServiceFlow` 漏处理 `onBindingDied`/`onNullBinding`，断连后 `useService` 缓存失败态且空串分片判失败

- **代码定位**：[common/Ext.kt](../android/common/src/main/java/com/follow/clash/common/Ext.kt#L137-L241)、[common/Service.kt](../android/common/src/main/java/com/follow/clash/common/Service.kt#L81-L131)、[app/Service.kt](../android/app/src/main/kotlin/com/follow/clash/Service.kt#L85-L249)、[CoreChunks.kt](../android/service/src/main/java/com/follow/clash/service/CoreChunks.kt#L12-L26)、[RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt#L2284-L2294)
- **现象与复现**：
  1. `Ext.bindServiceFlow` 的 `ServiceConnection` 未覆盖 API 26+ `onBindingDied()` 与 `onNullBinding()`。一旦系统触发绑定死亡或空绑定，`callbackFlow` 永不终止且 `BindAttemptOwnership.currentGeneration` 永不归零，后续所有 `Service.bind()` 均静默空转无法重连。另 `Ext.receiveBroadcastFlow` 的 `awaitClose { unregisterReceiver(receiver) }` 缺少 `IllegalArgumentException` 捕获，服务被销毁取消流时易抛异常（关联 `STAB-041`）。
  2. `:remote` 进程重启或 `RemoteService` 保活退出后，`_serviceState.value` 滞留为 `Pair(null, "Service disconnected")`。`ServiceDelegate.useService()` 直接 `serviceState.filterNotNull().first()` 立即抛错，且 `app/Service.kt` 仅在 `getSessionSnapshot()` 失败时重调 `delegate.bind()`，其余 `startService`/`stopService`/`settings`/`invokeAction`/`quickSetup`/`setEventListener`/`smartStop`/`smartResume` 均不会自动触发重连。
  3. `"".chunkedForAidl()` 因 `while (0 < 0)` 返回空列表，`sendAcknowledgedChunks(emptyList())` 返回 `false`（`chunks.isNotEmpty()`），导致 `RemoteService.forwardCoreResult("", cb)` 改发 `onResult(null, true, null)`，将合法空串返回误转换为传输失败 `null`。
- **自动化复现**：[batch13_low_level_transport_tun_audit_test.dart](../test/batch13_low_level_transport_tun_audit_test.dart) 中 `STAB-060` 已复现。
- **四维来源归属**：继承 FlClash **部分**（`receiveBroadcastFlow` 无捕获注销继承 `51e24ef:Ext.kt` L115；旧 AIDL 绑定来自更早版本，在 `51e24ef` 已改为单进程 `ServiceController`）｜上游已修 **是**（`v0.9.4:Ext.kt` L125-128 与 `main:Ext.kt` L148-151 补齐 `IllegalArgumentException` 捕获，并移除了 AIDL 分片链路）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大（本仓多进程 AIDL 保活解绑与分片确认协议放大）**。

### STAB-061: JNI C++ 桥接缺空指针与 OOM/异常检查，且线程附加失败直接 `abort()`

- **代码定位**：[android/core/src/main/cpp/jni_helper.cpp](../android/core/src/main/cpp/jni_helper.cpp#L25-L63)、[android/core/src/main/cpp/core.cpp](../android/core/src/main/cpp/core.cpp#L72-L98)（及 L198-L208、L333-L348）
- **现象与复现**：
  1. `jni_get_string()` 未检查 `str == nullptr`，调用 `CallObjectMethod(str, m_get_bytes)` 后不检查 `ExceptionCheck()` 或 `array == nullptr`，且 `malloc(length + 1)` 不判空；大订阅/大配置触发 OOM 时随即调用 `GetArrayLength(nullptr)` 引发 ART CheckJNI fatal 或 SIGSEGV 崩 `:remote`。
  2. `jni_new_string()` 未判 `str == nullptr` 直接 `strlen(str)`，调用 `NewByteArray(length)` 后不检查 `nullptr`/异常就直接 `SetByteArrayRegion`，大 JSON 响应（如 `getProxies`/`getConnections`）内存不足时在 `core.cpp:L202` 检查异常前即已原生崩溃。
  3. `jni_attach_thread()` 在 `AttachCurrentThread` 失败时直接 `abort()` 强杀进程（对比本文件 `observe_provider_pull` L221 安全返回 0）；且 `core.cpp` `#else` 非 `LIBCLASH` 桩分支中 `getTraffic`/`getTotalTraffic`/`getTrafficSnapshot` 声明返回 `jstring` 却无 `return` 语句（UB）。
- **自动化复现**：[batch13_low_level_transport_tun_audit_test.dart](../test/batch13_low_level_transport_tun_audit_test.dart) 中 `STAB-061` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:jni_helper.cpp` L20-48 仅补了 `str == nullptr`，仍无 `array`/`malloc`/`ExceptionCheck` 校验且保留 `abort()`）｜上游已修 **是**（`v0.9.4`/`main` 已彻底移除 `jni_helper.cpp`）｜继承 Mihomo **否**｜SlClash 引入/放大 **缺少 `51e24ef` 的 `str == nullptr` 防护**。

### STAB-062: `limit.go` 固锁低软限 75% 静默拒连，且 `tunCallbackLimit=4` 混用致 `protect` 与 `resolveProcess` 互饿死

- **代码定位**：[core/platform/limit.go](../core/platform/limit.go#L10-L42)、[core/lib.go](../core/lib.go#L56-L62)（及 L77-L169）
- **现象与复现**：
  1. `core/platform/limit.go` 在 `init()` 中读取启动初期的 `RLIMIT_NOFILE.Cur`（Go 运行时抬高软限之前）并永久锁死 `maxFdCount = Cur / 4 * 3`（软限 1024 时仅 768），既不尝试 `Setrlimit` 也不懒刷新；且每次出站拨号都执行两次系统调用 `dup(/dev/null)` + `close`，超阈值直接静默返回 `errBlocked` 阻断全量连接（含 DNS）；`open("/dev/null")` 失败更是直接 `panic` 崩进程（交叉引用 [STAB-001](stability-issues.md#stab-001-分应用代理模式下浏览网页一段时间后断连)）。
  2. `core/lib.go` 将高频出站 `handleProtect`、家庭网 `bindHome` 与慢速跨进程 Binder `handleResolveProcess` 共置于同一个容量为 4 的 `tunCallbackLimit` 信号量下，且使用不可取消的 `Acquire(context.Background(), 1)`。一旦 [STAB-039](stability-issues-deep.md#stab-039-Android-Q-进程识别因-createUnresolved-地址恒空全线失效且空包列表崩溃) 修复使进程解析生效，4 个慢 Binder 查包名即可饿死所有出站 socket `protect()`；同时 `handleStopTun()` 持有 `tunLock` + `runLock` 双锁调用 `th.close()` 排空信号量，任一回调卡住即锁死两把全局核心锁。
- **自动化复现**：[batch13_low_level_transport_tun_audit_test.dart](../test/batch13_low_level_transport_tun_audit_test.dart) 中 `STAB-062` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:core/platform/limit.go` L10-42 与 `51e24ef:core/lib.go` L42-86 完全一致）｜上游已修 **是**（`v0.9.4:core/platform/limit.go` 改为懒读上限 + 10ms 缓存 + 去 `panic`，`v0.9.4:core/lib.go` 拆离 `socketProtection` 并移除 `semaphore(4)`）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大（本仓 `bindHome` 亦共用该信号量）**。

### STAB-063: `CoreListeners` 在 `NonCancellable` 下无超时等待，且 `cleanupLocked` 停监听失败抛异常泄漏前台服务

- **代码定位**：[CoreListeners.kt](../android/service/src/main/java/com/follow/clash/service/CoreListeners.kt#L52-L89)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt#L379-L394)（及 L504-L519）、[CommonService.kt](../android/service/src/main/java/com/follow/clash/service/CommonService.kt#L96-L100)（及 L119-L127）
- **现象与复现**：
  1. `invokeCoreLifecycleAction()` 在 `withContext(NonCancellable)` 中以无超时 `suspendCoroutine` 等待 `Core.invokeAction("startListener"/"stopListener")`，调用者同时持有 `lifecycleMutex` 与 `State.runLock`（关联 [STAB-047](#stab-047-quickSetupAwait-在-NonCancellable-与-runLock-下无超时等待且-watchRuntimeCallback-不释放-settingsGate)），Go 侧阻塞或丢回调即永久死锁启停。
  2. `VpnService.cleanupLocked()` 与 `CommonService.cleanupLocked()` 在 `loader.unload()`、`shutdownComplete = true` 及 `stopSelf()` **之前**执行 `if (stopListeners) check(setCoreListeners(false))`。一旦 `stopListener` 返回 `false` 即抛 `IllegalStateException`，直接跳过前台通知卸载（`stopForeground(STOP_FOREGROUND_REMOVE)`）、广播注销与 `stopSelf()`；且在 `start()` 的 `catch` 块中该异常未被捕获，会直接泄漏前台服务与广播接收器。
- **自动化复现**：[batch13_low_level_transport_tun_audit_test.dart](../test/batch13_low_level_transport_tun_audit_test.dart) 中 `STAB-063` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef`/`main` 无 `CoreListeners.kt` 与 `CommonService.kt`）｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓双服务监听器清理协议引入）**。

### 批次 13 实机必测清单（Android 真机）

1. **`:remote` OOM/强杀后前端直接点操作**：开启 VPN 后用 `adb shell am kill` 杀掉 `:remote` 进程，直接点击仪表盘停止、切节点或改设置（不先切回后台），核对是否自动重建 Binder 绑定而非报 `Service disconnected`。
2. **高并发连接 + 开启 `PROCESS-NAME` 规则压力测试**：加载含 `PROCESS-NAME` 规则的配置，同时刷多标签页/下载/测速，观察是否出现 `blocked` 错误（FD 75% 阈限）或出站 `protect` 延迟飙升。
3. **超大订阅（>2000 节点）反复热切换与 `getProxies` 拉取**：在低内存设备上反复重载配置与打开代理/连接页，核对 `:remote` 不因 JNI OOM/空指针发生 `SIGSEGV` 或 CheckJNI 强退。
4. **端口冲突触发 `start()` 失败与 `stopListener` 异常清理**：占用混合端口触发启动失败回滚，核对前台通知立刻消失、无广播接收器泄漏且不卡死 `lifecycleMutex`。
