# M5 工单：代理与分流扁平化 + 流量与规则 + 订阅覆写迁移

> 所属分支：`refactor/tools-v2`（基于 M4.5 提交 `c4e56387`）  
> 前置依据：[CHARTER.md](../CHARTER.md)、[SPEC.md](../SPEC.md)  
> 视觉与交互标杆：`lib/views/config/config_scope_page.dart`、`config_field_tile.dart`、`config_dialogs.dart`（M1.5 / M3.5 / M4.5 已定版）。  
> **严格单模块停步**：完成 M5 全部功能、旧代码清理、测试、4 张组件截图与 ARM64 Profile APK 构建并推送后立刻停止，**严禁**提前开启 M6。

---

## 本模块目标

1. **Task 1（扁平化工具首页「代理与分流」+ 删除旧 `AdvancedConfigView` + 移走配置页订阅 `more → 覆写`）**：
   - 彻底消灭多余二级套娃菜单与重复的「访问控制」入口；
   - 将配置页每个订阅 `more` 菜单中的「覆写（`OverwriteView`）」彻底移走，统一收敛到工具首页「代理与分流」。
2. **Task 2（全新「流量与规则」页 `TrafficRulesPage` + `mode` 单源真相与首页同步）**：
   - 统一代理模式（`mode`）的单一真相源，修复仪表盘切 `全局 / 规则 / 直连` 与 `ConfigPipeline` 失步的隐患（保持 Dashboard 视觉 100% 不变）；
   - 落地极简无规则订阅（`effective.isMinimalNoRules`）引导卡，支持一键可撤销补齐 `MATCH,<出口>` 规则（永不改写订阅原文）；
   - 提供当前订阅生效「分流规则」只读搜索查看与「规则集（`rule-providers`）」脱敏概览。
3. **Task 3（验证、截图与 APK 交付）**。

---

## Task 1：代理与分流扁平化 + 移走配置页 `more → 覆写`

### 1.1 彻底移走配置页订阅 `more` 菜单中的「覆写」
- 修改 `lib/views/profiles/profiles.dart`：
  - 移除 `_ProfileActionButton` 中的 `onOverride` 参数与 `appLocalizations.override` 菜单项（约 2327、2338、2368–2369 行）；
  - 移除两处 `_handlePushGenProfilePage` 方法与 `onOverride` 回调（约 1954–1956、1991–1993、2181–2183、2260–2265 行）及不再使用的 `overwrite.dart` import。
  - **保持**订阅卡片的其余全部菜单项（编辑 / 预览 / 同步 / 复制链接 / 导出 / 删除）与视觉样式完全不变。

### 1.2 扁平化 `lib/views/tools.dart`「代理与分流」分组并删除旧 `AdvancedConfigView`
- 在 `lib/views/tools.dart` 中，将「代理与分流」分组升级为 **5 个清爽平铺的一级入口**（同时在 `lib/views/tools_icons.dart` 配齐简洁一致的线性图标，并同步更新 `_destination` 与 `_keywords` 搜索映射）：
  1. **`流量与规则`** — **`模式 · 分流规则 · 规则集`**（英文：`Traffic & rules` / `Mode · Rules · Rule sets`）→ 打开新 `const TrafficRulesPage()`
  2. **`订阅覆写`** — **`标准规则 · 自定义组 · 绑定脚本`**（英文：`Profile overrides` / `Rules · Groups · Script`）→ 打开 `const ProfileOverwritePage()`（一个轻量入口包装，≤ 40 行：若当前已选订阅则直接渲染 `OverwriteView(profileId: profile.id)`；若当前未选订阅则渲染 `CommonScaffold(title: '订阅覆写', body: NullStatus(... '请先在配置页选择订阅'))`；同时确保已有 `OverwriteView` 的全部标准规则/自定义策略组与规则/脚本绑定功能 100% 可用）
  3. **`附加规则`** — **`全局共用附加规则`**（英文：`Added rules` / `Shared rules for all profiles`）→ 直接打开既有 `const AddedRulesView()`
  4. **`覆写脚本`** — **`管理 JS 覆写脚本`**（英文：`Override scripts` / `Manage JS override scripts`）→ 直接打开既有 `const ScriptsView()`
  5. **`高级设置`** — **`内核参数 · 配置 YAML`**（英文：`Advanced` / `Core options · Config YAML`）→ 既有 `const AdvancedPage()`（文案顺手把旧 `覆写 YAML` 更新为更准确的 `配置 YAML`）
- **删除旧文件**：
  - 删除 `lib/views/config/advanced.dart`（59 行，彻底消除重复的「访问控制」入口与旧二级菜单）。
  - 清理 `test/views/settings_groups_test.dart`（如已无 `AdvancedConfigView` 用例则更新或删除）与 `lib/views/views.dart` 中的 `advanced.dart` 导出（若有）。
  - 更新 `test/views/tools_home_test.dart` 与 `test/views/tools_settings_test.dart` 验证 5 项平铺展示、点击跳转、无重复「访问控制」，以及搜 `mode` / `rules` / `rule-providers` / `脚本` / `附加规则` / `订阅覆写` 均精确命中对应一级入口。

