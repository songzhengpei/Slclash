# 模块工单 · M0：统一配置底座（Backend Foundation）

> **开工前必读**：[开发宪章](../CHARTER.md) · [架构规格](../SPEC.md)
> **当前分支**：`refactor/tools-v2`（基于 `v2.2.8` `c4532bdc`）
> **范围边界**：本模块**只建后端与状态底座，不改任何工具页/DNS/网络 UI 布局**（保持 `v2.2.8` 现有 UI 正常编译与运行）。完成后立即停下，**严禁开始 M1**。

---

## 1. 本模块交付目标（4 件小而美的事）

### 任务 1：极简 `ConfigOverrides` 模型与持久化
- 新建 `lib/services/mihomo_config/config_overrides.dart`（≤ 250 行）：
  - 定义 `ConfigOverrides`（含 `global`: `Map<String, dynamic>` 与 `profiles`: `Map<String, ProfileOverrideEntry>`，其中 `ProfileOverrideEntry` 含 `fields`: `Map<String, dynamic>` 与可选 `yamlPatch`: `String?`）。
  - 定义**全局允许白名单 `globalAllowedKeys`**（严格对应 `SPEC.md` 第 3 节标为 ✅ 的非敏感键：`dns.enable`、`dns.enhanced-mode`、`dns.ipv6`、`dns.nameserver`、`dns.fallback`、`dns.default-nameserver`、`dns.respect-rules`、`dns.use-hosts`、`ipv6`、`sniffer.enable`、`mixed-port`、`allow-lan`、`external-controller`、`mode`、`unified-delay`、`tcp-concurrent`、`find-process-mode`、`log-level`、`keep-alive-interval`、`geodata-loader`、`global-ua`）。
  - **强不变式**：写入 `global` 时自动拒绝/过滤任何不在 `globalAllowedKeys` 的键（尤其严禁 `authentication`、`proxies`、`listeners`、`secret` 等敏感项进入全局）。
  - 提供纯函数操作：`setField`、`clearField`、`clearScope`、`setYamlPatch`、`profileScopeKey(int profileId, String owner)`（防止同 ID 删除重建后继承旧订阅覆写）。
- 在 `lib/models/config.dart` 的 `Config` 上新增 `@Default(ConfigOverrides()) ConfigOverrides configOverrides`（或可安全 JSON 序列化的等价字段），并运行 `build_runner` 重新生成 `.freezed.dart` / `.g.dart`。
  - **升级兼容**：加载 `v2.2.8` 旧 JSON 时缺省为空 `ConfigOverrides`，**绝不把历史 `patchClashConfig` 里的默认值当成显式覆写**。
- 在 `lib/providers/config.dart` 增加 `configOverridesProvider` 并纳入 `configProvider` / `buildConfigOverrides`。

### 任务 2：单一真相源 `ConfigPipeline` + `EffectiveField`
- 新建 `lib/services/mihomo_config/config_pipeline.dart`（≤ 400 行）与 `lib/services/mihomo_config/effective_config.dart`（≤ 250 行）：
  - 定义枚举 `FieldSource { profile, appDefault, globalOverride, profileOverride }`。
  - 定义 `EffectiveField<T>`（`value`、`source`、`sourceValue`、`appDefaultValue`、`constraint`、`overridden`）。
  - 实现纯函数 `synthesizeEffectiveConfig(...)`，严格按 `SPEC.md` 第 1 节顺序合成：
    1. 输入为同一份订阅快照的 `source` + `normalized`（复用 `lib/services/mihomo_config/source_config.dart`）及脚本/规则覆写结果；
    2. **订阅优先**：订阅已显式提供合法值的字段（包括 `mode`、`ipv6`、`mixed-port`、`tcp-concurrent`、`unified-delay`、`log-level`、`find-process-mode`、`keep-alive-interval`、`geodata-loader`、`global-ua`、`geox-url`、`dns.*`、`hosts`、`sniffer.*`）全部保留原值，标记为 `FieldSource.profile`；
    3. **缺项才补全**：仅当订阅缺失该键（或 `dns.enable != true` 需补全可用 DNS）时，填入移动端默认补全值，标记为 `FieldSource.appDefault`；
    4. 应用 `configOverrides.global`（仅白名单键），标记为 `FieldSource.globalOverride`；
    5. 应用 `configOverrides.profiles[scopeKey]`（结构化 `fields` + 可选 `yamlPatch` 合并），标记为 `FieldSource.profileOverride`；
    6. 最后执行平台与安全约束：
       - 锁定托管键（`external-ui=''`、`external-ui-url=''`、`interface-name=''`、`profile.store-selected=false`、HTTP provider 缓存路径、SlClash 托管的 6 个 `tun` 字段）；
       - 顶层 `ipv6 == false` 时，用 `alignDnsIpv6WithCore` 将最终输出的 `dns.ipv6` 置为 `false`，但保留用户/订阅原意图并在 `EffectiveField` 的 `constraint` 上记录人话受限原因；
       - `appendSystemDns == true` 时在 `dns.nameserver` 末尾补入 `system://`；
       - 未显式固定 `mixed-port` 或为 `0` 时，从 `7890` 起避让已配置端口（`port`、`socks-port`、`dns.listen`、`external-controller` 等）自动选空闲端口。
  - 输出 `EffectiveConfig`：包含 `resolved`（最终 `MihomoConfigMap`）、`yaml`、`field(List<String> path)`、`isMinimalNoRules`（`mode == rule && rules.isEmpty`）。
