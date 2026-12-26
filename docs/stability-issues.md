# SlClash 稳定性问题调研与跟踪记录

本文档用于集中记录待排查与待修复的稳定性问题、代码定位、来源归属（上游继承 vs 本仓改动）、实机分叉验证方法及后续修复方向。

## 问题总览

| 编号 | 问题摘要 | 影响范围 | 状态 | 备注 |
| --- | --- | --- | --- | --- |
| [STAB-001](#stab-001-分应用代理模式下浏览网页一段时间后断连) | 分应用代理模式下浏览网页一段时间后断连，清后台重开恢复 | Android VPN / 分应用代理 | 已完成源码调研，待实机对照 | 多位用户反馈 |

---

## STAB-001: 分应用代理模式下浏览网页一段时间后断连

- **记录日期**：2026-12-26
- **状态**：源码调研完成，暂不修改，待实机对照锁定主因后统一推进

### 1. 用户反馈现象

- 多位用户反馈同一模式：开启**分应用代理（访问控制）**后，刚开始上网正常；
- 在**浏览网页 / 使用网络一段时间后**出现断连；
- **清除后台并重新打开、重新连接**后网络立即恢复正常；
- 运行一段时间后再次断连，循环往复。

### 2. 已核对可排除的环节

- 分应用配置的保存、JSON / AIDL / Recovery Checkpoint 编解码一致（[settings_contract.dart](../lib/services/settings/settings_contract.dart)、[VpnOptions.kt](../android/service/src/main/java/com/follow/clash/service/models/VpnOptions.kt)、[VpnRecoveryCheckpoint.kt](../android/service/src/main/java/com/follow/clash/service/VpnRecoveryCheckpoint.kt)）；
- 运行中修改分应用设置会正确判定为 `SettingsApplyKind.vpn` 并触发 [RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt) 中的 `reconfigureSettings` 重建 VPN 接口；
- 不存在“分应用列表未持久化或重启后丢失”的低级序列化缺陷。

### 3. 候选根因、代码定位与来源归属

| 序号 | 候选根因 | 代码位置 | 来源归属 | 与现象的匹配度 |
| --- | --- | --- | --- | --- |
| 1 | SlClash 自身未排除出 VPN，且 `establish()` 与 `initHook()` 间存在未保护窗口，导致持久出站 Socket 回环 | [VpnReceipt.kt](../android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)、[core/lib.go](../core/lib.go) | **上游 FlClash 继承** | 高（持久 UDP/QUIC 连接自环后必须杀 `:remote` 进程才恢复） |
| 2 | VPN `setHttpProxy(127.0.0.1:mixed-port)` 默认开启，与分应用 UID 路由 / 绕过域名 / 浏览器连接池冲突 | [config.dart](../lib/models/config.dart)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)、[VpnOptions.kt](../android/service/src/main/java/com/follow/clash/service/models/VpnOptions.kt) | **上游 FlClash 继承**（本仓仅新增分身/工作资料跳过） | 高（最容易在“分应用 + 浏览网页”场景触发） |
| 3 | 默认 `allowBypass = true` + 自动补全 `fake-ip` + 分应用默认隐藏系统组件导致跨路径 DNS / Fake-IP 缓存错配 | [config.dart](../lib/models/config.dart)、[config_pipeline.dart](../lib/services/mihomo_config/config_pipeline.dart)、[AppPlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt) | **上游继承** + **本仓补全 `fake-ip`** | 高（白名单模式与国产 ROM 网络加速叠加时尤为明显） |
| 4 | FD 75% 阈值静默拒连（`ShouldBlockConnection`）；顺带发现 `parseInetSocketAddress` 使进程解析失效且与 `protect` 共用信号量 | [core/platform/limit.go](../core/platform/limit.go)、[core/lib.go](../core/lib.go)、[Core.kt](../android/core/src/main/java/com/follow/clash/core/Core.kt) | FD 阈值：**上游继承**；`createUnresolved`：**本仓改动引入** | FD 触顶高匹配“运行一阵突然全断、杀进程恢复”；进程解析失效本身不直接导致断连 |
| 5 | 默认 TUN 协议栈切换为 `mips`、未调用 `setUnderlyingNetworks`、及国产 ROM 后台冻结 | [clash_config.dart](../lib/models/clash_config.dart)、[NetworkObserveModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt) | `mips` 默认值：**本仓 `e563286` 跟随 Mihomo v1.19.35**；其余：**上游继承** | 中（需实机切栈与按机型对比确认） |

#### 细节说明

1. **自身在 VPN 内 + 未保护窗口自环**
   - `VpnReceipt.Attempt.applyApplications` 在白名单模式追加 `+ self`，在黑名单模式移除 `- self`，关闭访问控制时同样包含自身；主进程与 `:remote` 共享同一 UID，完全依赖 `dialer.SetRuntimeSocketHook` 调用 `VpnService.protect(fd)`。
   - `VpnService.start()` / `reconfigureSettings()` 先执行 `startCoreListeners()` 和 `Builder.establish()`，最后才调用 `Core.startTun()` → `th.initHook()` 安装 `runtimeSocketHook`。`reconfigureSettings()` 或智能暂停恢复会先执行 `clearTunHooks()` 将其置空。
   - 窗口期内建立的长期复用 socket（如 Hysteria2 / TUIC / WireGuard / QUIC / DoQ 或健康检查连接）未被 `protect`，进入自环后持续超时，且只有杀掉 `:remote` 进程重开才能清理（上游 FlClash `#2966`、`#3009` 实锤同类问题）。

