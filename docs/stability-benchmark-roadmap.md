# SlClash 外部对标（FlClash 上游 + Bettbox）与减法优先修复路线图

本文档为 `fix/vpn-stability` 分支 **批次 14** 交付物，整合全部 13 批排查结果（`STAB-001`~`STAB-063`，分载于 [stability-issues.md](stability-issues.md)、[stability-issues-deep.md](stability-issues-deep.md) 与 [stability-issues-core-pipeline.md](stability-issues-core-pipeline.md)），并依据 [演进与修复原则](architecture.md#演进与修复原则)（单一事实来源、减法优先、体验不退化、边界隔离、优先平台/内核原生能力）形成最终修复路线图。本阶段仍遵循 **选项 A（业务代码 0 改动）**。

---

## 一、上游 `chen08209/FlClash` 高价值修复扫库（`v0.8.93` → `v0.9.4` Go 时期 + `main` 共享层）

核查范围：`v0.8.93..v0.9.4`（230 个提交，与本仓同为 Go/Mihomo 栈）与 `v0.9.4..main`（264 个提交，仅筛选 Android 与 Flutter 共享层；桌面 Helper/Tray/Rust Concord/MITM/Liquid Glass 已按 [AGENTS.md](../AGENTS.md) 排除）。

### 1.1 直接对应本仓 `STAB-xxx` 且上游已有成熟实现

| 上游提交 / 版本 | 修复内容与参考文件 | 对应本仓编号 | 建议处置 |
| --- | --- | --- | --- |
| `v0.9.4:core/platform/limit.go` | 去 `init()` `panic`；懒读 `RLIMIT_NOFILE`（避开 Go 抬限前捕获旧软限）；10ms 探测缓存窗口 | `STAB-062` / `STAB-001` | **直接吸收**（~90 行，零复杂度） |
| `v0.9.4:core/lib.go` + `43a7af8:core/protect.go` | 拆离 `socketProtection` 与 `handleResolveProcess`，移除共享 `semaphore(4)`；**补保护 VPN 建立前已打开的出站 socket** | `STAB-062` / `STAB-039` + **新盲区** | **直接吸收**（`protect.go` 仅 92 行） |
| `b584297:NetworkObserver.kt` | 进程单例 `object NetworkObserver`；API 31+ `registerBestMatchingNetworkCallback`；按前缀归一化 `IFA_F_TEMPORARY` 临时 IPv6 | `STAB-052` / `STAB-053` | **直接吸收**（161 行替换分散观察逻辑） |
| `09e7e56` + `b13cf52:core/connection.go` | 切网统一 `CloseConnections` + `ResetNetwork()` 遍历出站（覆盖 WireGuard/Hysteria2/TUIC）+ `dns.ClearAll()` | `STAB-054` / `STAB-055` | **参考化简**（评估收拢 69KB 切换补丁） |
| `v0.9.4:Ext.kt` (L125-128) | `receiveBroadcastFlow` `awaitClose` 捕获 `IllegalArgumentException` | `STAB-060` / `STAB-041` | **直接吸收**（3 行） |
| `7a63bb4:lib/core/lib.dart` | Android `stop` 等待抢跑中的 `start`，避免停止被迟到启动覆盖 | `STAB-051` / `STAB-057` | **直接吸收** |
| `c982039` | VPN 授权弹窗随请求结束/Activity 解绑释放，磁贴由状态派生始终可点 | `STAB-040` / `STAB-042` | **直接吸收** |
| `main:lib/providers/actions/core.dart` | `_connectCore` 异常时复位 `CoreStatus.disconnected` | `STAB-057` | **直接吸收**（2 行） |
| `main:profiles.dart` / `application.dart` | 批量更新订阅补 `catchError` 隔离；定时更新补 `mounted` 检查 | `STAB-033` / `STAB-030` | **直接吸收** |

### 1.2 上游新增高价值修复（未在既有 63 项中单列，建议顺带纳入）

1. **VPN 启动前出站 socket 补保护（`43a7af8` `core/protect.go`）**：应用配置先于 `startTun` 时，Mihomo 已打开的 DoH/WireGuard/长连接 socket 在 VPN 生效后会被 Android 路由回 TUN 形成环路；用 92 行 `socketProtector` 暂存并在 TUN 激活时补 `protect()`，彻底堵住隐性回环。
2. **超大订阅防崩溃与主线程减负（`5984c16`、`2201c19`、`49fc786`）**：限制超大配置触发的 OOM，把 Core 调用/事件转发与已安装应用列表读取移出 Android 主线程 / UI Isolate。
3. **DNS 追加 `system://` 保留默认上游（`38c1140`、`f3cf8dc`）**：订阅未写 `nameserver` 时保留默认上游再追加 `system://`，避免意外覆盖掉所有外部解析器。
4. **空闲态停止无谓内核内存轮询（`7393ea4`）**：仅前台按需采样，后台/空闲不唤醒内核，降低耗电与后台压力。
5. **自动测速组首次切出不可用首节点（`7d5db7e`）**：避免新配置初次健康检查卡在失效首节点。

---

## 二、`appshubcc/Bettbox` 深度对标（同样基于 FlClash + Go Mihomo）

### 2.1 最核心的架构共识

**FlClash（`v0.9.4`/`main`）与 Bettbox 两个项目不约而同地淘汰了 `:remote` 双进程 AIDL + `RemoteService` 拆分。**
对比可见：SlClash 的 `RemoteService.kt` 已膨胀至 2,697 行，且 `STAB-041`、`STAB-047`~`STAB-052`、`STAB-056`~`STAB-058`、`STAB-060`、`STAB-063` 这 **13 项高危缺陷**几乎全部由「双进程 AIDL + 双服务保活拆分 + 自研围栏/看门狗」直接引入或放大；反观 Bettbox 单进程结构下，`BettboxVpnService.kt` 约 450 行、`SmartAutoStop.kt` 约 150 行、无 AIDL 分片与跨进程状态对账。

### 2.2 值得 SlClash 直接吸收的 5 个低复杂度高体验设计

| 设计点 | Bettbox 参考实现 | 对 SlClash 的价值与减法收益 |
| --- | --- | --- |
| **三态 `setUnderlyingNetworks`** | `VpnPlugin.kt:L301-370` + `BettboxVpnService.kt:L188-223` | API 29+ 在线传 `null`（`FollowSystemDefault`），持续无物理网防抖后传 `emptyArray()`（`Offline`）告知系统真实离线，仅 Android 9 显式绑定；直接协同修复 `STAB-001` 与假在线卡死 |
| **TUN 秒拒 TCP/853 私有 DNS** | `core/tun/tun.go:L33-44`（`privateDnsTunnel`，仅 12 行） | 拦截发往 VPN DNS 的 DoT 853 探测并立刻关闭，消除 Android Private DNS 导致的数秒首包黑洞 |
| **Bionic 原生内存归还 `mallopt`** | `core/platform/memory_android.go`（39 行） | 在 `onTrimMemory`/`onLowMemory` 调用 `mallopt(M_PURGE_ALL/M_PURGE)` 真正释放原生页，降低后台 LMK 查杀率 |
| **Go 侧延迟测速 300ms 批量合推 + 过期取消** | `core/delays.go` | 切网/切订阅立刻取消在途测速并合批回推，避免单条结果轰炸 UI 与过期延迟污染节点列表 |
| **轻量化 `SmartAutoStop` + `START_STICKY` 恢复** | `SmartAutoStop.kt`（150 行）+ `BettboxVpnService.kt:L232-247` | 单 `Mutex` + 网络指纹覆盖态，配合系统 `START_STICKY` 恢复而非 15s 穿透 Doze 的 `AlarmManager` 闹钟轮询 |

### 2.3 明确不学（避坑项）

- **不学 `Bettbox/core/suspend.go`**：使用 `reflect` + `unsafe.Pointer` 篡改 Mihomo 内部私有结构体字段，升级内核极易内存破坏，违背本仓补丁最小化与公开接口原则。
- **不学 `Bettbox/core/platform/limit.go`**：其仍残留旧版 FlClash `init()` 固锁软限 75% 的缺陷（应直接采纳 **FlClash `v0.9.4:limit.go`**）。

---

## 三、全仓 `STAB-001` ~ `STAB-063` 减法优先修复路线图（5 条轨道）

按 [演进与修复原则](architecture.md#演进与修复原则)，不搞「63 个单点打补丁」，而是收拢为 **5 条根因轨道**；每条轨道明确**要删除/合并的复杂度**，并在落地时同步把对应 `batch1`~`batch13` 审计测试中的复现断言翻转为回归守卫。

### Track 1（P0｜核心主干：VPN 生命周期、网络观测与 DNS/切网恢复）
- **覆盖编号**：`STAB-001`, `STAB-039`, `STAB-042`, `STAB-047`, `STAB-048`, `STAB-049`, `STAB-050`, `STAB-051`, `STAB-052`, `STAB-053`, `STAB-054`, `STAB-055`, `STAB-060`, `STAB-062`, `STAB-063`（+ FlClash `43a7af8` `protect.go` + Bettbox `privateDnsTunnel` & 三态 `setUnderlyingNetworks`）
- **核心做法**：
  1. **网络观测升格为进程单例 `NetworkObserver`**（对齐 FlClash `b584297`）：脱离 `RemoteService` 生命周期，API 31+ 用 `registerBestMatchingNetworkCallback`，归一化 `IFA_F_TEMPORARY` 临时 IPv6，配合 Bettbox 三态 `setUnderlyingNetworks` 与 `privateDnsTunnel`（TCP/853 秒拒）。
  2. **DNS 与切网恢复解耦**：修复 `core/dns_handover.go` 互斥分支（切网必清 DNS 缓存与重置解析器连接）；不再把网络切换清理绑死在 `smartPauseConfig.closeConnections`；吸收 `core/protect.go` 补保护 VPN 前 socket；评估以 `ResetNetwork()` 统一覆盖 WireGuard/H2/MASQUE 并缩减惰性池滞留。
  3. **启停/恢复/清理状态机止血与减法**：
     - 消除 `quickSetupAwait` / `invokeCoreLifecycleAction` 在 `NonCancellable` + 全局锁下的无超时死锁；`cleanupLocked` 无论 `stopListener` 成败必执行 `loader.unload()` 与 `stopSelf()`；
     - `rollbackStart` 统一清恢复检查点与闹钟；`VpnRecoveryWatchdog` 持久化重试次数并接入标准 `ApplicationExitInfo.REASON_USER_REQUESTED`（或直接简化退场，改靠系统 `START_STICKY`）；
     - 修复 `Core.parseInetSocketAddress`（恢复 `InetAddress.getByName` 与 `firstOrNull()`）与 `SuspendModule` Doze 监听；
     - Flutter 侧补充原生过渡态收敛与事件推送，消除 `handleStop` 误启统计定时器与 `useService` 断连不重连。
- **架构拍板点（进入 Track 1 前请确认）**：
  - **选项 1A（稳妥渐进）**：保留 `:remote` 进程边界，先将 `NetworkObserver` 独立、收口 `RemoteService`/`VpnService` 清理与看门狗缺陷，修复 `bindServiceFlow`（补 `onBindingDied`/`onNullBinding` 与自动重连）。改动面可控，最先见效。
  - **选项 1B（彻底减法）**：对齐 FlClash `v0.9.4` 与 Bettbox，合并单进程取消 AIDL 与 `RemoteService`（可净删 ~2,500+ 行双进程同步/分片/围栏代码），从根源消灭跨进程撕裂；但需完整重构 `ServicePlugin`/`VpnService` 与相关单测，实机回归周期更长。

### Track 2（P0｜Go 内核崩溃防护、JNI 边界与内存/FD 健壮性）
- **覆盖编号**：`STAB-043`, `STAB-044`, `STAB-045`, `STAB-046`, `STAB-061`, `STAB-062`（+ Bettbox `mallopt(M_PURGE)` + FlClash `limit.go`/`lib.go`）
- **核心做法**：
  - 统一 Go 异步入口 `defer recover()` 与空指针/类型断言防护；`logSubscriber` 加锁防止竞态双关闭；离线快照 `handleMaterializeProfileSnapshot` 解析后显式关闭所有 Provider 并隔离副作用。
  - 替换 `core/platform/limit.go` 为 FlClash `v0.9.4` 懒读 + 10ms 缓存版；按 `v0.9.4:core/lib.go` 拆离 `socketProtection` 与 `resolveProcess`，彻底移除共享 `semaphore(4)`；接入 `mallopt(M_PURGE_ALL/M_PURGE)`。
  - `jni_helper.cpp` / `core.cpp` 补齐 `nullptr`、`ExceptionCheck()`、`malloc` 校验，移除 `abort()`，补全非 `LIBCLASH` 桩返回值。
- **减法收益**：删除 `tunCallbackLimit` 混用锁与无意义 `dup` 热路径，Go/JNI 边界收口清晰。

### Track 3（P0/P1｜核心 IPC 容错、代理组加载与选节点收口）
- **覆盖编号**：`STAB-056`, `STAB-057`, `STAB-058`, `STAB-059`, `STAB-008`, `STAB-009`, `STAB-010`, `STAB-036`, `STAB-040`, `STAB-041`
- **核心做法**：
  - `CoreEventManager`、`Service._internal` 事件分发逐监听器/逐条 `try/catch` 隔离；`CoreController` 统一安全 JSON 解码守卫；`_connectCore` 异常复位 `disconnected`，`preload` 给 `syncState` 加超时。
  - `_isSnapshotWritableGroups` 改为「存在非空组即可写」（不再因 1 个空分组拒载整页）；切订阅重置 `_lastPreheatGroupsRefreshAt`；`initCore` 捕获异步异常。
  - 选节点简化收口：`restoreSelectorDefault` 先确认再改持久化态；热设置不再无故 `expired` 吞掉用户切节点点击；理顺 `SelectionCommit` 超时与 `runLock` 竞争。
  - 修复 `AppPlugin` 吞 `ActivityResult`、权限回调挂死、应用列表刷新与 `ServicePlugin`/`TempActivity` 协程泄漏；收口 `SmartAutoStopManager` 网络事件防抖与单锁（借鉴 Bettbox）。
- **减法收益**：去掉过度苛刻的整页拒载门控与多余选节点状态回弹分支，测速批量合推减少 UI 抖动。

### Track 4（P1｜配置管道、JS 泄漏、持久化与冷启动崩溃）
- **覆盖编号**：`STAB-002`~`STAB-007`, `STAB-026`~`STAB-035`, `STAB-037`, `STAB-038`
- **核心做法**：
  - 立即修复 `STAB-026`（`clash://` DeepLink 100% 崩溃）、`STAB-027`（暗色状态栏不可见）、`STAB-031`（QuickJS 每次执行泄漏原生运行时）。
  - 配置合成管道补齐 YAML 异常类型边界校验与 `MATCH` 规则兜底；批量订阅更新单条 `try/catch` 隔离并按 ID 计数维护 `isUpdatingProvider`；修复启动免责声明序、`BackBlock` 引用计数、20 分钟定时更新异常断链。
  - 修复 `MediaCheckCache.purgeExpired` 真实裁剪过期样本、`RulesDao`/`Database.restore` 覆盖语义、`Preferences.getConfig` 反序列化容错与初始化失败可重试。

### Track 5（P2/P3｜UI/工具/网络配置与维护细节收尾）
- **覆盖编号**：`STAB-011`~`STAB-025`
- **核心做法**：在前 4 条主干轨道稳定并通过真机实测后，集中处理订阅表单边界、规则页/网络页配置校验、备份恢复与小组件提示等 P2/P3 项，不做无谓重构。

---

## 四、本轮排查收尾统计（`STAB-001` ~ `STAB-063`）

- **覆盖深度**：全部 13 批排查 + 批次 14 外部双对标完成，共记录 **63 项独立稳定性问题**（均附四维来源归属与 Android 真机必测清单），累计落地 **13 套自动化审计测试（101 项测试全部通过）**。
- **生产代码状态**：`lib/`、`android/`、`core/` 全程保持 **0 行改动**；所有文档与测试文件均严格控制在 500 行以内并通过 `scripts/check_repo_health.py` 检查。
