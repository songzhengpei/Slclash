# SlClash 协作约定

日常开发用 `beta`，正式发布以 `main` 提交为准。只维护 Android `arm64-v8a`，保留 Android VPN 的 `systemProxy`。桌面端、托盘、热键、桌面系统代理、Rust IPC 和其他 ABI 不在范围内。

## 按任务阅读

- 已知入口就直接看源码和测试。需要定位时用 `rg -n '关键词' docs/repo-map.md` 查[任务地图](docs/repo-map.md)对应行。Flutter 在 `lib/`，原生 VPN 在 `android/`，Go 包装层在 `core/`。
- 修改运行行为查[运行架构](docs/architecture.md)相关小节。改界面读[界面规范](docs/ui-guidelines.md)的共用规则和目标组件，保留用户最近实机确认的区域。统计口径查[仪表盘](docs/dashboard.md)。其他专题按[文档索引](docs/README.md)选读。
- 默认跳过生成文件、`lib/l10n/`、第三方依赖、`core/Clash.Meta`、`.dev-tools/` 和 `docs/_scratch/`，涉及对应任务时再查。以现行代码、测试和工作流为准。每项约束只在所属专题维护，索引只指路。

## 行为边界

- Android 原生服务确认 VPN 会话。智能暂停依据可信 IP/CIDR 或启用的前台应用条件，保留显式停止与手动恢复保护。
- 配置合成保留 Mihomo 语义和字段所有权。叶子节点优先读 `coreController.getRuntimeLeafProxies()`，包含 Provider 下载的节点。
- GPT、YouTube、健康检测独立。进页和切项不启动手动检测。保留有界并发、分项缓存、慢节点冷却和独立定时观测。
- 稳定性修复与架构演进坚持单一事实来源、减法优先与体验不退化，禁止用叠锁、叠围栏、冗余重试或防御性代码掩盖根因，详见[演进与修复原则](docs/architecture.md#演进与修复原则)。

## 验证与提交

- 按[开发与发布](docs/development.md)准备环境和检查。Windows 路径含空格时加引号或用 `Set-Location -LiteralPath`。保留 `.dev-tools/` 缓存。构建依赖 `plugins/setup/`、`plugins/wifi_ssid/` 和 Mihomo 子模块。
- 行为变化补对应测试。Freezed、Riverpod、Drift 只改生成源，按[检查顺序](docs/development.md#检查)重新生成并分析。Flutter 不引入错误或警告。
- Mihomo 升级时核对子模块、Go 依赖和补丁版本。按清单校验补丁名称、哈希和顺序。先验证官方原版，优先用公开接口，只为可复现缺陷或 Android 必需能力保留最小补丁。上游覆盖后按[升级流程](docs/mihomo-upgrade.md)缩减或移除，同步更新清单和测试。构建可能应用补丁，先核对本地差异，保留已有修改。
- 提交前运行 `python -B scripts/check_repo_health.py`（Python 3）。超过 500 行按职责复查，保留公开接口和事务完整性。只暂存任务文件。实机原图、性能采集、凭据和本机 SDK 路径留在本地。
