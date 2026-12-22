# 模块工单 · M3：定向单目标追踪与安全配置覆写闭环

> **开工前必读**：[开发宪章](../CHARTER.md) · [M2 工单](M2-controls-and-ui.md) · [运行架构](../../architecture.md) · [AGENTS.md](../../../AGENTS.md)
> **工作分支**：继续在 `feat/mcp`（基于 M2 提交 `006df748`）施工。
> **里程碑目标**：补齐「定向排障（`trace_target`）→ 最小覆写预检 Diff（`preview_config_override`）→ 经 `SettingsApplyQueue` 事务提交与自动回滚/一键撤销（`apply_config_override`）」完整写闭环，**全能力达 13 个工具 + 4 个诊断模板**，并产出 arm64 Profile APK 供 Owner 真机验收。
> **范围边界**：本模块**不做 M4 的桌面 ADB 伴生脚本与正式文档收口**；完成后立即停步等待主审排雷与真机验收。

---

## 0. M2 排雷微修（顺手在本轮开头修 1 处）

1. **`lib/services/agent/agent_runtime_source.dart`（`selectProxy`）**：
   - 在 `updateSelectedMapEntryForProfile(identity.profileId, group, proxy)` 之后、`await finished.future.timeout(...)` 之前增加早退检查：若 `container.read(selectionPreviewProvider)[group] != proxy`（例如恰好并发切了订阅），直接释放监听并返回 `null`，避免无意义空等 14 秒超时。

---

## 1. M3 交付目标（4 项清晰任务）

### 任务 1：定向单目标一条龙追踪工具（`trace_target`）
- 新建 `lib/services/agent/agent_tools_trace.dart`（≤ 350 行）并扩展 `AgentDataSource` / `SlClashAgentDataSource`：
  - 工具名：**`trace_target`**（`readOnlyHint: true`, `destructiveHint: false`, `idempotentHint: true`, `openWorldHint: true`）
  - 参数：
    - `target`（必填非空字符串：域名、URL、IP 或 Android 包名，如 `claude.ai`、`https://api.openai.com`、`1.1.1.1`、`com.openai.chatgpt`）；
    - `activeProbe`（布尔，默认 `false`：显式允许时才发起单次轻量网络探测并实时抓路由链）；
    - `logLimit`（整数，默认 `20`，`minimum: 0`）；
    - `connectionLimit`（整数，默认 `20`，`minimum: 0`）。
  - 返回结构化聚合证据：
    1. **目标解析**：识别 `raw`、`host`（若为 URL 提取主机）、`kind`（`domain` / `ip` / `package` / `url`）；
    2. **配置静态命中分析**（基于当前 `EffectiveConfig`，零副作用）：
       - 按顺序匹配当前 `rules`（支持 `DOMAIN`、`DOMAIN-SUFFIX`、`DOMAIN-KEYWORD`、`PROCESS-NAME`、`IP-CIDR`/`IP-CIDR6` 语义匹配与关键词回退），返回命中的规则及顺序号，并附带最后兜底的 `MATCH,...` 规则；
       - 匹配 `dns.nameserver-policy`、`dns.fake-ip-filter`、`hosts`、`sniffer.force-domain` / `sniffer.skip-domain` 中与目标相关的条目；
    3. **活跃连接过滤**：从 `connections()` 筛选命中 `host` / `destinationIP` / `remoteDestination` / `process` / `processPath` / `rulePayload` 的连接（截断至 `connectionLimit`）；
    4. **相关实时日志**：从 `McpLogBuffer` 检索包含 `host` / `target` 的最新日志（截断至 `logLimit`）；
    5. **可选主动探测（仅 `activeProbe == true`）**：
       - **安全守卫**：仅允许公网域名、公网 IP 或不带 userinfo 的 `http`/`https` URL；直接拒绝回环（`127.0.0.0/8`、`::1`）、私有网段（`10/8`、`172.16/12`、`192.168/16`、`fc00::/7`）、链路本地（`169.254/16`、`fe80::/10`）与无效目标，防止 SSRF；
       - 复用 `CoreEventTypeLease.acquire(CoreEventType.request, ...)`（参考 [network_diagnostics_capture.dart](../../../lib/common/network_diagnostics_capture.dart)）捕获本次请求命中的 `TrackerInfo`，经 `diagnosticsHttpGet`（VPN 运行中走已确认 `mixedPort`，否则直连，3 秒超时）发起单次轻量请求，返回 `viaProxy`、`statusCode`、`headerMs`、捕获到的 `rule` / `rulePayload` / `chains` / `destinationIP` 或清晰失败原因。

### 任务 2：安全配置覆写闭环（`preview_config_override` + `apply_config_override`）
- 扩展 [mcp_protocol.dart](../../../lib/services/agent/mcp_protocol.dart)：
  - 支持 `'object'` 类型参数校验（用于 `setFields`，校验为 `Map<String, dynamic>` 且限制键数量上限如 ≤ 50、嵌套深度上限如 ≤ 6，拒绝畸形大对象）。
