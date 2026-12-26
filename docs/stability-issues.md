# SlClash 稳定性与基本功能排查记录

本文档用于集中跟踪 `fix/vpn-stability` 分支上排查出的稳定性问题与基本功能缺陷，记录问题现象、代码定位、四维来源归属、自动化复现状态、实机必测项与后续修复方向。

---

## 排障分支排查与归属记录原则

1. **当前阶段采用「先全量摸底、暂不改业务代码」（选项 A）**：
   - 分批梳理所有面向用户的基本功能入口与常见边界场景；
   - 通过源码核对 + 单元测试 / Widget 测试验证主链路并固化缺陷复现，**不在排查期直接改动 `lib/`、`android/`、`core/` 业务代码**；
   - 待全量摸底或用户拍板优先级后，再统一按优先级修复并翻转复现测试断言。
2. **四维来源归属（每条问题必填）**：
   - **是否继承上游 FlClash**：对照 Go 内核末期基线 `chen08209/FlClash@51e24ef` 核实；
   - **上游 FlClash 是否已修复**：对照上游 `chen08209/FlClash@main`（当前核对至 `3bd22c4`，2026-12-23，含 Rust/Concord 重构后的实现与 Flutter 层改动）核实，标注对应提交或重构结论；
   - **是否继承 Mihomo 内核**：核实是否来自 `MetaCubeX/mihomo` 行为或版本默认值变化；
   - **是否本仓 SlClash 引入 / 放大**：对照本仓 git 历史确认是否为二次改造引入、重命名遗漏或与上游合并时放大。
3. **测试与实机分工**：
   - 凡是纯逻辑、状态流转、表单校验、UI 交互与边界输入，均补齐自动化测试并保持测试套件全绿；
   - 涉及真机相机、系统文件选择器、DeepLink 拉起、VPN/TUN、ROM 后台策略等环节，单独列出「实机必测清单」。

---

## 问题总览

