# AGENTS.md

先读[任务与测试地图](docs/repo-map.md)，按业务域定位入口、状态归属与测试。默认检索跳过 `generated/`、`lib/l10n/`、`docs/_scratch/`。涉及生成或翻译时再按需展开。

## 范围

- SlClash 是供个人使用的 Android 代理客户端，只维护 `arm64-v8a`。桌面平台、系统托盘、桌面热键、桌面系统代理、Rust IPC 和其他 ABI 均不在范围内。保留 Android VPN 的 `systemProxy` 设置与行为。
- 日常开发在 `beta`。正式发布以 `main` 上的提交为准。
- Flutter 在 `lib/`，原生 VPN 在 `android/`，Go 包装层在 `core/`。构建依赖 `plugins/setup/`、`plugins/wifi_ssid/` 和 `core/Clash.Meta` 子模块。
- 以当前代码、测试和工作流为准。文档只维护现行约束和操作方法。
- 推进 Android 界面焕新时先读[界面交付与评审](docs/ui-renewal.md)。主审、施工和独立设计评审各自负责不同环节。以用户最近的实机取舍为准，保留已确认的参照区域。

## 验证

- 仅提交任务涉及的文件。实机原图、性能采集和本机 SDK 路径保留在本地。公开预览使用[虚构数据](docs/ui-renewal.md#readme-预览图)。
- 提交前运行 `python3 scripts/check_repo_health.py`。10 个 Mihomo 补丁的名称、内容和顺序固定。行数超过 500 时按职责复查，禁止为降低行数破坏公开接口或拆散同一事务。
- 环境、构建、检查和发布见 [开发与发布](docs/development.md)。Windows 路径含空格，使用引号或 `Set-Location -LiteralPath`。保留 `.dev-tools/` 缓存。
- 修改 Freezed、Riverpod 或 Drift 的生成源文件后，依次运行 `flutter pub get`、`dart run build_runner build --delete-conflicting-outputs`、`flutter analyze`。直接修改源文件，生成文件由工具更新。
- 行为变化更新对应测试。Flutter 检查不得引入新的错误或警告。Go 依赖变化在 `core/` 运行 `go mod tidy`。
- 升级 Mihomo 时确认子模块提交、Go 依赖和本地补丁适配同一个版本。构建可让子模块显示流量统计补丁，先核对内容再处理本地改动。

## 行为约束

- 代理节点使用运行时数据。需要叶子节点时优先用 `coreController.getRuntimeLeafProxies()`，包含 Provider 下载的节点。
- GPT、YouTube 和健康检测相互独立。打开媒体检测页和切换项目不触发手动检测。定时健康观测独立调度。健康检测保留有界并发、结果缓存和慢节点冷却。
- VPN 会话状态由 Android 原生服务确认。智能暂停依据可信 IP/CIDR 或启用的前台应用条件，保留显式停止与手动恢复的语义。
- 配置合成保留 Mihomo 配置语义，按 SlClash 的字段所有权应用设置。详见 [运行架构](docs/architecture.md)。
