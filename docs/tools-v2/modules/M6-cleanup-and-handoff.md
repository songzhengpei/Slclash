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

---

## M6.5 终审一致性收口修订（基于 `beta` 提交 `703c35a8` 的独立审计）

> **严格冻结范围**：工具页信息架构、Tier 1 字段范围、各页面布局、YAML 工作区设计、Dashboard 视觉、10/10 Mihomo 基线补丁全部冻结，**严禁**扩增新字段或重启全字段运行态对账工程。仅修复审计复现的 4 项工程一致性问题。

### Fix 1（P1）：统一混合代理端口运行态单一来源
- 新增 `effectiveMixedPortProvider`（在 `lib/providers/state.dart`），优先监听并读取 `settingsRuntimeRecord` 中已确认生效的 `runtimeMixedPort(record.yaml)`；无运行记录时回退至 `configOverrides`（当前订阅 → 全局）→ `effectiveConfigProvider` → `defaultMixedPort`（`7890`）。
- 将以下所有旧端口消费方统一切换至 `effectiveMixedPortProvider`（**保持 Dashboard 视觉与布局 100% 不变**）：
  - `lib/common/http.dart`（`FlClashHttpOverrides.handleFindProxy`）
  - `lib/views/dashboard/widgets/network_overview_card.dart`（`_runRefresh` 网络诊断）
  - `lib/providers/state.dart`（`modeAndPortProvider`、`updateParams`）
- 新增回归测试：修改混合端口为 `19876`（或订阅自带非 7890 端口 / 自动端口避让）后，生效 YAML、Android VPN 参数、`FlClashHttpOverrides.handleFindProxy`、仪表盘诊断与 `modeAndPortProvider` 全部一致读取实际运行端口 `19876`。

### Fix 2（P1）：收紧「所有订阅」全局 DNS 凭据隔离
- 在 `lib/services/mihomo_config/config_overrides.dart` 中将 DNS 服务器端点校验独立为 `isSafeSharedDnsServer(String value)`（用于 `dns.nameserver`、`dns.fallback`、`dns.default-nameserver`、`dns.proxy-server-nameserver` 及 `dns.nameserver-policy` 的值；域名过滤列表与 `hosts` 继续走 `isSafeSharedDnsText` 避免误伤 `+.example.com` / `geosite:cn`）：
  - 纯 IP / `ip:port` / `system://` / `dhcp://`（不含 `@`、`?`、空白）放行；
  - 严禁 `sdns://`（加密 Stamp 可藏私有路径/凭据）；
  - 对 `http://` / `https://` / `h3://` / `tls://` / `quic://` / `tcp://` / `udp://`：
    - 严禁 `@` userinfo、严禁任何 `?` 查询字符串、检查 `#` 片段也不得含凭据或认证键值（保留合法 Mihomo 片段如 `#h3=true` / `#PROXY`）；
    - `http://` / `https://` / `h3://` 的路径仅允许空路径（`''` / `'/'`）或标准 `'/dns-query'`（拦截 `/a1b2c3`、`/dns-query/9a8b7c` 等 NextDNS / ControlD / AdGuard Private 私有路径）；
    - `tls://` / `quic://` / `tcp://` / `udp://` 仅允许空路径，并拦截已知私有 ID 子域模式（如 `*.dns.nextdns.io`、`*.dns.controld.com`、`*.d.adguard-dns.com`）。
- 在 DNS 编辑器（`lib/views/config/dns_editors.dart`）与 `config_override_actions.dart` 中：当用户在「所有订阅」输入被拦截的私有 DNS 时给出清晰人话提示（「含个人路径、参数或认证信息的 DNS 仅支持在当前订阅中设置」），在「当前订阅」中仍正常放行。
- 新增回归测试：验证主流公网 DNS（阿里/腾讯/Google/Cloudflare/Quad9 含 `#h3=true`）在「所有订阅」全部放行；含任意自定义查询参数或私有路径（NextDNS / ControlD / AdGuard Private / 模拟 token）的 DNS 均被「所有订阅」拦截且绝不跨订阅传播。