| 编号 | 批次 | 问题摘要 | 严重度 | 归属速览（FlClash 继承 / 上游已修 / Mihomo / SlClash） | 状态 |
| --- | --- | --- | --- | --- | --- |
| [STAB-001](#stab-001-分应用代理模式下浏览网页一段时间后断连) | 专项 | 分应用代理下浏览网页一段时间后断连，清后台重开恢复 | 高 | 多因叠加（部分继承 / 上游 `v0.9.4` 等已修部分 / `mips` 跟随 Mihomo / 少量本仓引入） | 源码调研完成，待实机对照 |
| [STAB-002](#stab-002-自定义覆写规则无法保存-match-且-ruleTarget-为空时触发空指针崩溃) | 批次 1 | 自定义覆写无法新增/保存 `MATCH` 规则，且 `ruleTarget` 为空时直接崩溃 | 高 | 是 / **是**（`main` 已修） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-003](#stab-003-标准覆写附加规则将合法代理组目标误判为无效策略) | 批次 1 | 标准覆写（全局/本订阅附加规则）把代理组目标一律标红为「无效策略」 | 高 | 是（继承 `RuleItem` 判定） / 否（上游改用 `meshOutbounds`） / 否 / 本仓重写 `AddedRuleRow` 时保留 | 已写测试复现，待修复 |
| [STAB-004](#stab-004-自定义覆写快速填充检测条件反转rulesisEmpty) | 批次 1 | 自定义覆写页「快速填充」规则检测条件写反（`rules.isEmpty`） | 中 | 是 / **是**（`main` 重构移除） / 否 / 否 | 已代码确认，待修复 |
| [STAB-005](#stab-005-编辑订阅页校验异常绕过上传后草稿错乱与保存异常未捕获) | 批次 1 | 编辑订阅：YAML 校验异常直接放行、上传文件后编辑打开旧内容、缺文件崩溃、`replaceProfileSource` 异常未捕获 | 高 | 主体继承 / **是**（`main` 重写 `edit.dart`） / 否 / `replaceProfileSource` 未包 `safeRun` 为本仓引入 | 已代码确认，待修复 |
| [STAB-006](#stab-006-订阅表单自动更新间隔允许-0负数编辑态-URL-未裁剪且允许纯空白名称) | 批次 1 | 自动更新间隔接受 `0` / 负数导致永久到期刷新；编辑态 URL 不 `trim` 且名称允许纯空格 | 中 | 间隔<=0 继承 / **是**（`main` 校验 `> 0`） / 否 / URL 裁剪不对称系本仓 `ProfileFormFields` 引入 | 已写测试复现，待修复 |
| [STAB-007](#stab-007-编辑器外部导入无容错且选区菜单在-build-期同步移除-Overlay) | 批次 1 | 编辑器从 URL/文件导入无异常与编码兜底；选区工具栏在 `build` 期同步 `OverlayEntry.remove()` | 中 | 是 / **是**（`main` 替换编辑器框架） / 否 / 否 | 已代码确认，待修复 |
| [STAB-008](#stab-008-自定义覆写图标页与成员增删存在流异常释放后写入及快返丢修改) | 批次 1 | 组图标预览流无 `onError`、防抖回调缺 `mounted` 检查、系统返回丢弃输入；成员增删快速返回丢失 | 中 | 是 / **是**（`main` 重写 `icon.dart` 等） / 否 / 否 | 已代码确认，待修复 |
| [STAB-009](#stab-009-订阅导入导出边界URL-输入框拒绝-clash-链接导出缺-yaml-后缀且未净化文件名) | 批次 1 | URL 导入框拒绝 `clash://install-config` 链接；导出缺 `.yaml` 与文件名净化；`Picker.pickerFile` 用 `.first` | 低-中 | 导出与 URL 框继承 / 部分（`main` 的 `picker` 与 `add.dart` 已改） / 否 / `pickerFile` 的 `.first` 系本仓引入 | 已写测试复现（`clash://`），待修复 |

---

## STAB-001: 分应用代理模式下浏览网页一段时间后断连

- **记录日期**：2026-12-26
- **状态**：源码调研完成，暂不修改，待实机对照锁定主因后统一推进

### 四维来源归属

| 维度 | 结论与依据 |
| --- | --- |
| 继承上游 FlClash | **是（主因 1/2/3/4(FD)/5(底层网络) 均继承自上游 Go 内核时期 FlClash）** |
| 上游 FlClash 是否已修 | **部分已修**：上游 `v0.9.4`（`#2966` / `#3009`）修复了 VPN 启动前核心 socket 保护窗口问题；`107e70b` 在 `VpnService.kt` 中增加了 fake-IP 冲突防护；`1e9955d` 移除了 Doze 期间挂起核心的行为；此外上游后续已迁移至 Rust 内核（`Concord`）。`setHttpProxy` 与分应用路由的 Android 平台固有冲突仍需按场景规避 |
| 继承 Mihomo 内核 | **部分相关**：`tun.stack` 默认切为 `mips` 系跟随 `MetaCubeX/mihomo` `v1.19.35`（提交 `e563286`） |
| 本仓 SlClash 引入 | **局部引入/放大**：本仓 `e563286` 切换默认 `mips` 栈、配置管线默认补全 `fake-ip`、以及 `Core.parseInetSocketAddress` 使用 `createUnresolved` 导致 Android 10+ 进程解析失效（顺带发现，本身不直接致断连） |

### 1. 用户反馈现象与已排除环节

- 多位用户反馈开启**分应用代理（访问控制）**后，浏览网页一段时间会断连；清除后台并重开重连即恢复，循环往复。
- 已排除：分应用配置的保存、JSON/AIDL/Recovery Checkpoint 编解码（[settings_contract.dart](../lib/services/settings/settings_contract.dart)、[VpnOptions.kt](../android/service/src/main/java/com/follow/clash/service/models/VpnOptions.kt)、[VpnRecoveryCheckpoint.kt](../android/service/src/main/java/com/follow/clash/service/VpnRecoveryCheckpoint.kt)）一致；运行中修改会触发 [RemoteService.kt](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt) 重建 VPN。

### 2. 候选根因与代码定位

1. **自身未排除出 VPN + `establish()` 与 `initHook()` 间未保护窗口自环**（[VpnReceipt.kt](../android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)、[core/lib.go](../core/lib.go)）：窗口期内建立的持久出站 socket（QUIC/Hysteria2/TUIC/WG/健康检查）未经过 `VpnService.protect(fd)`，自环后仅杀 `:remote` 进程才能清理。
2. **VPN `setHttpProxy(127.0.0.1:mixed-port)` 默认开启**（[config.dart](../lib/models/config.dart)、[VpnService.kt](../android/service/src/main/java/com/follow/clash/service/VpnService.kt)）：浏览器走系统 HTTP 代理而 DNS/QUIC/`bypassDomain` 走 TUN，与分应用分流隧道组合时易导致连接池僵死。
3. **`allowBypass = true` + 自动补全 `fake-ip` + 分应用隐藏系统组件**（[config_pipeline.dart](../lib/services/mihomo_config/config_pipeline.dart)、[AppPlugin.kt](../android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt)）：白名单模式与国产 ROM 双通道/WLAN+ 叠加时易出现 Fake-IP 与真实 IP 缓存错配。
4. **FD 75% 阈值静默拒连 & 进程解析失效**（[core/platform/limit.go](../core/platform/limit.go)、[Core.kt](../android/core/src/main/java/com/follow/clash/core/Core.kt)）：`ShouldBlockConnection` 达到软限 75% 静默返回 `errBlocked`；`createUnresolved` 使 `getConnectionOwnerUid` 跳过，且 `protect` 与 `resolveProcess` 共用容量 4 的信号量。
5. **默认 `mips` 栈、未调用 `setUnderlyingNetworks`、国产 ROM 后台冻结**（[clash_config.dart](../lib/models/clash_config.dart)、[NetworkObserveModule.kt](../android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt)）。

### 3. 实机分叉排查与修复方向

- 向用户核对：白名单/黑名单、仅浏览器断还是全局断、机型/节点协议、最小恢复动作（杀浏览器 / 重连 VPN / 杀 SlClash）。
- 单变量对照：依次关闭 `system-proxy`、关闭 `allow-bypass`、切 `tun.stack` 为 `gvisor`/`system`、切 DNS 为 `redir-host`，并导出 Beta 运行体检摘要。
- 修复方向：P0 消除未保护窗口并补齐 `errBlocked`/`protect` 可观测性；P1 治理分应用下 `systemProxy`/`allowBypass` 兼容并修复进程解析与信号量隔离。

---

## 批次 1：订阅与配置入口全量基础功能排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：订阅导入（URL / 扫码 / 文件 / DeepLink）、订阅列表操作（切换 / 刷新 / 编辑 / 排序 / 导出 / 删除 / 预览 / 节点展开）、YAML 与脚本编辑器、订阅覆写（标准覆写全局与本订阅规则、脚本库绑定与编辑、自定义覆写代理组与规则）。
- **自动化验证**：
  - 既有相关套件：`test/views/profiles/`、`test/views/editor_renewal_test.dart`、`test/views/subscription_scan_test.dart`（共 136 项通过）；
  - 新增批次 1 基线与复现测试：[test/views/profiles/batch1_profiles_audit_test.dart](../test/views/profiles/batch1_profiles_audit_test.dart)（覆盖基线主链路 + `STAB-002`/`003`/`006`/`009` 自动化复现）。
- **确认主链路正常的部分**：
  - 扫码解析 `SubscriptionLink.parse`（含 `clash://`/`clashmeta://`/`flclash://`、`http`/`https` 签名参数保真、控制字符与非法端口拦截）；
  - `app_links 7.0.0` 在 Android 端 `onListen` 会回放冷启动 `initialLink`，DeepLink 链路无冷启动丢失缺陷；
  - 订阅排序（`mergeProfileOrder` / `reorderProfileList` / `ReorderableProfilesSheet`）在并发新增/删除下保持数据安全；
  - `Rule.parse` 与 `Rule.rawValue` 对常见规则、参数标志与未知 `RAW` 语法保真正常；
  - `PreviewProfileView` 鉴权字段遮罩、失败重试与空配置态正常；
  - 正常配置下的自动更新筛选逻辑（禁用、本地文件、未到期跳过，单条失败不阻断其余订阅）正常；
  - 脚本删除前的跨订阅引用保护（`scriptIsReferenced`）与事务回滚正常。

---

### STAB-002: 自定义覆写规则无法保存 `MATCH` 且 `ruleTarget` 为空时触发空指针崩溃

- **代码定位**：
  - [rule_pickers.dart](../lib/views/profiles/overwrite/custom/rule_pickers.dart#L385-L398)（`_handleSaveRule`）
  - [rule_editor.dart](../lib/views/profiles/overwrite/custom/rule_editor.dart#L146-L149)（`_buildTargetItem`）
  - [clash_config.dart](../lib/models/clash_config.dart#L443-L448)（`RuleExt.realContent`）
- **现象与复现**：
  1. 在「订阅覆写 → 自定义 → 规则」中新增 `MATCH` 规则或编辑已有 `MATCH,DIRECT` 规则时，界面隐藏了内容输入框（`MATCH` 本无内容字段），`rule.realContent` 为 `null`；点击右上角确认保存时，`_handleSaveRule` 无条件校验 `if (rule.realContent?.isNotEmpty != true)`，**必定弹出「内容不能为空」并阻止保存**。
  2. 当某条规则的 `ruleTarget` 为 `null`（例如编辑由 `Rule.parse` 解析出的 `SUB-RULE` 后将规则类型切回 `DOMAIN` / `MATCH`）时，`customOverwriteTargetIsValidProvider(profileId, null)` 返回 `false`，进入 `if (invalid)` 分支并执行 `appLocalizations.invalidPolicy(target!)`，直接抛出 **`Null check operator used on a null value` (`TypeError`)**。
- **自动化复现**：[batch1_profiles_audit_test.dart](../test/views/profiles/batch1_profiles_audit_test.dart) 中 `STAB-002a` 与 `STAB-002b` 已稳定复现。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（`51e24ef:lib/views/profiles/overwrite/custom/rules.dart` L1059 & L558 存在完全相同代码）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4:lib/views/profiles/custom/rules.dart` L611 已改为 `if (rule.ruleAction != RuleAction.MATCH && rule.realContent?.isNotEmpty != true)`，L453 已修复 `target!` 空安全）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**否**

---

### STAB-003: 标准覆写附加规则将合法代理组目标误判为「无效策略」

- **代码定位**：
  - [lib/views/config/rules.dart](../lib/views/config/rules.dart#L260-L268)（`AddedRuleRow.build`）
  - [lib/features/overwrite/rule.dart](../lib/features/overwrite/rule.dart#L382-L403)（`AddOrEditRuleDialog`）
- **现象与复现**：
  - 在「订阅覆写 → 标准 → 全局附加规则 / 本订阅附加规则」中，弹窗允许用户自由填写任意代理组名称作为目标（如 `Proxy`、`节点选择`、`HK`），运行时 Mihomo 也能正常分流；
  - 但列表项 `AddedRuleRow` 仅将 `RuleTarget.routingTargets`（`DIRECT`/`REJECT`/`PASS`/`PASS-RULE`/`REJECT-DROP`）与 `MATCH` 视为有效，**任何指向代理组的规则都会被标红并显示红色警告图标「无效策略」**，误导用户认为规则配置错误。
- **自动化复现**：[batch1_profiles_audit_test.dart](../test/views/profiles/batch1_profiles_audit_test.dart) 中 `STAB-003` 已稳定复现。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（`51e24ef:lib/views/config/rules.dart` 调用 `RuleItem` 未传 `checkInvalidHandler`，导致仅内置目标有效）
  - 上游 FlClash 是否已修：**未完全解决该场景**（`main@3bd22c4:lib/views/config/rules.dart` 仅新增匹配 `meshOutboundsProvider`，未结合当前订阅代理组）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**本仓将 `RuleItem` 重写为 `AddedRuleRow` 并拆分「本订阅附加规则」时延续了该硬编码白名单**

---

### STAB-004: 自定义覆写「快速填充」检测条件反转（`rules.isEmpty`）

- **代码定位**：[lib/views/profiles/overwrite/custom/custom.dart](../lib/views/profiles/overwrite/custom/custom.dart#L53-L63), [L103-L105](../lib/views/profiles/overwrite/custom/custom.dart#L103-L105)
- **现象与复现**：
  - `hasDefaultRules` 误写成 `clashConfig?.rules.isEmpty ?? false`（应为 `isNotEmpty`）。
  - 在 Release 包（`kDebugMode == false`）中：当自定义代理组非空、自定义规则为空且源订阅**有默认规则**时，不会显示「检测到配置数据 / 快速填充」入口；反之源订阅**无默认规则**且自定义规则为空时，却错误弹出「检测到配置数据」。因第 105 行存在 `|| kDebugMode`，Debug 阶段掩盖了此缺陷。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（`51e24ef:lib/views/profiles/overwrite/custom/custom.dart` L55 原样存在 `clashConfig?.rules.isEmpty ?? false`）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4:lib/views/profiles/custom/custom.dart` 已重构自定义覆写流程，移除该逻辑）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**否**

---

### STAB-005: 编辑订阅页校验异常绕过、上传后草稿错乱与保存异常未捕获

- **代码定位**：[lib/views/profiles/edit.dart](../lib/views/profiles/edit.dart#L96), [L119-L134](../lib/views/profiles/edit.dart#L119-L134), [L136-L152](../lib/views/profiles/edit.dart#L136-L152), [L184-L195](../lib/views/profiles/edit.dart#L184-L195), [L213-L220](../lib/views/profiles/edit.dart#L213-L220)
- **现象与复现**：
  1. **校验异常绕过**（L119-L134）：`_handleSaveEdit` 通过 `globalState.safeRun` 调用 `coreController.validateConfigWithData(data)`；若核心 IPC 超时或抛异常，`safeRun` 返回 `null`，而 `if (message?.isNotEmpty == true)` 为 `false`，编辑器直接 `pop(data)` 放行未经校验的 YAML。
  2. **上传文件后点「编辑」覆盖回旧内容**（L184-L195）：`_uploadProfileFile` 更新了 `_fileData`，但未同步更新或清空 `_rawText`。若用户先上传新 YAML 再点「编辑」查看/微调，打开的是磁盘旧文件或先前缓存的 `_rawText`，保存后直接把刚上传的新文件覆盖回旧内容。
  3. **磁盘缺文件空指针**（L136-L152）：若订阅源文件缺失，`_rawText` 为 `null`，`content: _rawText!` 直接崩溃。
  4. **替换源文件失败无错误提示**（L96）：`await profilesAction.replaceProfileSource(profile, _fileData!)` 未包 `safeRun` / `try-catch`，一旦校验或写入抛异常，表单既不弹错也不关闭。
  5. **取消编辑仍触发 `autoApplyProfile()`**（L213-L220）：`dispose()` 无条件触发一次 `autoApplyProfile()`。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（问题 1/2/3/5 均继承自 `51e24ef:lib/views/profiles/edit.dart`）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4:lib/views/profiles/edit.dart` 已重写文件编辑与保存流程，移除了 `_rawText!` 并用 `safeRun` 包装保存；仅 `dispose` 中的 `autoApplyProfile` 上游仍保留）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**问题 4 为本仓引入**（将上游 `saveFile` 替换为 `replaceProfileSource` 时未包裹错误兜底）

---

### STAB-006: 订阅表单自动更新间隔允许 `0`/负数，编辑态 URL 未裁剪且允许纯空白名称

- **代码定位**：
  - [lib/views/profiles/profile_form.dart](../lib/views/profiles/profile_form.dart#L10-L18), [L60-L63](../lib/views/profiles/profile_form.dart#L60-L63), [L83-L96](../lib/views/profiles/profile_form.dart#L83-L96), [L250-L260](../lib/views/profiles/profile_form.dart#L250-L260)
  - [lib/views/profiles/edit.dart](../lib/views/profiles/edit.dart#L71-L73), [L99-L108](../lib/views/profiles/edit.dart#L99-L108)
  - [lib/providers/actions/profile_operations.dart](../lib/providers/actions/profile_operations.dart#L11-L16)
- **现象与复现**：
  1. **间隔允许 `0` / 负数**：校验器仅检查 `int.tryParse(value) == null`，输入 `0` 或 `-5` 均通过校验并保存为 `Duration.zero` / 负时长；在 `runAutoProfileRefreshLoop` 中 `lastUpdateDate.add(autoUpdateDuration).isBeforeNow` 恒为 `true`，导致每次 20 分钟定时轮询与每次回到前台都强制重下订阅。
  2. **编辑态校验与保存不一致**：`ProfileFormFields` 仅在导入态（`onImport != null`）对 URL 执行 `trim()`；在编辑态粘贴带**前导空白**的 URL 会报非法 URL（而导入态正常通过），带**尾随空白**的 URL 则会通过 `Uri.tryParse` 校验并原样未裁剪保存；`_labelController.text` 同样未 `trim()`，且名称仅判断 `value.isEmpty`，纯空格（如 `'   '`）可通过校验。
  3. **修改 URL 失败后静默丢弃同页修改**：`EditProfileView` 修改 URL 后立即 `pop()` 并异步刷新，若新 URL 下载失败，用户同次修改的名称与自动更新配置一并丢失。
- **自动化复现**：[batch1_profiles_audit_test.dart](../test/views/profiles/batch1_profiles_audit_test.dart) 中 `STAB-006a`、`STAB-006b` 已稳定复现。
- **四维来源归属**：
  - 继承上游 FlClash：**部分继承**（间隔未校验 `> 0`、纯空白名称、改 URL 异步刷新均继承自 `51e24ef:lib/views/profiles/edit.dart`）
  - 上游 FlClash 是否已修：**是（间隔问题已修）**（`main@3bd22c4:lib/views/profiles/edit.dart` L122 & L178 已校验 `(int.tryParse(interval) ?? 0) <= 0`）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**导入态与编辑态 URL `trim()` 行为不对称系本仓抽取 `ProfileFormFields` 时引入**

---

### STAB-007: 编辑器外部导入无容错，且选区菜单在 `build` 期同步移除 `Overlay`

- **代码定位**：
  - [lib/pages/editor.dart](../lib/pages/editor.dart#L132-L164)（`_handleImportFormFile` / `_handleImportFormUrl`）
  - [lib/pages/editor_menu.dart](../lib/pages/editor_menu.dart#L62-L70)（`ContextMenuControllerImpl.show`）
- **现象与复现**：
  1. 在脚本编辑器使用右上角「外部获取 → 从 URL 导入 / 从文件导入」时：
     - 从文件导入直接 `utf8.decode(...)` 无 `try/catch`，选择非 UTF-8（如 GBK 或二进制）文件直接抛未捕获 `FormatException`；
     - 从 URL 导入未 `trim()`，且 `await request.getTextResponseForUrl(url)` 无 `try/catch` 与加载态，网络超时或 HTTP 4xx/5xx 静默抛未捕获 `DioException`，无任何错误提示。
  2. `ContextMenuControllerImpl` 在 `OverlayEntry.builder` 的 `ValueListenableBuilder.builder` 内同步调用 `_removeOverLayEntry()`（`_overlayEntry?.remove()`），在只读态空选区或取消选中时于 build 阶段修改 Overlay，易触发 Flutter 框架构建期异常。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（三处均原样继承自 `51e24ef:lib/pages/editor.dart`）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4:lib/pages/editor.dart` 已替换为 `CodeForgeDocument` 编辑器架构，移除了上述旧实现）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**否**

---

### STAB-008: 自定义覆写图标页与成员增删存在流异常、释放后写入及快返丢修改

- **代码定位**：
  - [lib/views/profiles/overwrite/custom/icon.dart](../lib/views/profiles/overwrite/custom/icon.dart#L55-L60), [L104-L135](../lib/views/profiles/overwrite/custom/icon.dart#L104-L135), [L187-L189](../lib/views/profiles/overwrite/custom/icon.dart#L187-L189)
  - [lib/views/profiles/overwrite/custom/add_proxies.dart](../lib/views/profiles/overwrite/custom/add_proxies.dart#L41-L55)、[proxies.dart](../lib/views/profiles/overwrite/custom/proxies.dart#L52-L65)、[proxy_providers.dart](../lib/views/profiles/overwrite/custom/proxy_providers.dart#L51-L70)
- **现象与复现**：
  1. 组图标编辑页（`IconEditView`）：
     - `DefaultCacheManager().getFileStream(text).listen(...)` 未传 `onError`，输入不可达或 404 的图标 URL 时抛出未捕获异步流异常；
     - 输入框防抖回调 `_handleInputRealChange` 未检查 `mounted`，输入后立即返回会向已 `dispose` 的 `_recordsNotifier` / `_state` 写入，触发 `used after being disposed` 异常；`_IconEditStateNotifier` 动画反转回调同样缺少释放保护；
     - 点击 AppBar 返回箭头会 `pop(_srcController.text)` 保存图标，而按 Android 系统返回键走 `_handlePop -> state.pop()` 返回 `null`，**静默丢弃用户刚输入的图标 URL**。
  2. 代理组成员 / 代理集增删页（`AddProxiesView` / `EditProxiesView` / `EditProxyProvidersView`）：增删依赖延迟防抖写入 `proxyGroupProvider`，且回调内判断 `if (!ref.context.mounted) return;`；用户点完 `+` 或 `-` 后立即按返回键（动画耗时内），修改会被静默丢弃。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（全部原样继承自 `51e24ef` 的 `overwrite/custom/`）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4:lib/views/profiles/custom/icon.dart` 等已重写为 `IconPickerView` 和新的成员选择架构）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**否**

---

### STAB-009: 订阅导入导出边界（URL 框拒绝 `clash://`、导出缺 `.yaml` 与文件名净化、`pickerFile` 空列表风险）

- **代码定位**：
  - [lib/views/profiles/profile_form.dart](../lib/views/profiles/profile_form.dart#L83-L96) & [lib/common/string.dart](../lib/common/string.dart#L8-L15)
  - [lib/views/profiles/profile_list.dart](../lib/views/profiles/profile_list.dart#L99-L113)
  - [lib/common/picker.dart](../lib/common/picker.dart#L10-L17)
- **现象与复现**：
  1. **URL 导入表单拒绝 `clash://install-config?...`**：扫码和 DeepLink 均使用 `SubscriptionLink.parse()` 支持 `clash://`/`clashmeta://`/`flclash://` 一键导入链接，但用户从机场复制同一链接粘贴进「URL 导入」输入框时，`ProfileFormFields` 仅校验 `text.isUrl`（仅允许 `http`/`https`/`ftp`，且 `ftp` 实际无法由 Dio 拉取）导致直接报错拒绝。
  2. **导出订阅缺后缀且未净化文件名**：`_handleExportFile` 直接传 `profile.realLabel` 给 `picker.saveFile`，未补 `.yaml` 扩展名、未过滤名称中的 `/` 等非法路径字符，且在 UI 线程同步调用 `mFile.readAsBytesSync()`。
  3. **`Picker.pickerFile` 直接取 `.first`**：`filePickerResult?.files.first` 在平台返回空 `files` 列表时会抛 `StateError`（应使用 `.firstOrNull`）。
- **自动化复现**：[batch1_profiles_audit_test.dart](../test/views/profiles/batch1_profiles_audit_test.dart) 中 `STAB-009` 已复现 URL 表单拒绝合法 `clash://` 链接。
- **四维来源归属**：
  - 继承上游 FlClash：**部分继承**（导出直接传 `realLabel` + `readAsBytesSync()`、URL 框用 `isUrl` 继承自 `51e24ef`）
  - 上游 FlClash 是否已修：**部分已修**（`main@3bd22c4` 中 `picker.dart` 改用 `FilePicker.pickFile`，`add.dart` 放宽了 `isShareLink`；但 `profiles.dart` 导出仍为 `realLabel` + `readAsBytesSync()`）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**`pickerFile` 中的 `files.first` 系本仓引入**

---

### 批次 1 实机必测清单（Android 真机）

1. **相机扫码与相册识图**：冷启相机权限拒绝后再授予、连续扫无效码后扫有效 `clash://` 与纯 `https://` 二维码、相册选无二维码图片与有效二维码图片。
2. **DeepLink 一键导入**：从浏览器点击 `clash://install-config?url=...&name=...` 分别测试**冷启动**与**热启动（App 在后台）**是否稳定弹出导入确认弹窗并完成导入。
3. **本地文件导入与导出**：通过 Android SAF 选择 `.yaml`/`.yml`/大文件导入；对名称含中文、空格或 `/` 的订阅执行「导出文件」，确认文件管理器中文件名与扩展名正常且内容完整。
4. **订阅编辑与在线更新**：真机上修改有效 URL、修改为无效/断网 URL 观察错误提示与列表状态；点击「手动更新全部」与单条更新确认无并发卡死。
5. **自定义覆写与脚本覆写端到端生效**：真机启用脚本覆写（验证 QuickJS 执行）与自定义覆写（新增代理组/规则后点「预览」与实际启动 VPN），核实代理页节点组确实按覆写生效。
