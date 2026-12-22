# 模块工单 · M1：M0 收口修补 + DNS 标杆模块

> **开工前必读**：[开发宪章](../CHARTER.md) · [架构规格](../SPEC.md)
> **当前分支**：`refactor/tools-v2`（基于 M0 提交 `d860ac0e`）
> **核心定位**：DNS 是整轮 Tools v2 的**第一个真机体验标杆**。本模块必须同时跑通「订阅自带直显 + 简陋订阅补全可视 + 1–2 步顺手编辑 + 一键恢复跟随 + 彻底退场旧 DNS 页面」。完成后输出渲染截图与 QA Profile APK 并**立即停下，严禁开始 M2**。

---

## Task 0：M0 底座 3 处精准收口修补（必做，约 30 行）

M0 代码审查总体非常干净，以下 3 处隐藏边界会直接影响 M1，先顺手修掉并补单测：

1. **老订阅升级后的 `scopeKey` 兜底（[action.dart](../../../lib/providers/action.dart)）**：
   - 现状：`getProfile` 仅在 `marker.exists()` 时读 `scope`，但从 `v2.2.8` 升级的存量订阅磁盘上可能尚未生成 `.runtime-owners/<id>`，导致 `effectiveConfigProvider` 返回 `scopeKey == null`，UI 无法对该订阅写入局部覆写。
   - 修复：在非预览（`!preview`）提交路径及用户首次对当前订阅写入局部覆写前，通过 `captureProfileOwner(home, profileId)` 确保合法的 32 位 hex owner 标记存在（读到非法内容时视作无效并重建）；预览时若已存在合法 marker 则直接读取。
2. **`EffectiveConfig.field<T>` 可空安全 + 受限意图分离（[effective_config.dart](../../../lib/services/mihomo_config/effective_config.dart) & [config_pipeline.dart](../../../lib/services/mihomo_config/config_pipeline.dart)）**：
   - 现状 A：完整订阅不含 `dns.fallback` / `dns.proxy-server-nameserver` / `dns.nameserver-policy` 时，`resolved` 中该键为 `null`，调用 `field<List<String>>(['dns', 'fallback'])` 会触发 `TypeError`。
   - 修复 A：提供安全的空值处理（或可空返回 `field<T?>` / 列表空默认 `listField`），并加固 `config_pipeline.dart` 中对 `external-controller`、`ipv6`、`mixed-port` 的类型检查（非法类型抛 `FormatException` 而非裸 `TypeError`）。
   - 现状 B：顶层 `ipv6 == false` 限制 `dns.ipv6 == true` 时，`alignDnsIpv6WithCore` 把 `resolved['dns']['ipv6']` 改成了 `false`，UI 无法区分“用户/订阅原本请求开启”与“原本关闭”。
   - 修复 B：在 `EffectiveField<T>` 增加 `configuredValue`（受平台约束前的期望值），UI 的 `IPv6 地址解析` 开关绑定 `configuredValue` 并展示温和 `constraint` 提示，同时最终输出 YAML 仍严格为 `false`。
   - 现状 C：`yamlPatch` 递归合并 Map（如 `dns.nameserver-policy`）时，需同步给父容器路径标记 `FieldSource.profileOverride`，避免父字段来源误判为 `profile`。
3. **补充 2 个轻量 DNS 全局白名单键（[config_overrides.dart](../../../lib/services/mihomo_config/config_overrides.dart)）**：
   - 采纳 M0 评估建议，将 `dns.prefer-h3`、`dns.use-system-hosts` 加入 `globalAllowedKeys`（均为非敏感 bool）。
   - **纪律提醒**：本模块不再顺手格式化或改动与 M1 无关的历史文件（如 `app_changelog.dart`、无关 `test/widgets/*`）。

---

## Task 1：可复用现代配置行组件（为 M1–M5 打样）

新建 `lib/views/config/config_field_tile.dart`（≤ 250 行），沿用项目既有 `SurgeTheme`、`SurgeListSurface`、`SurgeTypography` 与 `SlIcon`：

- `ConfigSourceBadge`：
  - `FieldSource.profile` → **返回空（完全静默，零视觉噪点）**；
  - `FieldSource.appDefault` → 低调胶囊 `自动补全`；
  - `FieldSource.globalOverride` → 主题淡色胶囊 `共用设置`；
  - `FieldSource.profileOverride` → 主题淡色胶囊 `已修改`。
- `ConfigSwitchTile`：行内原生 `Switch`，**1 步直接生效**；支持副标题（用于受限轻提示）与长按/副操作恢复跟随；修改后弹出简洁 `SnackBar`（如 `已仅对当前订阅生效` + `撤销` 按钮）。
- `ConfigSelectTile`：右侧值摘要 + 轻箭头 `>`，点击弹底部表单 **2 步完成**，弹层右上角在已覆写时提供一键 `恢复跟随`。
- `ConfigScopeBar`：顶部简洁分段切换器 `仅此订阅 · <订阅名>` / `所有订阅`（绝不使用冗长弹窗菜单）。

---

## Task 2：全新 DNS 标杆页（严格≤ 500 行/文件，禁用 `part` 拼神类）

新建 2 个干净文件（禁止超过 500 行）：
- `lib/views/config/dns_page.dart`（≤ 400 行）：DNS 主页
- `lib/views/config/dns_editors.dart`（≤ 400 行）：模式单选、常用预设套用弹层、服务器列表/Policy/Hosts 编辑器、Fake-IP 与备用过滤子页、只读「生效 YAML」预览抽屉