2. **`setHttpProxy` 与分应用、浏览器的双路径冲突**
   - `VpnProps.systemProxy` 默认 `true`，单用户设备会在 `VpnService.Builder` 上设置 `ProxyInfo.buildDirectProxy("127.0.0.1", port, bypassDomain)`。
   - 手机浏览器优先走系统 HTTP 代理（`127.0.0.1:<mixed-port>`），但 `bypassDomain`、DNS 与 QUIC 走 TUN。Android 文档明确指出 `setHttpProxy` 与分流隧道（split tunnel）组合不可靠；在分应用按 UID 维护路由与 `ProxyInfo` 时，切网、弱网或 ROM 电源策略容易造成浏览器代理连接池僵死。

3. **`allowBypass` + `Fake-IP` + 分应用系统组件边界**
   - `VpnProps.allowBypass` 默认 `true`，遇到国产 ROM 的 WLAN+ / 双通道加速 / 智能选网时可能把连接绑定到物理网卡绕过 VPN；
   - 配置管线在订阅缺省 `dns.enhanced-mode` 时自动补入 `fake-ip`（`198.18.0.0/15`）；
   - 访问控制默认 `isFilterSystemApp: true` 且过滤 `"android"`。白名单模式下若跨 UID 辅助组件或绕过路径与 TUN 混用 Fake-IP / 真实 IP 缓存，浏览器会持续命中失效地址直到清后台。

4. **FD 阈值静默拒连 & 进程解析失效**
   - `core/platform/limit.go` 在每次出站拨号前通过 `dup(/dev/null)` 校验当前 FD 是否超过 `RLIMIT_NOFILE * 3 / 4`（部分设备软限 1024 → 仅 768），超限后直接返回 `errBlocked` 且无前端提示。
   - `Core.parseInetSocketAddress` 返回 `InetSocketAddress.createUnresolved(host, port)`，其 `.address` 恒为 `null`，导致 `VpnService.resolverProcess` 中 `source.address != null && target.address != null` 恒为 `false`，Android 10+ 实际跳过了 `getConnectionOwnerUid`；同时 `handleProtect` 与 `handleResolveProcess` 共用容量仅 `4` 的 `tunCallbackLimit` 信号量。

5. **默认 `mips` 协议栈与底层网络同步**
   - 提交 `e563286` 将默认 `tun.stack` 从 `mixed` 切为 `mips`（跟随 Mihomo v1.19.35）；
   - `NetworkObserveModule.setUnderlyingNetworks` 目前被注释为空实现。

### 4. 实机分叉排查清单

#### A. 向反馈用户确认 4 项共性信息
1. 分应用模式是**白名单（仅选中）**还是**黑名单（排除所选）**？
2. 断连时是否仅被代理的浏览器异常，还是未代理的应用也异常？顶部 VPN 图标是否仍在？
3. 手机品牌 / 系统版本、使用的浏览器、代理节点协议（VLESS / Trojan / Hysteria2 / WireGuard 等），以及该问题是否在升级到 `mips` 默认版本之前就已经存在？
4. 断连时的最小恢复动作：
   - 仅划掉浏览器即恢复 → 重点指向 `setHttpProxy` 或浏览器 Fake-IP / DNS 缓存；
   - 仅在 SlClash 内断开再重连即恢复 → 重点指向 VPN 状态 / 路由 / `mips` 栈；
   - 必须划掉 SlClash 后台（杀进程）才恢复 → 重点指向未保护 socket 自环、FD 触顶 `errBlocked` 或 ROM 后台冻结。

#### B. 四组单一变量对照测试（不改代码）
1. 关闭「系统代理（`system-proxy`）」，保留 TUN + 分应用模式；
2. 关闭「允许绕过（`allow-bypass`）」；
3. 将「TUN 协议栈（`tun.stack`）」从 `mips` 切换为 `gvisor` 或 `system`；
4. 将 DNS 解析模式临时从 `fake-ip` 切换为 `redir-host`。

> Beta 构建用户可同步开启「工具 → 日志 → 更多 → 运行体检」并在复现后导出体检摘要与断连前后日志，重点检索 `errBlocked`、`protect`、TUN 自环地址、`vpn_revoked`、`session_not_operational` 与 `network_handover_close_connections`。

### 5. 后续修复方向（待确认后实施）

1. **P0 · 消除 `establish()` 前未保护窗口并防自环**：核查 `VpnService` 启动与 `reconfigureSettings` 时序，在 TUN 建立前确保不会遗留未保护的持久出站 socket（或明确评估自身排除策略与 UI 请求代理路径）。
2. **P0 · 补齐可观测性**：对 `ShouldBlockConnection()` 触发、`protect(fd)` 失败以及 VPN 重建回执补足明确日志与诊断计数，避免静默断流无迹可查。
3. **P1 · 分应用模式与 `systemProxy` / `allowBypass` 兼容治理**：在保留 Android VPN `systemProxy` 能力的前提下，依据实机对照结果评估分应用模式下的默认策略或隔离方案。
4. **P1 · 修复进程解析与信号量隔离**：修正 `Core.parseInetSocketAddress` 导致的 `getConnectionOwnerUid` 失效，并拆分 `protect()` 与 `resolveProcess()` 的信号量避免高并发互相阻塞。