- 新建 `lib/services/agent/agent_override_source.dart` 与 `lib/services/agent/agent_tools_override.dart`（各自 ≤ 450 行）：
  - **强不变式（必须全部守住）**：
    1. **绝不改写订阅原文 YAML**——所有变更只写入 `ConfigOverrides`（`global` 仅白名单键，`profile` 按 `profileScopeKey(profileId, owner)` 隔离）。
    2. **禁止经 MCP 修改 `authentication` / `secret`**：无论 `setFields` 还是 `yamlPatch` 尝试改写 `authentication` 或 `secret` 时直接拒绝并提示在「端口与局域网」或客户端本地管理，避免破坏密码占位符或误写凭据。
    3. **内存提案缓存**：最多保留 16 个活跃提案，单个提案 TTL **5 分钟**，且在 `AgentService.stop()`（`_generation` 递增）时自动失效；提案为一次性消费（apply 后即销毁）。
    4. **乐观并发校验**：`apply_config_override` 执行前必须核对当前 `profileId`、`scopeKey` 与当前 `configOverrides` 仍等于提案创建时的快照；若期间用户在手机上改了设置或切了订阅，直接拒绝（`stale_proposal`）而不静默覆盖。
  - 工具 1：**`preview_config_override`**（`readOnlyHint: true`, `destructiveHint: false`, `idempotentHint: true`）
    - 参数：
      - `scope`：枚举 `['profile', 'global']`，默认 `'profile'`；
      - `setFields`：可选 `object`（如 `{"dns.ipv6": false, "sniffer.enable": true, "rules": [...]}`）；
      - `clearFields`：可选字符串数组（最多 50 项）；
      - `yamlPatch`：可选字符串（仅 `scope == 'profile'` 允许；传 `""` 清空 `yamlPatch`；不传则保留现有 `yamlPatch`）；
      - `resetScope`：布尔，默认 `false`（为 `true` 时先清空该 `scope` 的已有覆写再应用本次改动，也可单独用于一键重置该作用域）；
      - `includeSecrets`：布尔，默认 `false`（控制返回 Diff 文本是否脱敏）。
    - 试算流程（完全复用 Tools v2 管线，零副作用）：
      1. 读取当前订阅、`scopeKey`、`beforeOverrides` 与当前 `EffectiveConfig`；
      2. 在内存中用 `ConfigOverrides` 纯方法构造 `candidateOverrides`（在 `profile` 作用域修改 `mode`/`rules` 时同步用 `withoutRoutingPatch` 清理冲突的 `yamlPatch` 键，与 [config_override_actions.dart](../../../lib/views/config/config_override_actions.dart#L61-L67) 一致）；非法键/非法值/非法 YAML 语法直接返回 `valid: false` + 明确错误原因（不泄露凭据原文）；无任何实际变化时返回 `noChanges: true` 且不生成提案；
      3. 调用与 [YamlDocuments.compose](../../../lib/views/config/yaml_override_actions.dart#L48-L64) 同源的管线合成 `candidateEffective`（注意：脚本型订阅不得在 preview 中无提醒执行不可控 XHR，需按现有策略安全处理）；
      4. 内核已就绪时调用 `coreController.validateConfigWithData(candidateEffective.yaml)` 真校验；未通过时返回 `valid: false` + 精简错误摘要，**绝不返回 `proposalId`**；
      5. 计算脱敏后的 `diffYaml(beforeYaml, afterYaml)`（使用 `onlyChanges` 折叠上下文，最多返回前 200 行并标记 `truncated`），并用 `settingsApplyKind(beforeConfig, candidateConfig)` 计算影响评级（`none` / `hot` / `reload` / `vpn`）；
      6. 缓存提案并返回：`valid: true`、`proposalId`、`expiresInSeconds`、`scope`、`applyKind`、`diff`（`added`、`removed`、`truncated`、`lines`）、`warnings`（`auditEffectiveConfig(candidateEffective)`）。
  - 工具 2：**`apply_config_override`**（`readOnlyHint: false`, `destructiveHint: true`, `idempotentHint: false`）
    - 参数：`proposalId`（可选字符串）或 `rollbackLast`（可选布尔，默认 `false`）——二者互斥且必须提供一个。
    - 行为：
      - **提交提案（`proposalId`）**：核对未过期与乐观并发快照 → 若 `scope == 'profile'` 且尚未建立磁盘 `owner` 标记则按现有 [captureProfileOwner](../../../lib/services/profile_source_commit.dart) 逻辑补齐 → 激活 `settingsApplyProvider` 并写入 `configOverridesProvider.notifier.value = candidateOverrides` → 监听 `settingsApplyProvider` 等待本次修订落定（`applied` / `deferred` / `failed`，有界超时 12 秒）；
      - 若结果为 `applied` 或 `deferred`：消费提案，记录 `lastApplied` 撤销快照（保存 `beforeOverrides`、`afterOverrides`、`profileId`、`scopeKey`），返回 `confirmed: true`、`phase`、`applyKind`、`canRollback: true`；
      - 若结果为 `failed`（`SettingsApplyQueue` 已自动回滚运行态与偏好）：返回 `confirmed: false`、`phase: 'failed'`、`rolledBack: true`、`error`；
      - **一键撤销（`rollbackLast: true`）**：校验存在 `lastApplied` 且当前 `profileId` / `configOverrides` 仍等于 `afterOverrides`（防止覆盖用户后续手动修改）→ 经同一条 `configOverridesProvider` + `SettingsApplyQueue` 通道恢复 `beforeOverrides` 并等待落定，成功后清空 `lastApplied` 并返回真实结果。

### 任务 3：第 4 个内建 Prompt + 设置页动态能力计数
- 在 [agent_prompts.dart](../../../lib/services/agent/agent_prompts.dart) 新增第 4 个内建 Prompt：
  - **`slclash_craft_override`**（参数：可选 `goal`、可选 `scope`）— 引导 AI：先查 `get_effective_config` / `trace_target` 摸清现状 → 用 `preview_config_override` 生成最小覆写并校验 → 向用户展示 Diff 和 `applyKind`（热更新/重载/重连 VPN）→ 经用户确认后调 `apply_config_override`，并告知可随时 `rollbackLast: true` 一键撤销。
- 在 [agent_service.dart](../../../lib/services/agent/agent_service.dart) 注册这 3 个新工具与第 4 个 Prompt（总计 **13 个工具 + 4 个 Prompt**）。
- 在 [lib/views/mcp_settings.dart](../../../lib/views/mcp_settings.dart) 与 [mcp_controller.dart](../../../lib/services/agent/mcp_controller.dart) 中，将能力概览的数字改为直接读取已注册工具/模板数（自动展示 **13 个工具 · 4 个模板**，不再写死常量）。

### 任务 4：完整契约测试 + 必打 arm64 Profile APK（红线 #5）
- 新增 `test/services/agent/agent_override_tools_test.dart`：
  - `trace_target`：规则顺序命中 + `MATCH` 兜底、DNS/Sniffer 命中、活跃连接与日志过滤、SSRF 拦截（拒绝 `127.0.0.1` / `192.168.1.1` / `10.0.0.1` / `fe80::1` / 带 userinfo URL）、`activeProbe: true` 成功返回路由链；
  - `preview_config_override`：全局白名单拒绝非白名单键、单订阅 `fields` + `yamlPatch` 正常合成并返回折叠 `diff` 与准确 `applyKind`（`hot` / `reload` / `vpn`）、禁止改写 `authentication`/`secret`、非法 YAML 或内核校验失败返回 `valid: false` 且无 `proposalId`、Diff 默认脱敏 vs `includeSecrets: true`；
  - `apply_config_override`：`applied` 与 `deferred` 正常落定、过期/未知/并发漂移（`stale_proposal`）拒绝、一次性消费（二次提交被拒）、`SettingsApplyQueue` 失败回滚回报、`rollbackLast: true` 成功撤销与用户后续编辑后拒绝误撤销；
  - M2 早退微修单测（`selectProxy` 预览未写入时立即返回 `null`）。
- **必打真机验收包（遵守 CHARTER 第 4 节红线 #5）**：
  - 按 [docs/development.md](../../development.md) 本机环境打出 arm64 Profile APK：`flutter build apk --profile --target-platform android-arm64`（若本机已连 ADB 可顺手 `adb install -r build/app/outputs/flutter-apk/app-profile.apk`），并在交付摘要中明确回报 APK 路径与安装状态。

---

## 2. 禁止区（严禁触碰）

- ❌ 严禁修改 `core/`、`core/patches/mihomo/`、`android/` 任何文件。
- ❌ 严禁修改 `lib/models/config.dart` 或运行 `build_runner`。
- ❌ 严禁改动 `ConfigPipeline` / `ConfigOverrides` / `SettingsApplyQueue` / `SettingsCommit` 既有核心语义（只能复用或添加纯只读辅助方法）。
- ❌ 严禁新增文件单文件超过 **500 行**。
- ❌ 严禁提前做 M4（`tool/` 下桌面 ADB 脚本）。

---

## 3. 交卷前必跑命令（全部绿色方可提交）

```powershell
git diff --stat 703c35a8..HEAD -- core/
flutter analyze
flutter test test/services/agent/ test/services/diagnostics/ test/mihomo/ test/settings/
flutter build apk --profile --target-platform android-arm64
```

---

## 4. 交卷与停机规则

完成后提交到 `feat/mcp` 并 `git push`，回复一份 **≤ 20 行** 的简洁交付摘要（含：提交 SHA、新增/修改文件及行数、验证结果、**Profile APK 路径与安装状态**），然后**立即停步**，等待主审 Neon 拉取真实 `git diff` 独立排雷并给 Owner 出 M3 真机验收清单，**不要开始 M4**。
