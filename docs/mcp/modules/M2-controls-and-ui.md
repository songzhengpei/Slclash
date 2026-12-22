# 模块工单 · M2：手机端 MCP 设置页、节点优选与无弹窗热操控

> **开工前必读**：[开发宪章](../CHARTER.md) · [M1 工单](M1-foundation-and-diagnostics.md) · [AGENTS.md](../../../AGENTS.md)
> **工作分支**：继续在 `feat/mcp`（基于 M1 提交 `78a9b4c9`）施工。
> **里程碑目标**：完成 **首个真机完整可用闭环**——用户可在手机「工具 → AI / MCP 服务」一键开启服务、复制标准配置粘贴到 Codex / Antigravity / Claude 无线直连真机，执行全部只读体检 + 顺手操控（启停代理、切模式、测速优选最低延迟节点、单点媒体检测）。
> **范围边界**：本模块**不做 M3 的 `trace_target` 与配置覆写写入工具，不做 M4 的桌面 ADB 脚本**；完成后立即停步等待审查与真机验收。

---

## 0. M1 主审排雷微修（顺手在本轮开头修完，共 3 处）

1. **`lib/services/agent/agent_redaction.dart`**：
   - 将 `'external-controller'` 与 `'external-controller-tls'` 从 `_credentials` 中移出（它们只是监听地址如 `127.0.0.1:9090`，不是密钥；当前把空字符串 `""` 脱敏成 `"******"` 会误导 LLM）。
   - 对 `_credentials` 命中项增加空值保护：若原值为空字符串 `""`，保持 `""`（不要把“未配置 `secret`”误报成 `"******"`）。
2. **`lib/services/agent/agent_service.dart`**：
   - 将 `logs.start()` / `logs.stop()` 与 `_server.start()` / `_server.stop()` 纳入同一条串行队列（避免并发调用 `start()` / `stop()` 时留下悬空日志租约）。
3. **`lib/services/agent/agent_tools_readonly.dart`**：
   - `get_providers_and_resources` 遍历 `rule-providers` 时增加 `if (p.value is Map)` 防护，避免单个畸形条目影响其余规则集摘要。

---

## 1. M2 交付目标（4 项清晰任务）

### 任务 1：设备本地 MCP 持久化配置与生命周期托管
- 新建 `lib/services/agent/mcp_settings.dart` 与 `lib/services/agent/mcp_controller.dart`（各自 ≤ 300 行）：
  - **存储位置**：使用设备本地 [preferences](../../../lib/common/preferences.dart)（类似 `ResourceUpdatePlan`，**不写入 `Config` Freezed 模型，不进统一备份导出**，避免备份恢复到新设备后静默开启局域网端口或外泄本机 Token）。
  - 字段：`enabled`（默认 `false`）、`allowLan`（默认 `false`，关闭绑定 `127.0.0.1`，开启绑定 `0.0.0.0`）、`port`（默认 `17899`，校验 `1024–65535`）、`bearerToken`（默认 `''`，**允许为空**）。
  - 提供 Riverpod 状态管理（`mcpControllerProvider`）：
    - 暴露当前配置、运行状态（`stopped` / `starting` / `running` / `error`）、最近绑定错误信息、活跃监听地址与本机局域网 IP 列表（复用已有 `service?.getLocalIpAddresses()` 或 `NetworkInterface` 兜底）；
    - 修改 `allowLan` / `port` / `bearerToken` 且当前处于运行中时，自动平滑重启 `AgentService` 生效；端口冲突时记录清晰错误且不导致 App 崩溃；
    - 暴露 `copyableClientConfig({String? hostOverride})` 生成标准 Streamable HTTP MCP JSON 配置片段（含 `url: http://<host>:<port>/mcp`，当 `bearerToken` 非空时自动附带 `headers: { "Authorization": "Bearer <token>" }`，为空时不附带无意义空 header）。
  - 在应用初始化与销毁路径（如 `lib/application.dart` 或现有根级 Provider 生命周期）安全挂载：仅当本地持久化 `enabled == true` 时在启动后自动拉起 `AgentService`；启动失败只记录错误状态不阻塞 App 启动。

### 任务 2：4 个无弹窗热操控工具 + 1 个选线 Prompt
- 扩展 [mcp_protocol.dart](../../../lib/services/agent/mcp_protocol.dart)：
  - 让 `McpTool` 支持配置 `readOnly`、`destructive`、`idempotent`、`openWorld` 四个标准 MCP `annotations` 字段（保留原只读默认值不变），并支持 `array`（元素为 `string`）与 `required` 参数校验。
