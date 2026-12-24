# 按任务定位代码

从仓库根目录运行命令。表中 Dart 测试路径接在 `flutter test` 后。先看状态归属，再沿提交路径定位，避免从生成代码反查。

| 任务 | 第一处入口 | 谁写入，哪些行为必须保留 | 定向测试 |
|---|---|---|---|
| 配置覆写 | [ConfigOverrides](../lib/services/mihomo_config/config_overrides.dart) → [合成](../lib/services/mihomo_config/config_pipeline.dart) | 只改全局白名单或当前订阅。保留原文及来源标记，凭据不可跨订阅 | [字段归属](../test/mihomo/runtime_config_ownership_test.dart) |
| 生效与回滚 | [偏好监听](../lib/providers/settings_apply.dart) → [应用队列](../lib/services/settings/settings_apply_queue.dart) → [运行提交](../lib/providers/actions/setup_action.dart) | [提交所有者](../lib/services/mihomo_config/runtime_config_commit.dart)串行化运行写入。[提交](../lib/services/settings/settings_commit.dart)失败后保留较新编辑 | [队列](../test/settings/settings_apply_queue_test.dart)、[事务](../test/settings/settings_commit_test.dart) |
| VPN 启停与内核 | [RemoteService](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt) → [VpnService](../android/service/src/main/java/com/follow/clash/service/VpnService.kt) | [原生快照](../android/service/src/main/java/com/follow/clash/service/State.kt)确认会话。保持 [TUN 契约](android-tun-contract.md)、系统代理语义和[补丁集合](../core/patches/mihomo/README.md) | JVM、[VPN 参数](../test/settings/settings_contract_test.dart) |
| 暂停误恢复与切网 | [策略](../android/service/src/main/java/com/follow/clash/service/SmartPausePolicy.kt) → [RemoteService](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt) | 服务持锁重读现场后应用决策，保留显式停止和手动恢复保护。网络回调不能单独启动会话 | JVM 的 [SmartPausePolicyTest](../android/service/src/test/java/com/follow/clash/service/SmartPausePolicyTest.kt)、[应用端状态](../test/providers/smart_auto_stop_test.dart) |
| 节点、测速、媒体 | [节点动作](../lib/providers/actions/proxies_action.dart) → [控制器](../lib/core/controller.dart) | ProxiesAction 针对当前订阅选择，运行叶子包含动态下载节点。健康、GPT、YouTube 独立且有界 | [并发预算](../test/services/providers/media_probe_budget_test.dart)、[媒体检测](../test/views/profiles/media_check_test.dart) |
| 订阅与备份 | [源事务](../lib/services/profile_source_journal.dart)、[统一导出](../lib/services/unified_backup_export/source_snapshot.dart)、[恢复](../lib/services/backup/unified_backup_service.dart) | 事务日志与数据库凭据协调源文件。先恢复未结事务，旧配置可读，本机 MCP 设置不随备份迁移 | [源恢复](../test/services/backup/profile_source_journal_test.dart)、[旧字段](../test/models/legacy_desktop_config_test.dart)、[导出](../test/services/unified_backup_export/source_snapshot_test.dart) |
| 资源更新 | [调度](../lib/services/resources/resource_update_scheduler.dart) | 以原生会话确认决定自动派发。切换和取消时防止迟到请求写入新会话 | [调度测试](../test/services/resources/resource_scheduler_test.dart) |
| 运行体检 | [Dart 资格](../lib/services/diagnostics/beta_diagnostics.dart) → [原生账本](../android/common/src/main/java/com/follow/clash/common/DiagnosticStore.kt) | 账本按代次写入，核对包名、渠道、同意和安装标识。[解释口径](beta-diagnostics.md)禁止从无样本推导正常 | [资格测试](../test/services/diagnostics/beta_diagnostics_test.dart)、JVM |
| 新增 MCP 工具 | [注册](../lib/services/agent/agent_service.dart) → [协议](../lib/services/agent/mcp_protocol.dart) | 名称唯一。读工具默认脱敏。操作委托给原业务写入者，覆写用提案与队列。参阅 [MCP](mcp.md) | [握手和权限](../test/services/agent/mcp_http_server_test.dart)、[提案](../test/services/agent/agent_proposal_lifecycle_test.dart) |
| 主题与仪表盘 | [主题](../lib/theme/static_theme.dart)、[界面约束](ui-renewal.md)、[仪表盘口径](dashboard.md) | 主题经 ThemeAction，流量采样经 [SetupAction](../lib/providers/actions/setup_action.dart)。保留亮暗视觉、后台采样边界与会话隔离 | [主题](../test/theme/)、[采样](../test/providers/dashboard_sampling_test.dart)、[弹层](../test/widgets/sheet_surface_golden_test.dart) |
| 遮挡与离页计时 | [点阵](../lib/views/dashboard/widgets/hero_link_path.dart)、[趋势](../lib/views/dashboard/widgets/overview_traffic_chart.dart)、[订阅时间](../lib/views/profiles/profile_labels.dart) | 区分路由遮挡和切换主页。遮挡期间继续接收流量，切页后只更新时长 | [动画](../test/views/dashboard/hero_link_path_test.dart)、[计时](../test/providers/dashboard_traffic_scope_test.dart)、[订阅](../test/views/profiles/profile_overview_test.dart) |
| 日志与 MCP | [日志首屏](../lib/views/logs.dart)、[MCP 控制器](../lib/services/agent/mcp_controller.dart) | 保留暂停跟随，区分服务自动刷新与设置页地址预览 | [日志](../test/views/logs_test.dart)、[地址刷新](../test/services/agent/mcp_settings_test.dart) |

