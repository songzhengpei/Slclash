# 按任务定位代码与测试

Dart 动作从 [action.dart](../lib/providers/action.dart) 导入，`actions/` 下的 part 共用私有状态与生成代码。运行约束查[架构](architecture.md)，命令查[检查](development.md#检查)。

## 会话、配置与服务

| 任务 | 入口与写入路径 | 定向测试或排查 |
| --- | --- | --- |
| VPN 启停、TUN | [SessionCommandHandler](../android/app/src/main/kotlin/com/follow/clash/SessionCommandHandler.kt) → [VpnController](../android/service/src/main/java/com/follow/clash/service/VpnController.kt) → [VpnService](../android/service/src/main/java/com/follow/clash/service/VpnService.kt) | [原生服务](../android/service/README.md) · [TUN 契约](android-tun-contract.md) |
| Tailscale 家庭网络 | [设置](../lib/views/config/tailscale.dart) · [状态与设备](../lib/views/config/tailscale_devices.dart) · [代理选择](../lib/views/config/tailscale_proxy_picker.dart) → [本机授权](../lib/services/home_network.dart) → [运行规则](../core/home_plan.go) → [出站生命周期](../core/home_session.go) | [配置](../test/services/home_network_test.dart) · [界面](../test/views/tailscale_test.dart) · [设备页](../test/views/tailscale_devices_test.dart) · `go -C core test -tags=with_gvisor,cmfa -run TestHome .` |
| 智能暂停、切网恢复 | [SmartPauseController](../android/service/src/main/java/com/follow/clash/service/SmartPauseController.kt) · [NetworkObserver](../android/service/src/main/java/com/follow/clash/service/NetworkObserver.kt) · [SmartPausePolicy](../android/service/src/main/java/com/follow/clash/service/SmartPausePolicy.kt) | [策略](../android/service/src/test/java/com/follow/clash/service/SmartPausePolicyTest.kt) · [应用状态](../test/providers/smart_auto_stop_test.dart) |
| 配置覆写、合成、嗅探 | [字段](../lib/services/mihomo_config/config_overrides.dart) → [合成](../lib/services/mihomo_config/config_pipeline.dart) · [订阅覆写页](../lib/views/profiles/overwrite/overwrite.dart) · [流量嗅探](../lib/views/config/sniffer_page.dart) | [归属](../test/mihomo/runtime_config_ownership_test.dart) · [三层叠加](../test/mihomo/stacked_overwrite_pipeline_test.dart) · [嗅探](../test/mihomo/sniffer_config_test.dart) · [Mihomo 样本](../test/fixtures/mihomo/e2e/README.md) |
| 设置生效、回滚 | [监听](../lib/providers/settings_apply.dart) → [队列](../lib/services/settings/settings_apply_queue.dart) → [SettingsCoordinator](../android/service/src/main/java/com/follow/clash/service/SettingsCoordinator.kt) | [队列](../test/settings/settings_apply_queue_test.dart) · [事务](../test/settings/settings_commit_test.dart) |
| 订阅源、备份恢复 | [源事务](../lib/services/profile_source_journal.dart) · [导出](../lib/services/unified_backup_export/source_snapshot.dart) · [恢复](../lib/services/backup/unified_backup_service.dart) | [中断恢复](../test/services/backup/profile_source_journal_test.dart) · [快照](../test/services/unified_backup_export/source_snapshot_test.dart) |
| 资源更新 | [调度器](../lib/services/resources/resource_update_scheduler.dart) | [调度](../test/services/resources/resource_scheduler_test.dart) |
| 运行体检 | [资格](../lib/services/diagnostics/beta_diagnostics.dart) → [原生账本](../android/common/src/main/java/com/follow/clash/common/DiagnosticStore.kt) | [资格测试](../test/services/diagnostics/beta_diagnostics_test.dart) · [报告解读](beta-diagnostics.md) |
| MCP 工具、权限、地址 | [注册](../lib/services/agent/agent_service.dart) · [协议](../lib/services/agent/mcp_protocol.dart) · [控制器](../lib/services/agent/mcp_controller.dart) | [协议与权限](../test/services/agent/mcp_http_server_test.dart) · [设置](../test/services/agent/mcp_settings_test.dart) · [开发约束](mcp.md#开发约束) |

## 页面与交互

| 任务 | 入口 | 定向测试或排查 |
| --- | --- | --- |
| 主题、底栏、弹层 | [色板](../lib/theme/static_theme.dart) · [导航](../lib/widgets/surge/surge_nav_base_motion.dart) · [弹层](../lib/widgets/sheet_surface.dart) | [主题](../test/theme/) · [导航动效](../test/widgets/surge_nav_timing_test.dart) · [弹层](../test/widgets/sheet_surface_golden_test.dart) |
| 仪表盘、主控卡、编辑 | [主控](../lib/views/dashboard/widgets/surge_dashboard_hero.dart) · [编辑器](../lib/views/dashboard/dashboard_modules_editor.dart) | [组件回归](dashboard.md#回归检查) |
| 扫光、流量、遮挡、离页 | [点阵](../lib/views/dashboard/widgets/hero_link_path.dart) · [曲线](../lib/views/dashboard/widgets/overview_traffic_chart.dart) · [采样](../lib/providers/actions/setup_action.dart) | [范围](../test/providers/dashboard_traffic_scope_test.dart) · [采样](../test/providers/dashboard_sampling_test.dart) |
| 代理、测速、节点 | [列表](../lib/views/proxies/list.dart) · [节点动作](../lib/providers/actions/proxies_action.dart) → [内核](../lib/core/controller.dart) | [布局](../test/views/proxies/list_layout_test.dart) · [节点卡](../test/views/proxies/proxy_density_card_test.dart) |
| 订阅管理、相对时间 | [管理](../lib/views/profiles/profile_management.dart) · [时间](../lib/views/profiles/profile_labels.dart) | [管理](../test/views/profiles/profile_management_test.dart) · [概览](../test/views/profiles/profile_overview_test.dart) |
| 流媒体、GPT、YouTube、健康 | [检测](../lib/views/profiles/media_check.dart) · [定时观测](../lib/providers/health_observation.dart) | [页面](../test/views/profiles/media_check_test.dart) · [并发](../test/services/providers/media_probe_budget_test.dart) · [调度](../test/providers/health_observation_test.dart) |
| 日志、跟随 | [日志页](../lib/views/logs.dart) | [首屏与筛选](../test/views/logs_test.dart) |

## 构建与工具

[Go 包装层](../core/README.md) · [Mihomo 补丁](../core/patches/mihomo/README.md) · [构建和维护脚本](development.md#脚本与维护工具) · [Android 性能采集](../tools/perf/README.md) · [界面规范](ui-guidelines.md)