- 新建 `lib/services/agent/agent_tools_runtime.dart`（≤ 450 行）并扩展 `AgentDataSource` / `SlClashAgentDataSource`：
  1. **`get_proxies`**（`readOnlyHint: true`, `destructiveHint: false`）
     - 参数：`group`（可选，按策略组名精确/子串筛选）、`includeLeaves`（默认 `true`）、`query`（可选节点名过滤）、`limit`（默认 `100`）。
     - 严格使用 `coreController.getProxiesData()` + `coreController.getRuntimeLeafProxies()`（包含 Provider 下载节点），返回策略组列表（`name`、`type`、`now`、`allCount`、`members`）、叶子节点列表（`name`、`type`、当前已测 `delay`、已有缓存的媒体检测状态——只读 [MediaCheckCacheStore](../../../lib/common/media_check_store.dart) 缓存，**绝不自动发起任何媒体检测**）。
  2. **`control_runtime`**（`readOnlyHint: false`, `destructiveHint: false`, `openWorldHint: false`）
     - 参数：`action`（必填枚举：`start_vpn`、`stop_vpn`、`smart_pause`、`smart_resume`、`set_mode`、`set_log_level`、`close_connection`、`close_all_connections`、`reset_connections`）、`mode`（`rule`/`global`/`direct`）、`logLevel`（`silent`/`error`/`warning`/`info`/`debug`）、`connectionId`（字符串）。
     - 实现必须复用 SlClash 既有单一真相路径：
       - `start_vpn` / `stop_vpn` → `setupActionProvider.notifier.updateStatus(true / false)` 并返回最新 `sessionSnapshot`；
       - `smart_pause` / `smart_resume` → 复用原生 `service.smartStop()` / `service.smartResume()` 并同步状态；
       - `set_mode` → `setupActionProvider.notifier.changeMode(mode)`（与仪表盘一致，自动清当前订阅冲突的 mode 覆写）；
       - `set_log_level` → 通过 `ConfigOverrides` 写入全局 `log-level` 进入 `SettingsApplyQueue` 热提交（不绕过队列直写内核）；
       - `close_connection` / `close_all_connections` / `reset_connections` → `coreController` 对应方法。
  3. **`select_or_benchmark_proxy`**（`readOnlyHint: false`, `destructiveHint: false`, `openWorldHint: true`）
     - 参数：`group`（可选策略组名）、`proxy`（可选直接切换的目标节点名）、`proxies`（可选显式节点名数组，最多 **30** 个）、`benchmark`（默认 `false`）、`autoSelectBest`（默认 `false`，为 `true` 时需提供 `group` 并隐含执行测速）、`testUrl`（可选，缺省使用当前配置/默认 `defaultTestUrl`）。
     - 行为：
       - 若指定 `group` + `proxy` 且 `benchmark == false`：直接经既有选组提交流程（复用 `proxiesActionProvider` / `selection_commit` 持久化路径）切换并回报确认结果；
       - 若 `benchmark == true` 或 `autoSelectBest == true`：以**有界并发（≤ 6）**、最多 **30** 个候选节点执行 `coreController.getDelay(url, name)`，按延迟升序返回全部测速结果（区分成功延迟与超时 `-1`）；若 `autoSelectBest == true` 且存在可用节点，自动将 `group` 切换到延迟最低节点并回报切换前后对比。
  4. **`probe_media_node`**（`readOnlyHint: false`, `destructiveHint: false`, `openWorldHint: true`）
     - 参数：`proxies`（必填字符串数组，**1–5 个**节点名，超 5 个直接参数拒绝）、`kind`（必填枚举：`health`、`gpt`、`youtube`）。
     - 严格遵守 `AGENTS.md` 约束：三种检测相互独立，仅对显式传入的 1–5 个节点调用 `coreController.mediaCheck(...)` 并返回解析后的结构化结果，绝不自动扫描全部节点。
- 在 [agent_prompts.dart](../../../lib/services/agent/agent_prompts.dart) 新增第 3 个内建 Prompt：
  - **`slclash_pick_best_node`**（参数：可选 `group`、可选 `requirement` 如“最低延迟 / ChatGPT / YouTube”）— 引导 AI 先调 `get_proxies` 看策略组与缓存，按需用 `select_or_benchmark_proxy` 或针对少量候选调 `probe_media_node`，确认后切过去并汇报结果。
- 将 4 个新工具与新 Prompt 注册进 [agent_service.dart](../../../lib/services/agent/agent_service.dart)（合计 10 个工具 + 3 个 Prompt）。

