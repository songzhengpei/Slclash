# Android VPN 服务索引

从 [RemoteService](src/main/java/com/follow/clash/service/RemoteService.kt) 的方法名定位。Binder、系统撤销、自动恢复与物理 VPN 各自可能先到，追踪时先固定会话 ID、启动时间和意图代次。

| 现象 | 依次检查的入口 | 需要核对 |
|---|---|---|
| 启动失败或重入 | `onCreate`、`handleStartService`、`rollbackStart` | 上次物理停止是否完成，当前启动是否仍持有同一代访问权 |
| 停止后又启动 | `handleStopService`、`stopActiveSessionLocked`、`handleServiceDisconnected` | 显式停止是否已作废旧恢复请求，断连回调是否来自旧代理代次 |
| 暂停或恢复异常 | `reconcileSmartPauseStateLocked`、`transitionSmartPauseLocked`、`resumePausedSessionLocked` | [策略](src/main/java/com/follow/clash/service/SmartPausePolicy.kt)只给出决策。持锁后重新观察物理网络，核对前台应用保留期、手动恢复保护与停止意图 |
| 进程回收 | `persistCheckpoint`、`recoverFromCheckpoint`、`completePendingRecoveryLocked` | [检查点](src/main/java/com/follow/clash/service/VpnRecoveryCheckpoint.kt)仍属于当前会话、配置和启动轮次。新意图到达后旧结果不能覆盖新状态 |
| 设置未生效 | `submitSettings`、`applyRuntime`、`publishRuntime`、`reconfigureSettings` | 对照预期和实际 SettingsFence、当前 YAML、回执与网卡。迟到回调再检查所有权 |
| 切换订阅后断网 | `applyRuntime`、[publishProfileWithIpv6](src/main/java/com/follow/clash/service/ProfileIpv6.kt)、`undoRuntimeCommit` | 地址族变化先重建再发布，失败恢复旧网卡，再失败隔离 |
| 节点选择错位 | `submitSelection`、`isolateUnconfirmedRuntime` | 同摘要也可能换过 Provider 集合。隔离期间不可把未确认选择当作已提交 |

## 锁与写入权

- [State](src/main/java/com/follow/clash/service/State.kt) 持有进程级 `runLock`。它串行化会话转换与设置提交。快照同步更新，异步 presence 文件只供辅助观察。
- [ServiceLifecycle](src/main/java/com/follow/clash/service/ServiceLifecycle.kt) 通过短时 monitor 登记意图、失效和停止凭据。先释放 monitor，再等待前次停止或获取 `runLock`。持 `runLock` 时可短时复核意图。禁止持 monitor 等待锁、磁盘或网络。
- [SettingsGate](src/main/java/com/follow/clash/service/SettingsFence.kt) 在 `runLock` 内访问，原子 `sessionChanged()` 例外。核对 sessionId、state、epoch 和 configRevision。校验候选摘要可在锁外执行，提交前重查。异步操作只由所属票据结束，超时和服务重建不能替代确认。
- [VpnService](src/main/java/com/follow/clash/service/VpnService.kt) 建立文件描述符，启动内核并生成 [VpnReceipt](src/main/java/com/follow/clash/service/VpnReceipt.kt)。仅当前运行会话的 ID 与启动时间同时匹配才可使用。实际连通性仍须通过受管应用请求核实。

## 区分前台刷新与服务状态

面板遮挡会暂停仪表盘动画，切换主页会停止界面流量读取。诊断断连时先核对原生会话和 TUN 回执，不能从曲线是否移动推断 VPN 已停止。复查进程恢复时对照[智能暂停和网络恢复](../../docs/architecture.md#智能暂停与网络恢复)。

## 验证

全新克隆先按 [开发说明](../../docs/development.md) 在根目录完成一次 ARM64 APK 构建，生成本地 SDK 配置和 Gradle Wrapper。在 android 目录运行 `bash gradlew :service:testDebugUnitTest :common:testDebugUnitTest`，按问题核对 ServiceLifecycleTest、SettingsFenceTest、SmartPausePolicyTest、VpnReceiptTest 与 ProfileIpv6Test。检查 XML 中实际执行的用例和跳过数。

对照 [Android TUN 契约](../../docs/android-tun-contract.md) 在独立 ARM64 设备验证授权、双栈、切网、手动停止和进程回收。不得中断日用 VPN。
