# SlClash Tools v2 · 开发宪章（CHARTER）

> 本文件是 `refactor/tools-v2` 分支的**最高约束**。所有参与施工的 Agent 与子代理在写第一行代码前必须完整阅读，并严格遵守。

## 1. 我们在做什么（Goals）

从 `v2.2.8`（`c4532bdc`）干净基线出发，重塑 SlClash 的**运行配置管道与工具页**：

1. **所见即所得**：完整订阅尊重原意，不开启覆写也能直接看到订阅真实生效的配置；简陋订阅直观展示 App/内核自动补全了哪些项。
2. **无损、最小范围、可逆**：默认只改当前订阅，按需切到全局白名单；绝不改写订阅原文；订阅刷新后局部微调继续保留，随时一键恢复跟随。
3. **现代消费级手感**：工具页是唯一的设置总控中心，按用户心智分组；高频操作 1–2 步直达，审美简洁克制、文案说人话。
4. **单人可长期维护**：单一真相源、小文件低耦合、**零新增 Mihomo 内核补丁**。

## 2. 明确不做什么（Non-Goals）

以下方向**明令禁止**：

- ❌ **禁止全量 Schema 自动表单**：不为 Mihomo 全部 1,261 条字段生成静态 Schema 或通用 KV 表单。Tier 1 以外的冷门/高级字段统一交给「生效 YAML 预览 + 覆写 YAML 编辑（带离线校验）」。
- ❌ **禁止多租户级凭据全局分发**：敏感项（密码、密钥、节点/监听凭据、认证名单）**天生仅归单订阅**，禁止进入全局覆写，从规则上杜绝跨订阅泄漏，不再维护 `restricted/<owner>` 复杂状态机。
- ❌ **禁止展示 Android 不生效字段**：`iptables`、`external-controller-pipe`、`external-controller-unix`、`external-ui*`、`global-client-fingerprint`、`geo-auto-update`、`redir-port`、`tproxy-port`、`clash-for-android` 等不进入常规 UI（原文中无损保留）。
- ❌ **禁止新旧双轨长期并存**：每迁移完成一个模块，当场清理对应旧页面、旧 Provider 桥接和僵尸入口。
- ❌ **禁止跨模块偷跑与无人值守马拉松**：每次只执行当前签发的 1 个模块工单，完成验证与推送后立即停止，等待架构师卡口 Review 与用户真机确认。

## 3. 量化硬红线（由门禁脚本自动检查）

每次提交前必须执行 `python3 scripts/check_tools_v2_guardrails.py`，全部通过方可提交：

| 红线 | 硬性要求 |
|---|---|
| Mihomo 补丁 | 严格锁定 `v2.2.8` 原有 10 个 `.patch` 文件，**新增 = 0** |
| 单文件体量 | 本轮新增或重构的 Dart 文件（`lib/services/mihomo_config/`、`lib/views/config/`、`lib/views/tools*.dart`）单文件 **≤ 500 行** |
| 禁止神类 | 禁止用 `part` 拼接超过 **1,000 行**的单一巨型 State / Widget 类 |
| 交互步数 | Tier 1 布尔开关 **1 步生效**（行内 `Switch`）；枚举/输入 **≤ 2 步完成**（轻弹窗/底部表单） |
| 术语黑名单 | 主界面与常规提示文案禁用：`规范化`、`回读`、`基线`、`重放`、`试算`、`固定原值`、`核对依据`、`兜底规则` |
| 文档清洁 | `docs/tools-v2/` 不超过 12 个精炼 Markdown 文件且总计 ≤ 512 KB；禁止引入 `docs/runtime-audit/`、PDF 或 ZIP |

## 4. `origin/beta`（7370）参考矿山边界

旧 `beta` 分支仅作只读参考，严格执行白名单隔离：

- **允许定向参考/摘取**：`VpnReceipt.kt` + `vpn_receipt.dart`、备份恢复文案修正、工具首页 R40 分组视觉细节、极简订阅无规则识别思路、轻量只读白名单回读思路。
- **严禁引入（门禁直接拦截）**：`runtime_schema.dart`、`runtime_view.dart`、`runtime_fields.dart`、`runtime_controls.dart`、`runtime_edits.dart`、`runtime_protocol_editor.dart`、`tool/runtime_consumers/`、`docs/runtime-audit/` 以及 7370 新增的任何 Mihomo `.patch` 文件。

## 5. 协作与卡口机制

- **架构师（Neon）**：制定本宪章、规格与单模块工单，并在每个模块完成后直接检查真实 `git diff`、文件体量、门禁与渲染截图。
- **施工总包（Codex）**：严格按当前模块工单编码、补测、清理旧码、跑门禁并推送；如需拆分内部子代理，所有子代理同样受本宪章约束。
- **产品老板（User）**：每模块 3 分钟真机黄金路径拍板，通过后方签发下一模块工单。
