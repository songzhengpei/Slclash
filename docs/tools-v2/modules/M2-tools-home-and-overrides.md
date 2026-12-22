# 模块工单 · M2：工具首页统一骨架 + 我的修改与 YAML + 备份恢复精准预览

> **开工前必读**：[开发宪章](../CHARTER.md) · [架构规格](../SPEC.md)
> **当前分支**：`refactor/tools-v2`（基于 M1.5 定版提交 `6b4365f5`）
> **视觉与交互定版规范（必须 100% 沿用 M1.5）**：
> - 全部二级弹层统一使用居中磨砂 `CommonDialog`（标题居中、`configDialogActions` 加深取消按钮、输入框使用独立 `SurgeField` 标题）；
> - 顶部操作栏统一使用清晰文字按钮（如 `YAML`、`清空覆写`），无晦涩图标；
> - 修改后统一走项目既有顶部 `SettingsApplyFeedback`（`globalState.showNotifier`），**严禁使用底部黑色 `SnackBar`**；
> - 保留英文小字配置键副标题；严格遵守 `CHARTER.md` 术语黑名单。
> - **完成后打包 APK 并立即停下，严禁开启 M3。**

---

## Task 1：工具首页统一骨架与简洁搜索（`lib/views/tools.dart` + `tools_settings.dart`）

沿用已确认的 R40 现代分组卡片风格与顶部 4 宫格「运行工具」快捷卡，完成工具首页重构：

1. **分组结构（杜绝空壳占位页，未重构模块先平稳衔接旧入口）**：
   - **运行工具**：请求 · 连接 · 资源 · 日志（保留现有 `ToolsShortcuts`）
   - **网络连接**：
     - `网络与 VPN`（暂衔接现有 `NetworkListView`，M3 接管；右侧轻摘要：`VPN 模式` / `仅代理`）
     - `DNS`（指向 M1.5 定版 `DnsPage`；右侧轻摘要：`Fake-IP` / `Redir-Host` / `自动补全`，仅从已有缓存读，不触发新加载）
     - `端口与局域网`（暂衔接现有 `ConfigView`，M4 接管并删除；右侧轻摘要：当前混合端口或 `局域网已开`）
     - `应用范围`（指向现有 `AccessView`；右侧轻摘要：`未启用` / `仅选中` / `排除所选`）
   - **代理与分流**：
     - `订阅覆写与脚本`（暂衔接现有 `AdvancedConfigView`，M5 接管收敛；右侧轻摘要：`规则与脚本`）
   - **配置管理**：
     - **`我的修改与 YAML`**（指向 Task 2 全新页面；右侧轻摘要：当前订阅 + 共用覆写合计项数如 `已改 3 项`，无修改时显示 `查看源码`）
   - **应用与维护**：应用程序 · 主题 · 语言 · 备份与恢复 ·（桌面端热键）· 开发者选项 · 关于（保持现有条目）
2. **顶部简洁搜索（`AppBarSearchState`）**：
   - 支持按中文名称、常用别名及 Tier 1 英文键名过滤工具页入口（例如搜 `dns`、`nameserver`、`fake-ip`、`ipv6`、`port`、`yaml`、`覆写`、`备份`、`应用范围` 等），点击直达对应页面；
   - **隐私与性能边界**：仅索引静态入口标题与 Tier 1 公开键名，绝不索引节点名、密码、URL 或触发后台配置合成；
   - 无匹配结果时展示温和空态提示，清空搜索恢复完整分组。
3. **体量控制**：
   - 严守门禁红线：`tools.dart`、`tools_settings.dart` 等单个文件 **≤ 500 行**；若使用 `part`，整组累计必须 **≤ 1,000 行**（推荐将 `_ToolIconPainter` 抽为独立无 `part` 文件 `lib/views/tools_icons.dart` 保持极度清爽）。

---

## Task 2：全新「我的修改与 YAML」页面（Tier 3 专业兜底与覆写总控）

新建 `lib/views/config/my_overrides_page.dart`（≤ 450 行）及按需拆分的辅助文件 `lib/views/config/yaml_override_actions.dart`（≤ 300 行）：

1. **顶部栏与范围切换**：
   - 标题：`我的修改与 YAML`；
   - 顶部复用 `ConfigScopeBar`（`当前订阅 · <订阅名>` / `所有订阅`）；
   - 右上角仅在当前范围存在修改（结构化字段或 `yamlPatch`）时显示文字按钮 **`清空覆写`**，点击弹居中确认弹窗（使用 `CommonDialog` + `configDialogActions`），确认后调用 `clearScope` 清空该范围。
2. **分组 1：已修改的设置（结构化覆写清单）**：
   - 展示当前范围下 `configOverrides` 中已修改的每一项（按清晰顺序排列）：
     - 主标题：友好的中文名称（覆盖 SPEC.md 中全部 Tier 1 键，未知键回退为键名本身）；
     - 英文小字副标题：配置键名（如 `dns.nameserver`、`ipv6`、`mode`）；
     - 值预览：简洁人类可读摘要（布尔显示 `开启/关闭`，列表显示项数或首项预览，敏感键如 `authentication`、`secret` 或含 `@` 的字符串严格遮罩为 `••••••`）；
     - 右侧轻量文字按钮 **`恢复`**（单订阅清除该项局部修改，所有订阅清除该项共用覆写），点击即刻生效，由顶部 `SettingsApplyFeedback` 反馈状态；
   - 无修改时显示温和干净的空态说明：
     - 当前订阅：`当前订阅暂无修改，完全跟随原配置。`
     - 所有订阅：`暂无所有订阅共用的覆写设置。`
