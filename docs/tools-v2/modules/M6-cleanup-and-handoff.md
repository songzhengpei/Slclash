# M6 工单：减法收尾、架构文档同步与全链路终审验收

> 所属分支：`refactor/tools-v2`（基于 M5 提交 `02a936dc`）  
> 前置依据：[CHARTER.md](../CHARTER.md)、[SPEC.md](../SPEC.md)、[AGENTS.md](../../AGENTS.md)  
> **目标**：只做减法与对齐，**不新增新功能、不改动已通过真机验收的页面交互与仪表盘视觉**；收尾后完成全仓库三端验证（Flutter + Go + Android 服务）并产出最终 ARM64 Profile APK，为合入 `beta` 做好准备。

---

## Task 1：清理过渡残留与死代码（零行为回归）

### 1.1 精简 `lib/views/config/settings_groups.dart` 与 `settings_icons.dart`
- 目前仅 `lib/views/application_setting.dart` 仍使用 `SettingsGroups` / `settingsRow` / `SettingsGlyph` 的 7 个图标（`minimize`、`run`、`hidden`、`animate`、`close`、`usage`、`update`）。
- 清理已随 `ConfigView`、`general.dart`、`AdvancedConfigView` 删除而彻底无调用的 15 个死枚举与绘制分支：
  - `port`、`lan`、`controller`、`ipv6`、`dns`、`hosts`、`testUrl`、`delay`、`tcp`、`logs`、`ua`、`process`、`geo`、`access`、`rules`、`script`；
  - 清理 `settings_groups.dart` 中仅供上述死枚举使用的 `hostsPreview()`、`OpenDelegate` / `OptionsDelegate` 等死代码分支（保持 `ApplicationSettingView` 的 7 项视觉与行为 100% 不变）。
- 同步更新 `test/views/settings_groups_test.dart`（聚焦验证 `ApplicationSettingView` 仍正常渲染）。

### 1.2 清理 `lib/views/config/override_labels.dart` 残留死函数
- 删除已无任何生产调用的 `overridePreview`、`_sensitive`、`_containsCredential` 及多余 `config_overrides.dart` import（保留 `overrideLabels` 供工具首页搜索与新页面标题使用，顺手补充 `'rule-providers': '规则集'` 保持搜索词表完整）。
- 清理 `test/views/yaml_override_actions_test.dart` 中仅测试已删 `overridePreview` 的死用例，保留 `YamlStudio` / 密码脱敏 / 覆写校验相关全部测试。

### 1.3 全局死代码与导入体检（仅限本分支受影响目录）
- 扫描 `lib/views/config/`、`lib/views/tools*.dart`、`lib/services/mihomo_config/`、`lib/services/settings/` 中是否还有未使用的 import、已无调用的过渡 helper 或陈旧注释；
- **必须保留（严禁删除）**：
  - 所有兼容旧版配置/备份的模型字段（`Config.overrideDns`、`AppSettingProps.restoreStrategy`、`VpnProps.ipv6`）；
  - `lib/services/mihomo_config/runtime_config_patch.dart`（被 `config_pipeline.dart` 与既有 `runtime_config_ownership_test.dart` 使用）；
  - 底层会话校验链路 `android/.../VpnReceipt.kt` 与 `lib/services/settings/vpn_receipt.dart`；
  - 已验收通过的各模块页面与 Dashboard 视觉样式。

---

## Task 2：同步更新现行架构文档（`docs/architecture.md`）

遵循 [AGENTS.md](../../AGENTS.md) 约束（*以当前代码、测试和工作流为准，文档只维护现行约束和操作方法*），精简准确地更新 `docs/architecture.md` 的「运行配置」与相关入口链接（保持其克制、事实导向的现行文风，不写成更新日志）：
- 更新配置合成管道说明：`ConfigPipeline`（[config_pipeline.dart](../../lib/services/mihomo_config/config_pipeline.dart)）以订阅原文 + Mihomo 归一化快照为底，依次叠加订阅覆写/脚本、移动端缺项补全、全局白名单覆写（`ConfigOverrides.global`）与单订阅隔离覆写（`ConfigOverrides.profiles[scopeKey]`，含结构化字段与高级 `yamlPatch`），产出 `EffectiveConfig` / `EffectiveField` 供所有页面与运行态共用。
- 更新 **IPv6 统一机制**（修正旧文档中「三个独立开关」的过时描述）：IPv6 在配置层收口为单一 `ipv6` 开关；Android VPN 虚拟网卡地址族在启动、运行中编辑与运行中切换订阅时自动跟随生效 YAML 的 `ipv6`（[settings_contract.dart](../../lib/services/settings/settings_contract.dart)、[ProfileIpv6.kt](../../android/service/src/main/java/com/follow/clash/service/ProfileIpv6.kt)），`ipv6` 关闭时限制 `dns.ipv6` 并保留用户配置意图。
- 更新 **代理模式与热更新**：`effectiveModeProvider` 统一首页 Dashboard 与工具页「流量与规则」的代理模式状态，仅变更热字段（含 `configOverrides` 中的 `mode` / `allow-lan` / `log-level` 等）优先走热更新；原生会话状态由 `VpnReceipt`（[VpnReceipt.kt](../../android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt)）确认。
- 更新 **脱敏与隐私边界**：`authentication` 严禁进入全局覆写，在列表、YAML 预览、差异对比与覆写编辑中全程脱敏（[authentication_mask.dart](../../lib/views/config/authentication_mask.dart)）；`rule-providers` 摘要仅投影来源域名，不暴露凭据与路径。

---

## Task 3：全链路三端终审验证与最终 APK 交付

**本里程碑必须跑完整全仓库检查（不能只跑子集）**：
1. `python3 scripts/check_tools_v2_guardrails.py`
   - 必须通过：10/10 基线 Mihomo 补丁零新增零改动、0 禁用 7370 文件、作用域内全部新/改 Dart 文件 ≤ 500 行、0 禁用 UI 黑话、`docs/tools-v2/` ≤ 12 文件且 ≤ 512 KB。
2. `flutter pub get` 与严格 `flutter analyze`（零错误零警告）。
3. **全量 Flutter 测试**：运行完整 `flutter test`（报告确切通过/跳过数，确认零新增失败或跳过）。
4. **全量 Go 测试**：在 `core/` 运行 `go test ./...`（全部通过）。
5. **全量 Android 服务测试**：运行 `:service:testDebugUnitTest`（全部通过）。
6. 构建最终 **ARM64 Profile APK**（校验签名、ARM64 ABI、16 KB 对齐），供用户做合并前的最终全链路实机体验。
7. 提交并推送至 `origin/refactor/tools-v2`，汇报最终分支相对 `v2.2.8` 的完整统计（文件数、增删行、补丁数、三端全量测试结果与 APK 路径），等待主审终审与用户拍板是否合并到 `beta`。