## 验证顺序

首次按[开发说明](development.md)在根目录构建 ARM64 APK，生成 SDK 配置和 Gradle Wrapper。JVM 在 android 目录运行 `bash gradlew :app:testDebugUnitTest :service:testDebugUnitTest :common:testDebugUnitTest`。Windows 使用 `gradlew.bat`。

1. 依照[开发环境](development.md)准备锁定版本，运行 `python3 scripts/check_repo_health.py`。生成源有变更时按 [AGENTS](../AGENTS.md) 重新生成，再执行 `flutter analyze --no-fatal-infos lib test` 和相关测试。
2. 配置或内核变更先运行 `flutter test test/mihomo` 生成本轮配置样本。按构建流程应用补丁，运行 `go -C core test -count=1 ./configfixture ./providerbridge` 与 `python3 scripts/check_mihomo_patch_contracts.py`。禁止复用其他提交生成的样本。
3. 合入前另跑全量 Flutter、JVM、Python 测试和 ARM64 Profile 构建。系统 VPN 授权、TUN 接管、真实换网与视觉效果须用独立测试设备确认。

## Dart 入口

- 继续导入 [action.dart](../lib/providers/action.dart)。[各动作](../lib/providers/actions/) 共享私有状态与一份生成代码。入口负责库指令，不要直接导入 part 文件。会话协调在 [setup](../lib/providers/actions/setup_action.dart)，系统操作在 [system](../lib/providers/actions/system_action.dart)，订阅在 [profiles](../lib/providers/actions/profiles_action.dart)，恢复在 [backup](../lib/providers/actions/backup_action.dart)。检查 [生命周期](../test/providers/action_lifecycle_test.dart)。
- [订阅管理](../lib/views/profiles/profile_management.dart)、[摘要](../lib/views/profiles/profile_summary.dart)、[排序](../lib/views/profiles/profile_reorder.dart) 和 [媒体检测](../lib/views/profiles/media_check.dart) 分开定位。修改覆写先看 [分组编辑](../lib/views/profiles/overwrite/custom/group_editor.dart) 或 [规则编辑](../lib/views/profiles/overwrite/custom/rule_editor.dart)。
- [仪表盘](../lib/views/dashboard/) 按 [会话面板](../lib/views/dashboard/widgets/hero_session_panel.dart)、[节点选择](../lib/views/dashboard/widgets/hero_node_sheet.dart)、[出口](../lib/views/dashboard/widgets/exit_tile.dart) 和 [模块显示](../lib/views/dashboard/module_readout_view.dart) 定位。共用 [列表行](../lib/widgets/list_row.dart)、[输入编辑](../lib/widgets/entry_editors.dart) 和 [配色](../lib/widgets/surge/surge_palette.dart) 优先读对应部件。
- [健康调度](../lib/providers/health_observation.dart) 的退避与批次规则在 [调度策略](../lib/providers/health_observation_policy.dart)。[诊断类型](../lib/services/diagnostics/diagnostic_types.dart) 与 [报告标签](../lib/services/diagnostics/report_labels.dart) 分开维护。
- [有效模式与端口](../lib/providers/effective_mode_port.dart) 和 [选择预览](../lib/providers/selection_preview.dart) 仍归 [state.dart](../lib/providers/state.dart) 管理。预览不写入持久状态。配置弹窗从 [入口](../lib/views/config/config_dialogs.dart) 跳到 [列表](../lib/views/config/config_list_dialog.dart)、[映射](../lib/views/config/config_map_dialog.dart) 或 [YAML](../lib/views/config/config_yaml_dialog.dart)。覆写中[新增代理](../lib/views/profiles/overwrite/custom/add_proxies.dart)独立于排序页。

## 原生和工具边界

- [Android 服务索引](../android/service/README.md) 按故障定位锁、会话与回执。[Go 索引](../core/README.md) 包含入口、补丁和样本执行顺序。
- [scripts](../scripts/) 维护仓库验证、构建及发布脚本。职责见[脚本索引](development.md#脚本与维护工具)。日常验证运行 `python3 -m unittest discover -s scripts -p 'test_*.py'` 与 `bash scripts/test_mihomo_core_relationship_contract.sh`。发布脚本及工作流可写远端，不作日常验证入口。
- [tool](../tool/) 存放应用维护工具、资源生成器和可选 ADB 伴生桥。桥接测试运行 `python3 -m unittest discover -s tool -p 'test_slclash_adb_mcp.py'`。
- [tools/perf](../tools/perf/README.md) 负责 Android 设备采集、样本、指标和对比。宿主运行 `python3 -m unittest tools/perf/tests/test_harness.py`。设备采集前核对包名与场景副作用。
- [build_tool](../plugins/setup/buildkit/build_tool/) 单独解析 Dart 依赖。进入该目录运行 `dart pub get --enforce-lockfile` 和 `dart test`。