### 任务 3：手机端极简「AI / MCP 服务」设置页
- 新建 `lib/views/mcp_settings.dart`（≤ 400 行），严格沿用现有 `CommonScaffold`、`SurgeSection`、`SurgeListTile`、`SurgeTheme`、`SurgeTypography` 控件与视觉语言（不造新控件、遵守 `AGENTS.md` 与界面规范）：
  1. **服务状态与主开关**：行内 `Switch` 开关「启用 MCP 服务」（默认关闭），副标题实时显示运行状态（`运行中 · 127.0.0.1:17899` / `运行中 · 局域网 :17899` / `未开启` / 具体端口错误）。
  2. **连接配置**：
     - 行内 `Switch`「允许局域网访问」（默认关闭，开启后显示手机局域网 IP 列表；若局域网已开且 Token 为空，底部 footer 给一句简洁温和提示“当前局域网免密访问，仅建议在可信 Wi-Fi 下使用”，不阻断）；
     - 监听端口编辑弹窗（`1024–65535`，默认 `17899`）；
     - 访问密钥（Bearer Token）编辑弹窗（支持留空免密、支持一键生成随机密钥、支持一键清空；列表摘要中对非空密钥做掩码展示）。
  3. **快速接入桌面端**：
     - 显示当前推荐连接地址（`http://<lanIp或127.0.0.1>:<port>/mcp`），支持一键复制 URL；
     - 提供「复制 MCP 配置 JSON」操作（复制到剪贴板并弹轻提示，可直接粘进 Codex / Antigravity / Claude / Cursor）；
     - 简洁展示已注册能力概览（10 个工具 / 3 个诊断模板 + 实时日志缓冲计数）。
- 在 [tools_icons.dart](../../../lib/views/tools_icons.dart) 与 [tools.dart](../../../lib/views/tools.dart) 的「应用与维护」分组挂入 `AI / MCP 服务` 入口（对所有用户可见，支持按 `mcp` / `ai` / `agent` / `codex` / `claude` 搜索）。

### 任务 4：补齐完整单测与回归验证
- 新增 `test/services/agent/agent_runtime_tools_test.dart`：
  - 覆盖 `get_proxies`（含 Provider 叶子节点、过滤、只读缓存不触发探测）、`control_runtime`（全部 9 种 action 与非法参数拒绝）、`select_or_benchmark_proxy`（直切、有界测速排序、自动选最低延迟、超 30 节点上限拒绝）、`probe_media_node`（1–5 个上限、三种模式独立不联动）、`slclash_pick_best_node` Prompt；
  - 覆盖 M1 排雷微修：`external-controller` 不再被误脱敏、空 `secret: ""` 保持 `""`、`AgentService` 并发 `start`/`stop` 不泄漏日志租约。
- 新增 `test/services/agent/mcp_settings_test.dart`：
  - 覆盖配置读写默认值、端口范围校验、空 Token 与非空 Token 的客户端 JSON 生成、平滑重启与端口冲突错误回馈。

---

## 2. 禁止区（严禁触碰）

- ❌ 严禁修改 `core/`、`core/patches/mihomo/`、`android/` 任何文件（M2 为纯 Dart/Flutter 里程碑）。
- ❌ 严禁修改 `lib/models/config.dart` 或运行 `build_runner`（MCP 设置走设备本地 `preferences`，不污染统一备份）。
- ❌ 严禁提前实现 M3（`trace_target`、`preview_config_override`、`apply_config_override`）或 M4（`tool/` 桌面脚本）。
- ❌ 严禁新增 `lib/views/mcp_settings.dart` 单文件超过 500 行，禁止使用术语黑名单词汇。

---

## 3. 交卷前必跑命令（全部绿色方可提交）

```powershell
git diff --stat 703c35a8..HEAD -- core/
flutter analyze
flutter test test/services/agent/ test/services/diagnostics/
```
（并建议顺手打一个 arm64 Debug/Profile APK 或确认 `flutter build apk --debug --target-platform android-arm64` 可编过，方便 Owner 真机验收。）

---

## 4. 交卷与停机规则

完成后提交到 `feat/mcp` 并 `git push`，回复一份 **≤ 20 行** 的简洁交付摘要（含：提交 SHA、新增/修改文件及行数、验证结果），然后**立即停步**，等待主审 Neon 拉取真实 `git diff` 独立排雷并给 Owner 出 2–3 分钟真机验收清单，**不要开始 M3**。