3. **分组 2：配置源码与高级覆写（在「当前订阅」视图显示）**：
   - **`查看最终生效 YAML`**：只读打开完整最终合成配置（复用项目既有 `EditorPage`，支持 YAML 语法高亮、滚动与复制），让用户完整看清“原订阅 + 自动补全 + 我的修改”后的真实配置；
   - **`查看订阅原文`**：只读打开当前订阅磁盘上的原始 YAML 文件（绝不修改原文），方便用户对照；
   - **`编辑覆写 YAML（高级）`**：
     - 复用 `EditorPage` 编辑当前订阅的 `ProfileOverrideEntry.yamlPatch`（Tier 3 冷门/高级 Mihomo 字段兜底）；
     - 若已存在 `yamlPatch`，该行标题旁亮出 `已修改` 胶囊并支持长按/入口清除；
     - **保存前必须执行离线校验**：
       1. 空白内容视为清除 `yamlPatch`；
       2. 非空内容先经 `parseMihomoSourceConfig` 确认 YAML 语法合法且根为 Map；
       3. 再经 `synthesizeEffectiveConfig` 试合成，若核心已就绪同时调用 `coreController.validateConfigWithData` 校验最终配置；
       4. 校验失败时**绝不保存、留在编辑器**，弹出居中 `CommonDialog` 展示清晰错误信息（避免泄露敏感内容）；校验通过再写入 `configOverridesProvider` 并交由顶部 `SettingsApplyFeedback` 反馈生效结果。
4. **无订阅空态**：未选择订阅时在「当前订阅」给出温和引导（`请先选择订阅，再查看当前订阅的修改与 YAML。`），但切到「所有订阅」仍可正常查看和清理共用覆写。

---

## Task 3：修复「备份与恢复」弹窗说明与实际恢复行为不一致

参考 `origin/beta:lib/services/backup/unified_backup_service.dart` 的 `PreparedRestore` 精简思路（严禁带入无关大改）：

1. 在 `lib/services/backup/unified_backup_service.dart` 增加静态预检方法 `inspect(Uint8List bytes)` 返回 `PreparedRestore`（包含：`subscriptions` 订阅数、`includesSettings` 是否含应用设置、`includesPolicies` 是否含覆写策略），并提供 `restorePrepared(PreparedRestore prepared, {required bool override})`——**同一份解析结果用于预览确认和最终恢复**，不重复读取文件。
2. 在 `lib/views/backup_and_restore.dart` 中：
   - 恢复前先调用 `inspect` 读取归档真实内容，再弹出恢复方式确认弹窗；
   - **彻底删掉**不实的笼统文案 `'如备份包含应用设置，也可能一并恢复。'`；
   - 按 `PreparedRestore` 真实内容精准说明：
     - 仅含订阅（常规导出）：明确告知 *“此备份仅包含 N 份订阅，不会改动本机应用设置。”*
     - 历史旧归档确实含设置：明确告知 *“此备份包含 N 份订阅及应用设置，恢复后将一并应用。”*
   - 保持历史归档原有的合并/覆盖恢复行为不变。

---

## 4. 验收要求（全部满足才准交卷）

1. **新增/更新测试**：
   - `test/views/tools_home_test.dart`：验证工具首页 5 个分组结构、搜索中文/英文键名过滤与清空恢复、空搜索态、不触发副作用；
   - `test/views/my_overrides_page_test.dart`：验证当前订阅与所有订阅切换、结构化单项恢复、整范围清空覆写确认、敏感值遮罩、无订阅切「所有订阅」仍可用、覆写 YAML 语法错误被拦截不落盘、合法覆写 YAML 保存生效、无底部 `SnackBar`、320 dp 窄屏无溢出；
   - `test/services/backup/backup_restore_preview_test.dart`（或补充既有备份测试）：验证纯订阅备份与含设置旧备份的 `PreparedRestore` 判定准确，且确认弹窗文案严格与实际内容一致。
2. **产出 4 张最新组件渲染截图**（临时目录，不提交进 `docs/tools-v2/`）：
   - 工具首页（浅色 384 dp，展示全新分组）
   - 工具首页搜索状态（如搜索 `dns` 或 `ipv6`）
   - 我的修改与 YAML（深色 384 dp，含已修改条目与 YAML 入口）
   - 备份恢复确认弹窗（展示“仅恢复订阅，不改应用设置”的真实预览文案）
3. **打包可装真机的 ARM64 Profile APK** 并给出路径与 SHA-256。
4. **必跑检查命令（全绿才准提交）**：
   ```bash
   python3 scripts/check_tools_v2_guardrails.py
   flutter analyze
   flutter test test/mihomo/ test/settings/ test/views/dns_page_test.dart test/views/tools_home_test.dart test/views/my_overrides_page_test.dart test/services/backup/
   ```

---

## 5. 交卷与停机规则

严禁触碰无关历史文件，严禁新增 Mihomo 补丁，严禁提前改造 M3（网络与 VPN）或 M4（端口）内部页面。
提交并 `git push` 到 `refactor/tools-v2`，输出 **≤ 20 行** 简洁交付摘要（提交 SHA、改动文件与行数、检查结果、截图与 APK 路径），**立即停下，不要开启 M3**。