### Fix 3（P2）：通用化高级覆写 YAML 冲突解除（消灭点不动的死开关）
- 将 `lib/services/mihomo_config/config_overrides.dart` 中的 `withoutRoutingPatch` 泛化为通用路径助手（复用已有 `yaml_edit`）：
  - `bool hasYamlPatchPath(String scope, List<String> path)`
  - `ConfigOverrides withoutYamlPatchPath(String scope, List<String> path)`（支持顶层如 `['tcp-concurrent']` 与嵌套如 `['dns', 'ipv6']`、`['sniffer', 'enable']`；删除叶子后逐级清理变空的父级 Map，若根 Map 变空则置 `yamlPatch = null`；完整保留其余手写 YAML 与注释；遇 YAML alias 无法安全移除时 fail-closed 抛异常）。
- 在 `lib/views/config/config_override_actions.dart` 的 `editConfigOverrides` 中：
  - 当 `!all && scope != null` 且待编辑/恢复的任意键命中 `hasYamlPatchPath` 时，先弹出居中磨砂 `CommonDialog`（`confirmOverrideAction` 风格）：
    - 标题：`解除高级覆写控制`
    - 内容：`该设置当前由高级覆写 YAML 控制，是否从高级覆写中移除此项并应用当前修改？（其余高级覆写内容将保留）`
  - 用户取消 → 不做任何修改；用户确认 → 原子调用 `withoutYamlPatchPath` 移除对应路径并写入新覆写（若 alias 导致无法安全移除，顶部轻提示引导至「配置 YAML → 高级覆写」手动编辑并安全中止）。
- 在 `ConfigScopePage`、`DnsPage`、`NetworkPage` 中，若页面内的字段由 `yamlPatch` 控制，同样支持单条长按/弹窗内恢复原值（触发上述确认解除），确保全 App 没有任何「能点但改不动」的死控件。
- 新增回归测试：在高级覆写中写入 `tcp-concurrent: false` 与另一项保留键（如 `profile: {store-fake-ip: true}`），进入高级设置页点击开启 TCP 并发 → 弹出确认 → 确认后 TCP 并发成功变为开启且 `profile.store-fake-ip` 完好保留。

### Fix 4（P2）：彻底隔离历史 `PatchClashConfig` 渗入 + 对齐 Mihomo 原生默认与诚实来源标记
- **切断旧版 `PatchClashConfig` 缺项渗入**：
  - 修改 `lib/services/mihomo_config/config_pipeline.dart` 与 `lib/common/task.dart`：`synthesizeEffectiveConfig` 的默认补齐底座仅从 `patch.tun` 读取本机 Android TUN 参数（`stack` / `routeAddress` / `autoRoute`），**所有其他字段的缺省底座一律使用固定干净常量**，绝不让升级用户的历史 `PatchClashConfig`（旧 `allowLan`、旧 `dns` 等）在 `ConfigOverrides` 为空时渗入新订阅！
- **对齐 Mihomo 原生默认并诚实标注客户端补全（不贴满标签）**：
  - 将 4 项原本沿用旧桌面端偏好的缺省值对齐至 Mihomo 原生默认值（归 `FieldSource.coreDefault`，首屏保持静默干净；有需要的用户可在「所有订阅」一键全局开启）：
    - `tcp-concurrent`: `false`
    - `unified-delay`: `false`
    - `log-level`: `'info'`
    - `find-process-mode`: `'strict'`
  - 当订阅已开启 DNS（`dns.enable: true`）但未填写 `dns.enhanced-mode` 时，移动端主动补齐 `'fake-ip'`，必须诚实标注 `origins['dns.enhanced-mode'] = FieldSource.appDefault`（`自动补全`），不再误标为 `coreDefault`。
- 同步更新 `docs/architecture.md` 相关表述及对应单元测试（覆盖从旧 `v2.2.8` 配置升级、空 `ConfigOverrides` + 历史 `allowLan: true` / 旧 `dns` 绝不渗入新订阅；覆盖 4 项 Mihomo 默认值与 `dns.enhanced-mode` 诚实 `appDefault` 标记）。

### M6.5 必跑验收清单（直接在 `beta` 提交推送）
1. `python3 scripts/check_tools_v2_guardrails.py`（10/10 基线 Mihomo 补丁、0 新增、作用域内单文件 ≤ 500 行、0 禁用 UI 黑话、`docs/tools-v2/` ≤ 12 文件）
2. 严格 `flutter analyze`（零错误零警告）
3. 全量三端测试：完整 `flutter test` + `core/` 全量 `go test ./...` + Android `:service:testDebugUnitTest`（全部通过，且将本次 4 类独立审计回归用例纳入正式测试集）
4. 构建最终 **ARM64 Profile APK**（签名、ARM64 ABI、16 KB 对齐校验通过），提交并推送至 `origin/beta`。