### 页面结构与交互规范（完全对齐 Phase 0 交互原型）
- **顶部栏**：标题 `DNS`；右侧 `生效 YAML` 图标/文字按钮 +（仅本页在当前范围有修改时显示）`恢复跟随` 按钮。
- **范围与引导**：
  - `ConfigScopeBar`（默认选中 `仅此订阅`）；
  - 切到 `所有订阅` 时展示 1 行温和说明：*“更改将作为所有订阅的默认设置，单独改过的订阅保留自己的配置。”*
  - 当当前订阅未自带 DNS（简陋订阅）且在 `仅此订阅` 范围时，展示 1 条温和提示卡：*“当前订阅未提供 DNS，应用已自动补全可用配置。”*
- **分组 1：常用设置**
  1. `启用 DNS`（`dns.enable`，行内 `Switch`）
  2. `解析模式`（`dns.enhanced-mode`，底部单选 `Fake-IP` / `Redir-Host`；当前为 `Fake-IP` 时在其下紧跟一行 `Fake-IP 设置` 进入子页编辑 `fake-ip-range` 与 `fake-ip-filter`，`所有订阅` 范围隐藏非白名单子页）
  3. `IPv6 地址解析`（`dns.ipv6`，行内 `Switch`，绑定 `configuredValue`，有 `constraint` 时在副标题温和标出）
- **分组 2：DNS 服务器**（组标题右侧提供轻量操作 `套用常用预设`——一键写入国内推荐/海外常用预设到当前范围，替代旧版“覆写开关”）
  4. `默认服务器`（`dns.nameserver`，副标题单行省略预览当前值，点开列表编辑）
  5. `备用服务器`（`dns.fallback`，空时显示 `未启用`；列表子页内仅当备用服务器非空时展示 `备用过滤策略` 入口，首屏零噪音）
  6. `引导 DNS`（`dns.default-nameserver`）
  7. `更多服务器与映射`（仅 `仅此订阅` 范围可见：进入子页或底部列表查看/编辑 `指定域名解析 nameserver-policy`、`代理节点域名解析 proxy-server-nameserver`、`Hosts 映射`）
- **分组 3：解析行为**
  8. `遵循分流规则`（`dns.respect-rules`，行内 `Switch`）
  9. `优先使用 HTTP/3`（`dns.prefer-h3`，行内 `Switch`）
  10. `使用 Hosts 映射`（`dns.use-hosts`，行内 `Switch`）
  11. `使用系统 Hosts`（`dns.use-system-hosts`，行内 `Switch`）
- **分组 4：这台手机 · 所有订阅共用**（仅 `仅此订阅` 视图或顶部清晰分组展示，明确与订阅设置物理隔离）
  12. `追加系统 DNS`（`networkProps.appendSystemDns`，行内 `Switch`，即时生效）

### 严格文案红线
- 遵守 `CHARTER.md` 术语黑名单：主界面与弹层严禁出现 `规范化`、`回读`、`基线`、`重放`、`试算`、`固定原值`、`核对依据`、`兜底规则`。
- 空态（未选择订阅）展示清晰温和的空态引导，不崩溃、不显示假默认值。

---

## Task 3：彻底收编退场旧 DNS 页面（消灭双轨！）

- 将 `lib/views/tools.dart` 中的 DNS 入口直接指向全新 `DnsPage`（不再走旧 `DnsListView` / `DnsSourcePanel` / `overrideDns` 覆写开关）。
- **直接删除**以下 4 个旧文件（共 1,611 行历史双轨代码）：
  - `lib/views/config/dns.dart`
  - `lib/views/config/dns_presets.dart`
  - `lib/views/config/dns_preset_icons.dart`
  - `lib/views/config/dns_source.dart`
- 清理不再被引用的 `dnsSettingsSourceProvider`、旧 `test/views/dns_source_test.dart`、`test/views/dns_presets_test.dart`；保留 `Config.overrideDns` 字段仅作旧 JSON 反序列化兼容（不删除字段、不破坏老用户升级）。

---

## 4. 验收要求（全部满足才准交卷）

1. **新增完整组件测试 `test/views/dns_page_test.dart`**，覆盖：
   - 完整订阅直显（订阅自带项不贴补全/修改标签，直接展示真实 DNS 值）；
   - 简陋订阅补全可视（`启用 DNS` / `解析模式` / `默认服务器` 显示 `自动补全` 标签与提示卡）；
   - 行内 `Switch` 1 步修改并支持 SnackBar `撤销`，以及顶部一键 `恢复跟随` 干净还原；
   - 顶层 `ipv6 == false` + `dns.ipv6 == true` 时，开关保持开启意图、副标题显示受限提示、生效 YAML 中 `dns.ipv6: false`；
   - 切到 `所有订阅` 范围时，不暴露非白名单项且修改写入 `configOverrides.global`；
   - 320 dp 窄屏 + 浅色/深色主题无溢出、无截断。
2. **产出 4 张真实 Flutter 组件渲染截图**（放到临时目录或交卷摘要中说明位置，**严禁提交进 `docs/tools-v2/`**）：
   - 完整订阅（浅色 384 dp）
   - 简陋订阅（深色 384 dp，展示「自动补全」标签与提示卡）
   - 窄屏 320 dp（验证无换行错乱）
   - 生效 YAML 预览抽屉
3. **打包可装真机的 QA Profile APK**（如环境支持 Android ARM64 Profile 构建，请沿用项目现有构建方式打包并给出校验信息；若云端未配置签名则说明原因）。
4. **必跑检查命令（全绿才准提交）**：
   ```bash
   python3 scripts/check_tools_v2_guardrails.py
   flutter analyze
   flutter test test/mihomo/ test/settings/ test/views/dns_page_test.dart
   ```

---

## 5. 交卷与停机规则

提交并 `git push` 到 `refactor/tools-v2`，输出 **≤ 20 行** 的简洁交付摘要（提交 SHA、新增/删除文件与行数、检查结果、APK 信息），**立即停下，不要开启 M2**。
