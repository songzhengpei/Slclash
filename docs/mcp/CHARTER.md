# SlClash MCP · 架构契约与开发宪章（CHARTER）

> 本文件是 `feat/mcp`（基于 `beta` `703c35a8`）的**最高约束**。所有参与施工的 Agent 在写第一行代码前必须完整阅读并严格遵守。

## 1. 目标（Goals）

为个人 Android 代理客户端 SlClash 接入 **标准 MCP（Model Context Protocol · Streamable HTTP）**，实现一套同时服务「用户日常排障与操控」和「开发者 App 根因定位」的可控能力面：

1. **普通用户零门槛直连**：手机端显式开启开关后，在 Codex / Antigravity / Claude / Cursor 等桌面客户端直接配置 `http://<ip>:<port>/mcp` 即可连接，无需命令行或第三方桥接软件。
2. **三层诊断金字塔（融合「运行体检 V4」）**：
   - **纵向病历**：结构化接入 [BetaDiagnostics](../../lib/services/diagnostics/beta_diagnostics.dart) / [DiagnosticReport](../../lib/services/diagnostics/report.dart)，并把 [beta-diagnostics.md](../beta-diagnostics.md) 的口径防误诊规则内建进 MCP。
   - **横向现场**：聚合 `EffectiveConfig`（字段来源与限制）、`VpnReceipt`、`SettingsFence`、`SettingsApplyQueue`、`SmartPauseDiagnostics` 决策轨迹与 `NetworkDiagnosticsSession`。
   - **微观内核**：实时活跃连接、内存有界 Mihomo 日志环、Provider 与 Geo 资源更新/退避状态（M4 补齐开发者可选 ADB `logcat`/`dumpsys`）。
3. **顺手操控零弹窗，持久化修改必经事务**：运行态操作（启停代理、切模式、测速优选切节点、杀连接、清 DNS）直接执行；配置覆写必须经 `ConfigPipeline` + `validateConfigWithData` + `diffYaml` 预检，并经 `SettingsApplyQueue` 事务提交与失败自动回滚。
4. **单人长期可维护**：复用 Tools v2 现有底座，**0 新增 Mihomo 补丁、0 Go 内核改动**。

## 2. 明确不做什么（Non-Goals）

- ❌ **0 新增 Mihomo 补丁**：严禁修改或新增 `core/patches/mihomo/` 中任何 `.patch` 文件（锁定现有 10/10）。
- ❌ **0 Go 代码改动**：严禁改动 `core/` 目录（现有 `CoreController` 接口已满足全部需求）。
- ❌ **不碰原生 VPN 状态机**：严禁改动 `VpnService` / `RemoteService` 的启停、恢复、智能暂停策略或 `SettingsCommit` 事务语义。原生层全项目只允许增加 1 个只读透传接口（读取已有 `SmartPauseDiagnostics.snapshot()`）。
- ❌ **不绕过单写者通道**：严禁通过 Mihomo `external-controller` 或直接改写订阅原文 YAML 来修改配置。所有持久化修改只能写入 `ConfigOverrides` 并走 `SettingsApplyQueue`。
- ❌ **v1 不做 SSE 长连接推送**：严格采用 MCP Streamable HTTP 规范的 **JSON 响应模式（`POST /mcp`）**，用 `dart:io` `HttpServer` 实现，零重型第三方服务框架。
- ❌ **不自动群扫媒体检测**：严守 `AGENTS.md` 约束，禁止打开 MCP 或体检时自动触发 GPT / YouTube 全量检测；仅在显式调用时对少量指定节点探测。
- ❌ **不跨里程碑偷跑**：每次严格只做当前签发的 1 个模块工单，验证后停步等待主审 `git diff` 排雷与真机验收。

## 3. 安全、监听与脱敏策略（Owner 已拍板）

| 维度 | 契约约定 |
| :--- | :--- |
| 默认开关 | **默认关闭**（`enabled = false`），仅在用户显式开启时启动 `HttpServer` |
| 默认端口 | **`17899`**（避让 Mihomo `7890–7899`、`9090` 与 `helperPort = 47890`），支持用户修改（`1024–65535`） |
| 监听地址 | 默认仅本机 `127.0.0.1`（可配合 `adb forward`）；提供显式二级开关「允许局域网访问」（开启后绑定 `0.0.0.0`） |
| Bearer Token | **允许为空**（Owner 拍板）。Token 非空时强制常量时间校验 `Authorization: Bearer <token>`，失败返回 `401`；Token 为空时允许免密访问（M2 界面在「局域网 + 空 Token」时给温和提示，不阻断） |
| HTTP 基础防护 | 仅接受 `/mcp` 路径；请求体上限 **256 KiB**（超限 `413`）；单次 Tool 调用有界超时；严格 JSON-RPC 2.0 校验 |
| 排障脱敏策略 | **解决问题优先**：活跃连接（域名/IP/包名/规则/链）、实时日志、规则、DNS、Sniffer、智能暂停轨迹、体检报告默认**完整可见**。<br>仅对纯密钥字段（`authentication` 密码、`secret`、节点 `password`/`uuid`/`private-key`/`psk`/`token`/`obfs-password`、Provider URL 凭据与 token 参数）默认脱敏；提供显式 `includeSecrets: true` 参数供排障按需放开 |
| 工具分级标注 | 严格输出 MCP `annotations`（`readOnlyHint`、`destructiveHint`、`idempotentHint`、`openWorldHint`）；配置写入标注 `destructiveHint: true` |

## 4. 量化硬红线

1. `core/patches/mihomo/` 与 `core/` 改动文件数 = **0**。
2. 新增 Dart 文件（`lib/services/agent/` 及 M2 设置页）单文件 **≤ 500 行**。
3. 严禁修改订阅原文文件（所有配置修改只进 `ConfigOverrides`）。
4. `flutter analyze` **0 错误、0 告警**；既有测试 + 新增单测全部通过。
5. **真机验收里程碑必打 APK**：凡工单标明需要 Owner 真机验收的里程碑，Codex 交卷前**必须**打出 arm64 Profile APK（`flutter build apk --profile --target-platform android-arm64`，独立包名 `com.slclash.app.profile` 不覆盖日常版且自带「运行体检 V4」），并在交付摘要里直接回报 APK 路径（或已接 ADB 时按需安装）。

## 5. 四里程碑路线图（M1–M4）

| 里程碑 | 范围 | 独立交付价值 |
| :--- | :--- | :--- |
| **M1（当前）** | MCP Streamable HTTP 协议内核 + 日志租约环 + `SmartPauseDiagnostics` 原生只读透传 + 6 个只读/体检工具 + 2 个排障 Prompt | 协议、脱敏、体检融合 100% 单元测试闭环（0 UI、0 Go） |
| **M2** | 工具页「AI / MCP 服务」设置页（开关/LAN/端口/Token/一键复制配置）+ 4 个节点优选与无弹窗热操控工具 + 选线 Prompt | **首个真机完整可用闭环**：电脑 Codex/Antigravity 无线直连真机排障与切节点 |
| **M3** | `trace_target` 定向一条龙追踪 + `preview_config_override` / `apply_config_override`（Diff 预检 + `SettingsApplyQueue` 提交回滚） | 完整「诊断 → 提案 Diff → 事务生效/自动回滚」闭环 |
| **M4** | 仓库 `tool/` 下可选桌面 ADB 伴生桥（`adb forward` + `logcat`/`Phase4Mark`/`dumpsys`）+ 文档同步 + 全量三端回归 | 开发者满血排障 + 文档与发布就绪 |