---

## Task 2：全新「流量与规则」页（`traffic_rules_page.dart` + `traffic_rules_views.dart`）

新建文件（每个严格 **≤ 450 行**，不拆超长 `part`）：
- `lib/views/config/traffic_rules_page.dart`
- `lib/views/config/traffic_rules_views.dart`（生效规则只读搜索页/弹层、规则集脱敏详情弹窗、极简订阅默认出口选择弹窗）

### 2.1 `mode` 单源真相与首页（Dashboard）实时同步
- **问题背景**：目前 Dashboard（`surge_dashboard_hero.dart`、`overview_blocks.dart`、`outbound_mode.dart`）与 `providers/state.dart` 读写 `patchClashConfigProvider.mode`，而 `ConfigPipeline` 对显式写了 `mode: rule` 的订阅不会用 `patchClashConfig.mode` 覆盖，且若 `TrafficRulesPage` 写 `configOverrides['mode']`，两边会失步。
- **统一方案（零 Dashboard 视觉改动）**：
  1. 在 `lib/services/mihomo_config/config_overrides.dart` 的 `_validStructuredField` 中补充：
     - `'mode' => const {'rule', 'global', 'direct'}.contains(value)`
     - `'rules' => value is List && value.every((item) => item is String && item.trim().isNotEmpty)`（仅单订阅，**不加入 `globalAllowedKeys`**！）
  2. 提供轻量 `effectiveModeProvider`（在 `lib/providers/state.dart` 或 `providers/config.dart`）：按当前生效优先级解析 `Mode`：当前订阅 `configOverrides.profiles[scope]?.fields['mode']` → `configOverrides.global['mode']` → `effectiveConfigProvider` 中的 `mode`（若已就绪）→ 回退 `patchClashConfigProvider.mode`。
  3. 更新 `lib/providers/action.dart` 的 `changeMode(Mode mode)`：
     - 保持 Dashboard 点击 `规则 / 全局 / 直连` 立刻生效且跨重启持久：将 `configOverridesProvider` 中当前活跃作用域冲突的局部 `mode` 覆写清除（若存在），并将 `global['mode'] = mode.name` 写入一次原子更新（同时保持 `GLOBAL` 策略组选中和 `checkIpNumProvider` 行为不变）；
     - 同步检查 `lib/services/settings/settings_contract.dart`：`configOverrides` 仅变更 `mode` 等热字段时能顺利应用且无双重提示。
  4. 让 `surge_dashboard_hero.dart`、`overview_blocks.dart`、`outbound_mode.dart`、`providers/state.dart`（`modeProvider`）读取 `effectiveModeProvider`，**保证 Dashboard 视觉与布局 100% 不变**，且在 Dashboard 切模式与在 `TrafficRulesPage` 切模式两边实时一致！

### 2.2 `TrafficRulesPage` 结构（严格复用 `ConfigScopePage` 与 M1.5/M4.5 标杆样式）
- 顶部栏：标题 `流量与规则`（`Traffic & rules`）；右侧：有当前订阅时显示 `YAML`（仅输出 `mode`、`rules` 前 50 条摘要或完整列表、`rule-providers` **脱敏掉 `url` 路径/参数/凭据，仅保留协议+域名**）+ `清空覆写`（当前作用范围存在 `mode` 或 `rules` 覆写时显示）。
- 顶部 `ConfigScopeBar`（`当前订阅 · <订阅名>` | `所有订阅`；无订阅时自动展示 `所有订阅` 视图）。
- **分组 1：代理模式**（`当前订阅` 与 `所有订阅` 均显示）：
  - **代理模式**（`mode`）：卡片内直接放清爽的 3 段 `SurgeSegmentedControl<String>`（`规则` `rule` / `全局` `global` / `直连` `direct`），上方配简短标题行 + 第二行英文副标题行首来源胶囊（`[已修改] mode` / `[共用设置] mode`，复用 `ConfigSourceBadge`，与 M4.5 全页对齐），并支持一键恢复原值/清除覆写（长按或在有覆写时提供轻量文字按钮）。
