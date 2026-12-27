# SlClash 核心主链路稳定性排查记录（批次 10 ~ 12）

本文档承接 [stability-issues.md](stability-issues.md)（专题与批次 1 ~ 4，`STAB-001`~`STAB-025`）与 [stability-issues-deep.md](stability-issues-deep.md)（批次 5 ~ 9，`STAB-026`~`STAB-046`），聚焦核心主链路（VPN 启停/热切换/崩溃自恢复、网络与 DNS 切换恢复、核心 IPC 与代理组选节点状态机）。遵循相同的**选项 A（只排查记录不改业务代码）+ 四维来源归属**原则。

---

## 核心主链路问题总览

| 编号 | 批次 | 问题摘要 | 严重度 | 归属速览（FlClash 继承 / 上游已修 / Mihomo / SlClash） | 状态 |
| --- | --- | --- | --- | --- | --- |
| [STAB-047](#stab-047-quickSetupAwait-在-NonCancellable-与-runLock-下无超时等待且-watchRuntimeCallback-不释放-settingsGate) | 批次 10 | `quickSetupAwait` 在持有 `State.runLock` 且 `NonCancellable` 下无超时 `suspendCoroutine` 等 Go `quickSetup`，叠加 `watchRuntimeCallback` 永不释放 `settingsGate.busy`，可永久死锁 `:remote` 状态机 | **高** | 部分（Go `quickSetup` 无 `recover`/超时继承 `51e24ef`） / **是**（`main` 重写内核） / 否 / **本仓 `RemoteService` 锁与门控设计放大为永久死锁** | 已写测试复现，待修复 |
| [STAB-048](#stab-048-rollbackStart-成功分支漏清恢复检查点与看门狗导致配置回滚或失活后-15-秒复活-VPN) | 批次 10 | `rollbackStart` 仅在清理失败分支清检查点，成功分支漏调用 `clearRecoveryCheckpoint` 与取消看门狗，`reconfigureSettings` 双重失败或 `smartResume` 失活回滚后 15s 自动复活死 VPN | **高** | 否 / ➖ 不适用 / 否 / **本仓自研恢复检查点引入** | 已写测试复现，待修复 |
| [STAB-049](#stab-049-VpnRecoveryWatchdog-重装计数仅存进程内存可致无限-15s-唤醒死循环且漏判标准清后台) | 批次 10 | `VpnRecoveryWatchdog.triggerRearmsUsed` 为 `:remote` 进程内易失变量，崩溃/FGS 受限时重装上限失效成无限 15s 精确闹钟循环；`onAlarm` 绕过 `TaskRemovalExitGuard` 且后者漏判 `REASON_USER_REQUESTED` | **高** | 否 / ➖ 不适用 / 否 / **本仓自研看门狗与清后台守卫引入** | 已写测试复现，待修复 |
| [STAB-050](#stab-050-VpnService-脱离-RemoteService-吊销漏清理且划后台存在无锁与短命协程截断竞态) | 批次 10 | `VpnService.onRevoke` 脱离 `RemoteService` 时漏清 `delegate`/`options` 且不启 `PhysicalCleanup` 重试；`VpnService.onTaskRemoved` 无锁无 `invalidate` 竞态；`RemoteService.requestTaskRemovalStop` 用 `serviceJob` 易被 `onDestroy` 截断 | **高** | 否（`51e24ef`/`main` 无双服务拆分状态机） / ➖ 不适用 / 否 / **本仓双服务状态机引入** | 已写测试复现，待修复 |
| [STAB-051](#stab-051-SetupAction-对原生-STARTINGSTOPPING-过渡态缺少后续收敛且-handleStop-误启统计定时器) | 批次 10 | Flutter 仅拉取无推送；`initStatus` 遇 `STARTING`/`STOPPING` 一次空转即置 `needInitStatus = false` 退出；`handleStop` 遇 `STOPPING` 重启统计定时器使 UI 假在线 | 中-高 | 否（`51e24ef` 无四态会话模型） / ➖ 不适用 / 否 / **本仓四态会话与单向拉取模型引入** | 已写测试复现，待修复 |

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
