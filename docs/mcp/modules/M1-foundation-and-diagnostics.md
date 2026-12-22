# 模块工单 · M1：MCP 协议内核与运行体检排障底座

> **开工前必读**：[开发宪章](../CHARTER.md) · [运行架构](../../architecture.md) · [运行体检 V4](../../beta-diagnostics.md) · [AGENTS.md](../../../AGENTS.md)
> **工作分支**：从当前 `beta`（`703c35a8`）切出 `feat/mcp` 分支施工。
> **范围边界**：本模块**只建 MCP 协议层、只读排障/体检能力层、日志租约与 1 个 Android 原生只读透传口**。**不改任何 Flutter UI 页面，不实现 M2 的热操控/开关页，不实现 M3 的配置写入工具。** 完成后立即停步，**严禁偷跑 M2**。

---

## 1. 交付目标（5 项清晰任务）

### 任务 1：内核日志流引用计数租约 + 内存有界日志环
- 背景：当前 [core_manager.dart](../../../lib/manager/core_manager.dart#L57-L75) 直接开关 `CoreEventType.log` 与 `coreController.startLog()/stopLog()`，尚未像 `CoreEventType.request` 一样走引用计数租约。
- 修改 [event_lease.dart](../../../lib/core/event_lease.dart) 与 [core_manager.dart](../../../lib/manager/core_manager.dart)：
  - 为 `CoreEventType.log` 提供与 `request` 一致的引用计数租约能力（如在 `CoreEventTypeLease` 或新增轻薄 `CoreLogStreamLease` 中管理：首个 owner acquire 且内核就绪时触发 `startLog()`，最后一个 owner release 时触发 `stopLog()`，同时支持内核滞后就绪后的状态同步），确保日志页离开时不会掐断 MCP 日志采集，MCP 停止时也不会掐断日志页。
- 新建 `lib/services/agent/mcp_log_buffer.dart`（≤ 200 行）：
  - 监听 `CoreEventManager` 的 `onLogs`，维护有界环形缓冲（默认容量 **500** 条）。
  - 仅在 `start()` 时申请日志租约，在 `stop()` 时释放租约并停止采集（避免 MCP 关闭状态下平白消耗内核日志开销）。
  - 提供只读查询：`query({String? level, String? text, int limit = 100})`（支持最低日志级别筛选、大小写不敏感子串过滤、倒序/最新 N 条截取）。

### 任务 2：Android 原生 1 个只读透传口（暴露 `SmartPauseDiagnostics`）
- 仅新增 1 个**纯只读**方法，绝不改动 `VpnService` / `RemoteService` 的状态机或锁竞争逻辑：
  - [IRemoteInterface.aidl](../../../android/service/src/main/aidl/com/follow/clash/service/IRemoteInterface.aidl)：末尾新增 `String getSmartPauseDiagnostics();`
  - [RemoteService.kt](../../../android/service/src/main/java/com/follow/clash/service/RemoteService.kt)：实现 `getSmartPauseDiagnostics()`，返回轻量 JSON 字符串，包含：
    - `config`：`enabled`、`closeConnections`、`trustedNetworks`、`triggerApplications`
    - `manualOverride`：当前手动恢复压制布尔值
    - `latestNetwork`：`latestPhysicalNetwork` 安全摘要（`transport`、`networkId`、`generation`、`ipv4Addresses`、`isKnown`、`reason`）
    - `entries`：`SmartPauseDiagnostics.snapshot()` 的列表（每条含 `timestamp`、`sessionId`、`reason`、`runtimeState`、`previousDesiredState`、`desiredState`、`networkState`、`networkTransport`、`networkId`、`trusted`、`networkGeneration`、`screenInteractive`、`deviceIdle`、`action`）
  - 透传链路：[Service.kt](../../../android/app/src/main/kotlin/com/follow/clash/Service.kt) → [ServicePlugin.kt](../../../android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt)（`getSmartPauseDiagnostics`）→ [service.dart](../../../lib/plugins/service.dart)（`Future<Map<String, dynamic>?> getSmartPauseDiagnostics()`；若 `:remote` 未绑定或解析异常则返回 `null`，绝不抛未捕获异常）。

### 任务 3：精简 MCP Streamable HTTP 服务端（纯 `dart:io`）
- 新建 `lib/services/agent/mcp_protocol.dart` 与 `lib/services/agent/mcp_http_server.dart`（各自 ≤ 400 行）：
  - 配置模型 `McpServerConfig`：`host`（默认 `127.0.0.1`）、`port`（默认 **`17899`**）、`bearerToken`（默认 `''`，**允许为空**）。
  - HTTP 行为（对齐 MCP Streamable HTTP JSON 响应模式）：
    - 仅路由 `/mcp`（其余路径返回 `404`）；
    - `POST /mcp` 处理 JSON-RPC 2.0 请求，返回 `200 application/json`；通知类消息（无 `id`，如 `notifications/initialized`）返回 `202 Accepted`；`OPTIONS /mcp` 返回合理响应；不支持的方法（如 `GET` / `PUT`）返回 `405 Method Not Allowed`；
    - 鉴权：若 `bearerToken.isNotEmpty`，强制用常量时间比较校验 `Authorization: Bearer <token>`（不匹配返回 `401 Unauthorized`）；若为空则直接放行；
    - 防护：请求体硬上限 **256 KiB**（超限立即返回 `413 Payload Too Large`）；单次 Tool 调用默认超时 **20 秒**（超时返回标准 MCP tool error，不拖垮服务）；
    - 支持 `start()` / `stop()` 幂等与端口占用清晰报错，关闭时优雅释放 `HttpServer`。
  - 支持标准 MCP JSON-RPC 方法：
    - `initialize`（兼容协商 `2025-03-26` 与 `2024-11-05`，返回 `capabilities: { tools: {}, prompts: {} }` 与 `serverInfo: { name: 'slclash-mcp', version: ... }`）
    - `notifications/initialized`
    - `ping`
    - `tools/list`（含完整 `inputSchema` 与 MCP `annotations`：`readOnlyHint: true`、`destructiveHint: false`、`idempotentHint`、`openWorldHint`）
    - `tools/call`（返回标准 `content: [{ type: 'text', text: jsonEncode(...) }]` + `isError`）
    - `prompts/list` 与 `prompts/get`

### 任务 4：配置实用脱敏投影 + 运行体检 V4 结构化适配器
- 新建 `lib/services/agent/agent_redaction.dart`（≤ 300 行）：
  - `projectEffectiveConfig(EffectiveConfig config, {String section = 'overview', String? ruleQuery, int ruleLimit = 100, bool includeSecrets = false})`：
    - 支持 `section`：`overview`、`general`、`dns`、`sniffer`、`rules`、`proxy-groups`、`rule-providers`、`proxy-providers`、`proxies`、`all`。
    - 为关键字段输出 `EffectiveField` 溯源元数据（`value`、`configuredValue`、`source`、`constraint`），让 LLM 直接看出“某配置为何生效/受限”。
    - `rules` 支持按 `ruleQuery`（子串过滤）和 `ruleLimit` 截断，并返回 `totalRules` / `returnedRules` / `truncated`。
    - **默认脱敏（`includeSecrets == false`）**：
      - 复用 [authentication_mask.dart](../../../lib/views/config/authentication_mask.dart) 的 `maskedAccount` 脱敏 `authentication`；
      - 脱敏 `secret`、`external-controller` 密钥；
      - 脱敏 `proxies` 节点对象中的纯凭据键（`password`、`uuid`、`private-key`、`psk`、`token`、`auth-str`、`auth`、`obfs-password`、`short-id`、`public-key`、`username`），但**保留节点 `name`、`type`、`server`、`port`、传输/TLS 等排障关键字段**；
      - 脱敏 `proxy-providers` 与 `rule-providers` 的 `url`（保留 `scheme://host/path`，遮蔽 userinfo 与 query 中的凭据/token 参数，并脱敏 `header` 里的 `Authorization`/`Cookie`）。
    - 当 `includeSecrets == true` 时原样输出，并在返回体显式标记 `secretsIncluded: true`。
- 新建 `lib/services/agent/agent_diagnostics.dart`（≤ 350 行）：
  - `buildHealthCheckupPayload(...)`：封装 [BetaDiagnostics](../../../lib/services/diagnostics/beta_diagnostics.dart) + [DiagnosticReport](../../../lib/services/diagnostics/report.dart)，输出 LLM 友好的结构化 JSON：
    - `available`、`enabled`、`build`、`version`、`hours`（`24` 或 `168`）、`window`；
    - `coverage`：`lost`、`unconfirmed`、`remoteLastConfirmedMs`、`exitHistoryAvailable`、`hasSamples`；
    - `attentionCount`、`attentionSections`、`sections`（保留 `DiagnosticReport` 算好的分母成功率、耗时分档、内存峰值与任务明细）；
    - `interpretationRules`：精简提炼自 [beta-diagnostics.md](../../beta-diagnostics.md) 的核心防误诊口径（斜线后为确认分母、不同阶段与重试不可相加、无样本与未确认覆盖不可断定正常/异常、切网清理完成不等于已联网）。
    - **优雅降级**：当 `BetaDiagnostics.available == false`（如稳定版/debug 包）或 `enabled == false` 时，返回结构化 `status: 'unavailable' | 'disabled'` 与清晰说明，绝不抛异常。
  - `auditEffectiveConfig(EffectiveConfig config)`：输出静态配置体检告警列表（如 `isMinimalNoRules`、顶层 `ipv6=false` 压制 `dns.ipv6`、`external-controller` 非 loopback 被拦截、`mixed-port` 自动避让、是否强制追加了 `system://`、全局/单订阅覆写键统计）。

### 任务 5：6 个只读排障工具 + 2 个内建诊断 Prompt + 依赖注入门面
- 新建 `lib/services/agent/agent_data_source.dart`、`lib/services/agent/agent_tools_readonly.dart`、`lib/services/agent/agent_prompts.dart`、`lib/services/agent/agent_service.dart`（各自 ≤ 400 行）：
  - 定义纯抽象接口 `AgentDataSource`（让 100% 工具逻辑可在无 Android 环境下用 Fake 跑满单元测试），同时提供接入真实 SlClash 运行态的 `SlClashAgentDataSource` 适配实现。
  - 注册 **6 个只读工具**（全部 `readOnlyHint: true`, `destructiveHint: false`）：
    1. **`run_full_checkup`**（参数：`hours` 默认 `24`、`probeNetwork` 默认 `false`、`smartPauseLimit` 默认 `10`、`includeSecrets` 默认 `false`）
       - 一次并发聚合返回：
         - `session`：VPN 运行态、`SessionSnapshot`、`SettingsFence`（含 `vpn` 回执）、`SettingsApplyQueue` 相位/最近错误、`effectiveMode`；
         - `configAudit`：`auditEffectiveConfig` 静态体检结果 + 当前订阅标识（名称/ID/类型，不含订阅原始 URL token）；
         - `healthCheckup`：近 `hours` 小时的「运行体检 V4」摘要（仅保留 `coverage` + `attentionSections` + 状态，避免单次响应过胖）；
         - `smartPause`：`getSmartPauseDiagnostics()` 最新状态与最近 `smartPauseLimit` 条轨迹；
         - `runtime`：`dashboardInsights`（活跃连接数 TCP/UDP、核心内存 RSS、规则命中统计）+ 流量快照；
         - `networkProbe`：仅当 `probeNetwork == true` 时调用 `NetworkDiagnosticsSession` 返回三站延迟/路由链/出口归属地。
    2. **`get_health_checkup`**（参数：`hours`: `24 | 168` 默认 `24`、`zh`: bool 默认 `true`）— 返回完整结构化「运行体检 V4」报告 + `interpretationRules`。
    3. **`get_effective_config`**（参数：`section` 默认 `overview`、`ruleQuery`、`ruleLimit` 默认 `100`、`includeSecrets` 默认 `false`）。
    4. **`get_connections`**（参数：`query`、`rule`、`process`、`limit` 默认 `50`）— 返回完整域名/IP/端口/包名/规则/策略链/流量。
    5. **`get_logs`**（参数：`level`、`query`、`limit` 默认 `100`）— 读取 `McpLogBuffer`，附带 `bufferCapacity`、`bufferedCount`、`capturing` 状态。
    6. **`get_providers_and_resources`**（无必填参数）— 返回 `getExternalProviders()` 列表、脱敏后的 `rule-providers` 摘要，以及 [ResourceUpdatePlan](../../../lib/services/resources/resource_update_plan.dart) 的自动更新模式与各项 Geo（GEOIP/GEOSITE/MMDB/ASN）状态摘要（注意：只读检查，不得在只读工具里触发网络更新！如需读计划历史可为 `ResourceUpdatePlan` 增加纯只读 `inspectState()` 方法）。
  - 注册 **2 个内建 MCP Prompts**：
    1. **`slclash_diagnose_issue`**（参数：可选 `symptom`、可选 `target`）— 引导 AI 先跑 `run_full_checkup` 区分软件状态机问题与配置分流问题，再按需查 `get_connections` / `get_logs` / `get_effective_config` / `get_providers_and_resources`。
    2. **`slclash_review_health_report`**（参数：可选 `hours` 默认 `24`）— 引导 AI 调 `get_health_checkup` 并严格按 `beta-diagnostics.md` 口径解读，分别列出「用户配置建议」与「开发者 App Bug 线索」。

---

## 2. 禁止区（严禁触碰）

- ❌ 严禁修改 `core/` 与 `core/patches/mihomo/` 中的任何文件。
- ❌ 严禁修改 `lib/views/` 下任何 UI 页面（开关与设置页留给 M2）。
- ❌ 严禁修改 `VpnService.kt`、智能暂停策略计算、`SettingsCommit` / `SettingsApplyQueue` 核心事务逻辑。
- ❌ 严禁在 M1 实现任何写操作工具（启停 VPN、切节点、改覆写均留给 M2/M3）。
- ❌ 严禁在只读工具里触发任何网络更新或全量媒体检测。

---

## 3. 必过契约测试与验证命令

新增并跑通以下测试：
1. `test/services/agent/mcp_http_server_test.dart`：
   - `initialize` → `notifications/initialized` → `ping` → `tools/list` → `tools/call` → `prompts/list` → `prompts/get` 端到端 HTTP 闭环；
   - `bearerToken == ''` 时免密放行；`bearerToken == 'secret'` 时无/错 Token 返回 `401`、正确 Token 返回 `200`；
   - 请求体 > 256 KiB 返回 `413`；`GET /mcp` 返回 `405`；未知路径返回 `404`；未知工具与工具超时返回规范错误；
   - `start()` / `stop()` 幂等与端口关闭验证。
2. `test/services/agent/agent_readonly_tools_test.dart`：
   - 6 个只读工具 + 2 个 Prompt 完整覆盖（通过 Fake `AgentDataSource`）；
   - 默认脱敏验证（`authentication`、`secret`、节点凭据、Provider URL token 均被遮蔽，同时保留 `host`/`rules`/`dns`/`process`）；`includeSecrets: true` 显式放行并带标记；
   - `BetaDiagnostics` 不可用（stable/debug）与关闭状态下优雅降级不抛错；开启状态下正确输出 `attentionSections` 与 `interpretationRules`；
   - `run_full_checkup` 准确检出 `isMinimalNoRules` 与 `ipv6=false` 压制 `dns.ipv6`；
   - `McpLogBuffer` 500 条环形淘汰与筛选；`CoreEventTypeLease` 对 `CoreEventType.log` 的双 owner（日志页 + MCP）独立加锁/释放互不干扰。
3. Android JVM 单测（`android/service/src/test/...`）：
   - `SmartPauseDiagnostics` JSON 序列化快照字段完整、空缓冲与满 100 条边界正确。

### 交卷前必跑命令（全部绿色方可提交）
```powershell
git diff --stat core/
flutter analyze
flutter test test/services/agent/ test/services/diagnostics/
Set-Location -LiteralPath "android"; .\gradlew.bat :service:testDebugUnitTest
```
（其中 `git diff --stat core/` 必须为空。）

---

## 4. 交卷与停机规则

完成后提交到 `feat/mcp` 并 `git push`（如仅本地开发可提交后汇报 SHA），回复一份 **≤ 20 行** 的简洁交付摘要（含：提交 SHA、新增/修改文件及行数、每条验证命令实跑结果），然后**立即停步**，等待架构师 Neon 拉取真实 `git diff` 独立排雷，**不要开始 M2**。