- **分组 2（仅 `当前订阅` 且 `effective.isMinimalNoRules == true` 时显示）：无规则直连引导卡**：
  - 温和现代提示卡片（复用 `SurgeCard` 风格，不用刺眼红框、不用禁用黑话）：
    - 标题：`当前订阅没有分流规则`
    - 说明：`规则模式下缺少分流规则时，流量可能不会按预期走代理。可为当前订阅添加一条可随时撤销的默认出口规则（不修改订阅原文）。`
    - 操作按钮：**`添加默认出口`** → 点击弹出居中磨砂 `ConfigOptionDialog<String>`，选项从当前生效配置 `proxy-groups` 名称列表中提取（并附 `DIRECT` 兜底，无策略组时提供 `PROXY` / `DIRECT`），选中后向当前订阅结构化覆写写入 `rules: ['MATCH,<target>']`；
    - 生效后引导卡自动收起，「生效规则」行出现 `1 条` 与 `[已修改]` 胶囊，用户随时可长按或点「清空覆写」一键撤销恢复原值！
- **分组 3（仅 `当前订阅` 显示）：规则与规则集**：
  - **生效分流规则**（`rules`）：
    - `ConfigSelectTile`：副标题 `rules` + 前 1–2 条预览（如 `MATCH,PROXY`），右侧显示 `N 条` 或 `未配置`，有 `rules` 覆写时显示 `已修改` 胶囊并支持长按恢复原值。
    - 点击打开只读 `EffectiveRulesPage`（带顶部搜索框按关键字/目标快速过滤全部生效规则 + 行号，支持复制单条，大规则集用 `ListView.builder` 流畅滚动不卡顿）。
  - **规则集（Rule Providers）**（`rule-providers`）：
    - `ConfigSelectTile`：副标题 `rule-providers` + 名称预览，右侧显示 `N 个` 或 `未配置`。
    - 点击弹出居中磨砂 `CommonDialog` 展示每个规则集的名称、类型（`http` / `file` / `inline`）、行为（`domain` / `ipcidr` / `classical`）与脱敏来源域名（仅 `scheme://host`，**严禁暴露带 token/路径的完整 URL**）。

---

## Task 3：验证、截图与交付标准

### 自动化测试（新增 `test/views/traffic_rules_page_test.dart` + 更新既有测试）
必须覆盖：
1. **配置页移除 `more → 覆写`**：验证 `profiles.dart` 的 `_ProfileActionButton` 不再渲染「覆写」菜单项，且保留编辑/预览/同步/复制/导出/删除。
2. **工具首页扁平化**：验证「代理与分流」直接平铺 `流量与规则 / 订阅覆写 / 附加规则 / 覆写脚本 / 高级设置` 5 项，无重复「访问控制」，旧 `AdvancedConfigView` 已删除；点击 `订阅覆写` 在有订阅时进入 `OverwriteView`、无订阅时显示温和空态提示。
3. **代理模式同步**：
   - 在 `TrafficRulesPage` 切换 `规则 / 全局 / 直连`（`当前订阅` 与 `所有订阅` 双视图 + 改回原值自动清除 `已修改`）；
   - `changeMode` 更新 `effectiveModeProvider` 且与 Dashboard/重启后 `ConfigPipeline` 一致。
4. **极简无规则订阅引导**：
   - 完整订阅（有规则）不显示引导卡；
   - 极简订阅（`mode: rule` 且 `rules: []`）显示引导卡 → 点「添加默认出口」居中选择策略组 → 写入当前订阅 `rules: ['MATCH,<group>']`（不改写订阅原文）→ 引导卡消失、显示 `1 条` 与 `已修改` → 恢复原值后重新回到无规则状态。
5. **生效规则与规则集脱敏**：
   - 点开「生效分流规则」可搜索过滤；
   - 点开「规则集」与右上角 `YAML` 时，`rule-providers` 中的 `url` 路径/查询参数/token 全部脱敏，绝不泄露明文凭据；
   - 320 dp 窄屏 & 深浅色无溢出、零底部 `SnackBar`、零底部 sheet。

### 必跑检查清单
1. `python3 scripts/check_tools_v2_guardrails.py`（10/10 基线 Mihomo 补丁零新增、作用域内单文件 ≤ 500 行、零禁用 UI 黑话）
2. `flutter analyze`（零错误零警告）
3. 全套相关单测与组件测试通过（含 `traffic_rules_page_test.dart`、`tools_home_test.dart`、`tools_settings_test.dart`、`overwrite_renewal_test.dart`、`config_pipeline_test.dart`、`settings_ui_test.dart` 及受影响的 profiles / dashboard 测试）
4. 生成 **4 张组件截图**并独立视觉复审：
   - `m5_tools_home.png`（工具首页：扁平化 5 项「代理与分流」）
   - `m5_traffic_complete.png`（流量与规则 · 完整订阅）
   - `m5_traffic_minimal_guide.png`（流量与规则 · 极简无规则订阅顶部引导卡）
   - `m5_rules_list.png`（生效分流规则只读搜索页）
5. 构建 **ARM64 Profile APK**（校验签名、ABI、16 KB 对齐），提交并推送至 `origin/refactor/tools-v2`，**停在 M5 等待主审与真机验收，严禁提前开启 M6**。