- 将 `lib/common/task.dart`（`_makeRealProfileTask`）与 `lib/providers/action.dart`（`getProfile`）接入 `ConfigPipeline`，彻底消除 `v2.2.8` 盲目用 `realPatchConfig` 覆盖订阅的行为。
- 将 `configOverrides` 纳入 `lib/services/settings/settings_contract.dart`（`runtimeSettings`、`settingsApplyKind`、`rollbackSettingsLeaves`），保证修改通过既有 `settings_apply_queue.dart` 事务提交并在失败时安全叶子级回退。
- 新增只读 Provider `effectiveConfigProvider`（供后续 M1–M5 UI 直接消费，预览只读不触发核心启动或写盘）。

### 任务 3：精简 Go 运行态快照（0 新增 Mihomo 补丁！）
- 新建 `core/effective_runtime.go`（≤ 140 行），参考 `origin/beta:core/effective_runtime.go` 的白名单思路，但**严格裁剪**：
  - 仅导出 Tier 1 需要的安全标量快照（需核对当前运行配置 SHA 摘要匹配，不匹配返回 `nil`）：
    - `live`：`mixed-port`、`port`、`socks-port`、`mode`、`log-level`、`ipv6`、`allow-lan`、`tcp-concurrent`、`unified-delay`、`find-process-mode`、`keep-alive-interval`、`geodata-loader`、`sniffer.enable`；
    - `parsed.dns`：`enable`、`enhanced-mode`、`ipv6`、`respect-rules`、`use-hosts`；
    - `parsedCounts`：`rules`、`proxies`、`proxy-groups`。
  - **绝对不导出任何密码、认证、URL、UA 或域名列表**。
  - **绝对不新增任何 Mihomo `.patch` 文件**，只调用 `v2.2.8` 已有 Mihomo 公开接口（如 `executor.GetGeneral()`、`currentConfig`）。
- 在 `core/action.go`、`core/constant.go` 与 `lib/core/controller.dart` 注册 `getEffectiveRuntime` 调用。

### 任务 4：定向收割 Android `VpnReceipt`
- 参考并干净引入 `origin/beta` 中的：
  - `android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt`（及其 JVM 单测 `VpnReceiptTest.kt`）
  - `lib/services/settings/vpn_receipt.dart`
- 在 `VpnService.kt`、`RemoteService.kt`、`SettingsFence.kt`、`lib/plugins/service.dart` 中仅接入 VPN 建立回执字段（实际 `enable`、地址族 `ipv6`、系统代理附加结果与跳过原因、应用范围生效计数），不带入其他无关改动。

---

## 2. 禁止区（严禁触碰）

- ❌ 不得新增或修改 `core/patches/mihomo/` 中的任何 `.patch` 文件。
- ❌ 不得从 `origin/beta` 复制 `runtime_schema.dart`、`runtime_view.dart`、`runtime_fields.dart`、`runtime_controls.dart`、`runtime_edits.dart`、`runtime_protocol_editor.dart`、`tool/runtime_consumers/`、`docs/runtime-audit/`。
- ❌ 不得修改 `lib/views/tools*.dart` 或 `lib/views/config/*.dart` 的界面结构（UI 改造留给 M1–M5）。

---

## 3. 必过的 5 条核心契约测试 + 检查命令

必须新增并跑通以下针对性测试（放在 `test/mihomo/config_pipeline_test.dart`、`core/effective_runtime_test.go`、`VpnReceiptTest.kt`）：

1. **订阅原文 0 字节改动 + 订阅优先**：完整订阅（自定义 `mode`/`ipv6`/`mixed-port`/`dns`）合成后全部保留订阅值且 `source == profile`，原文文件字节不变。
2. **简陋订阅补全可视**：仅含节点的订阅（无 `dns`、无 `rules`、无 `mixed-port`）合成后自动补全 DNS 与端口且 `source == appDefault`，同时 `isMinimalNoRules == true`。
3. **作用域隔离 + 敏感键禁止全局**：A 的局部覆写不影响 B；尝试把 `authentication` / `proxies` / `secret` 写入 `global` 时被拒绝；A 订阅更新后局部覆写依然保留且可一键 `clearField` 恢复为 `profile`/`appDefault`。
4. **跨项约束保意图**：订阅或用户设 `dns.ipv6 = true` 且顶层 `ipv6 = false` 时，最终输出 `dns.ipv6 == false`、`EffectiveField.constraint` 非空，但用户/订阅原始意图不被篡改；打开顶层 `ipv6` 后自动恢复 `dns.ipv6 == true`。
5. **失败安全回退 + 运行快照摘要校验**：非法配置/覆写 YAML 失败时 `rollbackSettingsLeaves` 安全回退旧值且不破坏其他有效覆写；Go `effectiveRuntime` 在配置 SHA 不匹配时返回 `nil`，匹配时仅返回白名单标量且不含凭据。

### 交卷前必跑命令（全部绿色才准提交）
```bash
python3 scripts/check_tools_v2_guardrails.py
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test test/mihomo/ test/settings/
(cd core && go test ./...)
```

---

## 4. 交卷与停机规则

完成后提交到 `refactor/tools-v2` 并 `git push`，回复一份 **≤ 20 行** 的简洁交付摘要（列出：提交 SHA、新增/修改文件及行数、上述命令执行结果），然后**立即停下**，等待架构师卡口审查，**不要自动开始 M1**。
