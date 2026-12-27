# SlClash 稳定性与基本功能排查记录

本文档集中跟踪 `fix/vpn-stability` 分支上批次 1 ~ 4 的基础功能排查（`STAB-001`~`STAB-025`）；批次 5 ~ 9 见 [stability-issues-deep.md](stability-issues-deep.md)，批次 10 ~ 12 核心主链路见 [stability-issues-core-pipeline.md](stability-issues-core-pipeline.md)。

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
| [STAB-010](#stab-010-代理集与规则集更新未传-showLoading-导致无加载态不锁按钮且-updatingKey-跨类型冲突) | 批次 2 | 更新代理集/规则集未传 `showLoading: true`，加载动画永远不转且允许重复并发点击；`updatingKey` 跨 Proxy/Rule 冲突；仅 File 时仍显同步按钮 | **高** | 是 / **是**（`main` 已传 `showLoading: true`） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-011](#stab-011-日志同秒条目-Key-重复且正式版多选日志级别筛选恒为空) | 批次 2 | `LogItem` 用秒级 `Key(log.dateTime)` 导致同秒多条日志 Key 重复；非 Beta 正式版多选 2 个日志级别筛选必返回空列表 | **高** | 是 / **是**（`main` 移除 `Key(log.dateTime)` 并重构筛选） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-012](#stab-012-连接页关闭全部未-await-单条关闭缺容错与刷新丢帧且-IP-搜索未裁剪空白) | 批次 2 | 连接页「关闭全部」未 `await closeConnections()` 即刷列表；单条断连缺异常兜底且轮询中会跳过强刷；搜索目标 IP 未 `trim()` | 中 | 主体继承 / 部分重构 / 否 / `force` 强刷受 `_isUpdating` 拦截系本仓引入 | 已写测试复现（IP 搜索），待修复 |
| [STAB-013](#stab-013-批量测速-batch100-实际全并发测速锁缺-finally-及仪表盘节点弹窗状态静态快照) | 批次 2 | `delayTest` 先 `.map().toList()` 立即全量启动使 `.batch(100)` 失效；分组/弹窗测速缺 `try/finally` 异常永久锁死；仪表盘节点弹窗持静态快照 | 中 | `delayTest` 与 `isLock` 继承 / **是**（`main` 重构测速） / 否（Go `mBatch(50)` 兜底） / 仪表盘节点弹窗快照系本仓引入 | 已写测试复现，待修复 |
| [STAB-014](#stab-014-代理列表偏移跨源索引风险仪表盘选择器静态快照与出口卡片英文环境显示中文) | 批次 2 | 代理页 `_getGroupOffset` 跨源索引无越界保护；仪表盘订阅/代理组弹窗持静态快照；出口卡片 `exitCountryName` 在英文界面仍显示中文 | 低-中 | `_getGroupOffset` 继承 / **是**（`main` 移除 `_headerOffset`） / 否 / 仪表盘弹窗与出口卡片系本仓引入 | 已写测试复现（出口卡片），待修复 |
| [STAB-015](#stab-015-分应用代理搜索区分大小写且未去空白首字母大写搜不到任何应用) | 批次 3 | 分应用访问控制搜索用 `label.toLowerCase().contains(query)` 而未对 `query` 转小写或 `trim()`，安卓键盘默认首字母大写搜不到任何应用 | **高** | 是 / **是**（`main` 改用 `SearchQuery.whereMatches`） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-016](#stab-016-分应用剪贴板导入未清洗回车与空行污染列表并触发异常隐藏计数) | 批次 3 | 剪贴板导入直接 `split('\n')` 未去 `\r`/空白/空行，污染已选列表并抬高「隐藏已选」计数；导出未 `await` 且无反馈 | 中-高 | 是 / **是**（`main` 新增 `_parsePackageNames` 校验） / 否 / 本仓 `preserveAccessSelection` 放大（不再保存时裁切） | 已写测试复现，待修复 |
| [STAB-017](#stab-017-分应用关闭态下全选悬浮按钮仍可点击改写列表且智能选择缺释放保护) | 批次 3 | 关闭分应用开关时列表虽置灰，但底部「全选」按钮仍可点并改写列表；`_intelligentSelected` 缺 `mounted` 检查且返回空时覆写原列表 | 中 | 是 / **是**（`main` 按 `enable` 门控并补 `mounted` 与隐藏保留） / 否 / 否 | 已写测试复现（关闭态全选），待修复 |
| [STAB-018](#stab-018-Geo-资源编辑链接缺失恢复默认按钮未裁剪空白且空提交静默无提示) | 批次 3 | `UpdateGeoUrlFormDialog` 传入 `defaultValue` 却未渲染重置按钮；未 `trim()` 导致带空格链接弹原始 `Invalid url`；空提交静默无校验提示 | 中 | **否**（`51e24ef` 用 `InputDialog` 正常） / ➖ 上游正常（`main` 仍用 `InputDialog`） / 否 / **本仓 UI 改版引入** | 已写测试复现，待修复 |
| [STAB-019](#stab-019-Geo-资源更新期间其余同步入口未禁用点击即弹原始-StateError) | 批次 3 | 任一 Geo 资源更新中，顶栏「全部同步」与其他行同步按钮仍可点，点击即抛未本地化的 `Bad state: Resource update in progress` | 中 | **否**（本仓自研串行更新器） / ➖ 不适用 / 否 / **本仓引入** | 已写测试复现，待修复 |
| [STAB-020](#stab-020-DNS-设置页与通用配置列表映射弹窗硬编码中文英文环境未本地化) | 批次 3 | `DnsPage`/`DnsEditors` 与 `ConfigListDialog`/`ConfigMapDialog` 全量硬编码中文，英文模式下与同批其他配置页明显割裂 | 低-中 | **否**（本仓重写配置页） / ➖ 不适用 / 否 / **本仓引入** | 已写测试复现，待修复 |
| [STAB-021](#stab-021-主题页字体缩放滑块未钳位恢复旧版或-FlClash-备份直接崩溃) | 批次 4 | 本仓将 `TextScale` 滑块收窄至 `[0.9, 1.2]`（上游为 `[0.8, 1.4]`）但未对 `scale` 钳位，升级或恢复旧备份打开主题页即触发 `Slider` `AssertionError` 崩溃 | **高** | 部分继承（`51e24ef` 亦未钳位） / **是**（`main` 移除旧 `Slider`） / 否 / **本仓收窄范围放大为必现崩溃** | 已写测试复现，待修复 |
| [STAB-022](#stab-022-恢复出厂设置与清除数据未取消防抖持久化定时器退出前可能回写配置) | 批次 4 | `StoreAction.handleClear()` 先 `_resetConfigState()` 触发 600ms/1s 防抖保存且未 `debouncer.cancel`，退出耗时时可能把配置与共享状态回写磁盘 | 中-高 | 部分继承（`51e24ef` 未取消防抖） / 否 / 否 / **本仓 `_resetConfigState()` 主动触发防抖放大** | 已写测试复现，待修复 |
| [STAB-023](#stab-023-WebDAV-表单未裁剪空白且允许纯空格凭据本地恢复选文件缺异常保护) | 批次 4 | `WebDAVFormDialog` 前导空格 URL 报错、尾随空格 URL 与纯空格账密直接入库；本地恢复 `pickerFile` 未包 `safeRun`；连接失败同页不可重试 | 中 | 是（`51e24ef` 一致） / **否**（`main` 仍未 `trim` 与捕获） / 否 / 否 | 已写测试复现，待修复 |
| [STAB-024](#stab-024-开发者清理缓存无加载提示与异常兜底且跨-Isolate-传懒迭代器) | 批次 4 | `DeveloperView._pruneCache` 直接调 `shakingStore()` 无进度/反馈/异常捕获，`shakingStore` 传懒迭代器给 `compute`；`_logsTest` 瞬发 1000 条同秒日志无提示 | 中 | 是（`51e24ef` 一致） / **否**（`main` 仍无提示捕获） / 否 / 否 | 已写测试复现（日志测试），待修复 |
| [STAB-025](#stab-025-应用图标选择器与新版更新日志硬编码中文且检查更新缺防连点) | 批次 4 | 主题页内 `LauncherIconItem` 全量硬编码中文，更新日志 `v2.2.2`~`v2.3.1` 未本地化；`AboutView._checkUpdate` 慢网连点并发请求 | 低-中 | **否** / ➖ 不适用 / 否 / **本仓新增功能引入** | 已写测试复现（图标本地化），待修复 |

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

---

## 批次 2：主控、代理与活动观测全量基础功能排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：仪表盘（Hero 启停/智能暂停/模式切换/顶部订阅与代理组/节点弹窗、Bento 模块展示与编辑、流量详情、出口与延迟探测）、代理页（分组展开/折叠/吸顶、单/双列切换、节点切换与 `unfix`、单节点与整组测速、恢复订阅默认、媒体/健康检测）、代理集与规则集（Providers 更新与侧载）、活动观测（连接列表与断连、请求记录、日志筛选与导出）。
- **自动化验证**：
  - 既有相关套件：`test/views/activity_test.dart`、`test/views/logs_test.dart`、`test/views/requests_test.dart`、`test/views/connection/`、`test/views/proxies/`、`test/views/dashboard/`（共 **301 项通过**）；
  - 新增批次 2 基线与复现测试：[test/views/batch2_dashboard_proxies_activity_audit_test.dart](../test/views/batch2_dashboard_proxies_activity_audit_test.dart)（覆盖主链路基线 + `STAB-010`~`STAB-014` 自动化复现）。
- **确认主链路正常的部分**：
  - 仪表盘 Hero 会话状态机（`HeroSession.resolve` / `HeroStartAttempt`）、模式防回跳保护（`HeroModeSegmentedControl`）与 Bento 编辑/撤销/保存流转；
  - 代理页分组切换、单/双列布局、媒体检测并发上限与取消/缓存隔离；
  - 连接/请求页前后台与挂起态轮询启停门控（`shouldRefreshConnectionsView` / `RequestsView._syncSampling`）；
  - 请求页去重追加与自动跟随底部开关（`FollowActivityButton`）。

---

### STAB-010: 代理集与规则集更新未传 `showLoading`，导致无加载态、不锁按钮且 `updatingKey` 跨类型冲突

- **代码定位**：
  - [lib/views/proxies/providers.dart](../lib/views/proxies/providers.dart#L51-L58), [L138-L181](../lib/views/proxies/providers.dart#L138-L181), [L300-L375](../lib/views/proxies/providers.dart#L300-L375)
  - [lib/providers/actions/proxies_action.dart](../lib/providers/actions/proxies_action.dart#L1344-L1377)
  - [lib/models/core.dart](../lib/models/core.dart#L176-L178)
- **现象与复现**：
  1. **更新按钮无加载态且不防重入**：`ProxiesAction.updateProvider` 默认 `bool showLoading = false`，但单条更新（`ProviderItem._handleUpdateProvider`）与全部更新（`refreshAllProviders`）**均未传入 `showLoading: true`**；而 `_ProviderActionDock` 依赖 `isUpdatingProvider(updatingKey)` 控制旋转动画与按钮禁用（`enabled: !loading`）。用户点击更新后界面毫无反馈，且可反复点击触发并发重复更新。
  2. **`updatingKey` 跨类型冲突**：`ExternalProvider.updatingKey` 仅拼接 `'provider_$name'` 未包含 `type`；当配置同时存在同名的 `Proxy` 与 `Rule` Provider（Mihomo 合法配置）时，加载态会互相覆盖。
  3. **仅本地文件 Provider 时仍显示同步全部按钮**：所有 Provider 均为 `vehicleType == 'File'` 时，顶栏仍显示 Sync 按钮，点击后静默无反应；另 `_handleSideLoadProvider` 使用默认 `safeRun(silence: true)`（仅轻提示），与在线更新的弹窗提示不一致。
- **自动化复现**：[batch2_dashboard_proxies_activity_audit_test.dart](../test/views/batch2_dashboard_proxies_activity_audit_test.dart) 中 `STAB-010` 已复现 `updatingKey` 冲突与纯 `File` 列表仍展示同步按钮。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（`51e24ef:providers.dart` 未传 `showLoading: true`，`updatingKey` 同样为 `'provider_$name'`）
  - 上游 FlClash 是否已修：**是（`showLoading` 已修）**（`main@3bd22c4:lib/views/proxies/providers.dart` L44/L153/L420 均已改为 `showLoading: true`；`updatingKey` 上游仍未区分 `type`）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**否**

---

### STAB-011: 日志同秒条目 `Key` 重复，且正式版多选日志级别筛选恒为空

- **代码定位**：
  - [lib/views/logs.dart](../lib/views/logs.dart#L190-L205)（`LogItem(key: Key(log.dateTime), ...)`）
  - [lib/common/datetime.dart](../lib/common/datetime.dart#L41-L43)（`showFull` 仅精确到秒）
  - [lib/models/common.dart](../lib/models/common.dart#L136-L138), [L174-L184](../lib/models/common.dart#L174-L184)（`LogsStateExt.list`）
- **现象与复现**：
  1. **同秒日志产生重复 Widget `Key`**：`Log.dateTime` 通过 `DateTime.now().showFull` 截断为秒级字符串（`YYYY-MM-DD HH:mm:ss`），`LogsView` 直接将其作为 `SuperListView.builder` 子项的 `Key(log.dateTime)`；启动或高流量期同一秒内产生多条日志时，列表同级节点出现重复 Key，引发 Flutter 框架键冲突与复用异常。
  2. **非 Beta 正式版多选级别筛选恒为空**：在正式版（`BetaDiagnostics.available == false`）中，点击日志级别标签会追加到 `keywords`；`LogsStateExt.list` 使用 `{logLevelName}.containsAll(keywords)`，单元素集合不可能同时包含两个级别（如 `['info', 'warning']`），导致多选后日志列表必然全空；且 `query` 未 `trim()`。
- **自动化复现**：[batch2_dashboard_proxies_activity_audit_test.dart](../test/views/batch2_dashboard_proxies_activity_audit_test.dart) 中 `STAB-011a` 与 `STAB-011b` 已稳定复现。
- **四维来源归属**：
  - 继承上游 FlClash：**是**（`51e24ef:lib/views/logs.dart` L146 与 `lib/models/common.dart` L180 完全一致）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4:lib/views/logs.dart` 已移除 `Key(log.dateTime)`，并重构了日志过滤逻辑）
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**否**

---

### STAB-012: 连接页「关闭全部」未 `await`、单条断连缺容错与强刷受阻，且 IP 搜索未裁剪空白

- **代码定位**：
  - [lib/views/connection/connections.dart](../lib/views/connection/connections.dart#L60-L63), [L160-L186](../lib/views/connection/connections.dart#L160-L186)
  - [lib/models/common.dart](../lib/models/common.dart#L196-L217)（`TrackerInfosStateExt.list`）
- **现象与复现**：
  1. 点击连接页菜单「全部关闭」时，`coreController.closeConnections();` 未加 `await` 即调用 `await _updateConnections(force: true)`，导致在 `:remote` 尚未关完连接前就拉回旧快照，且关闭异常未捕获。
  2. 单条断连 `_handleBlockConnection(id)` 未包裹 `try/catch`；且当 1 秒轮询恰好在途（`_isUpdating == true`）时，`_updateConnections(force: true)` 直接被 `if (_isUpdating) return;` 拦截，丢失强制刷新。
  3. `TrackerInfosStateExt.list` 中 `destinationIPText.contains(lowQuery)` 错用未 `trim()` 的 `lowQuery`（其余字段均用 `lowerQuery`），手机输入法搜索 IP 末尾带空格（如 `'1.1.1.1 '`）时无法匹配。
- **自动化复现**：[batch2_dashboard_proxies_activity_audit_test.dart](../test/views/batch2_dashboard_proxies_activity_audit_test.dart) 中 `STAB-012` 已复现 IP 尾随空格搜索失效。
- **四维来源归属**：
  - 继承上游 FlClash：**主体继承**（未 `await closeConnections()` 与 `destinationIPText.contains(lowQuery)` 均继承自 `51e24ef`）
  - 上游 FlClash 是否已修：**是（`main@3bd22c4` 已重构连接与筛选模型）**
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**`_isUpdating` 拦截 `force: true` 强刷系本仓连接页轮询改造引入**

---

### STAB-013: 批量测速 `.batch(100)` 实际全并发、测速锁缺 `try/finally` 及仪表盘节点弹窗状态静态快照

- **代码定位**：
  - [lib/views/proxies/common.dart](../lib/views/proxies/common.dart#L172-L211)（`delayTest`）
  - [lib/views/proxies/proxy_list_header.dart](../lib/views/proxies/proxy_list_header.dart#L45-L50)（`_ListHeaderState._delayTest`）
  - [lib/views/dashboard/widgets/hero_node_sheet.dart](../lib/views/dashboard/widgets/hero_node_sheet.dart#L33-L38), [L59-L69](../lib/views/dashboard/widgets/hero_node_sheet.dart#L59-L69), [L196-L209](../lib/views/dashboard/widgets/hero_node_sheet.dart#L196-L209)
  - [lib/views/proxies/proxy_delay_pill.dart](../lib/views/proxies/proxy_delay_pill.dart#L79), [L135](../lib/views/proxies/proxy_delay_pill.dart#L135)
- **现象与复现**：
  1. **`.batch(100)` 形同虚设**：`delayTest` 先执行 `proxies.map<Future>((proxy) async { await proxyDelayTest(...); }).toList()` 再调用 `.batch(100)`。Dart 中 `async` 闭包在 `.map().toList()` 时即刻启动全部 Future，大节点订阅（如 300 节点）会瞬间发出 300 次 `setDelay(0)` 状态更新与 300 次 Binder IPC（仅靠 Go 侧 `mBatch(50)` 队列兜底）。
  2. **异常永久锁死**：代理组头 `_ListHeaderState._delayTest` 与仪表盘节点弹窗 `_DashboardNodeSelectionSheetState._delayTest` 均未包 `try/finally`，一旦 `delayTest` 抛错，`isLock` / `_isDelayTesting` 永不复位；此外吸顶头与列表头未共享 `isLock`，单节点 `ProxyDelayPill` 在 `delay == 0` 加载中仍可重复点击。
  3. **仪表盘节点弹窗持静态快照**：`DashboardNodeSelectionSheet` 将 `group` 与 `currentProxyName` 作为构造参数静态传入，测速后自动测速组切换或后台变更不会实时更新弹窗内的高亮选中项与列表。
- **自动化复现**：[batch2_dashboard_proxies_activity_audit_test.dart](../test/views/batch2_dashboard_proxies_activity_audit_test.dart) 中 `STAB-013` 已验证弹窗静态选中状态。
- **四维来源归属**：
  - 继承上游 FlClash：**部分继承**（`delayTest` 的 `.map().toList()` + `.batch(100)` 与 `ListHeader.isLock` 缺 `finally` 均继承自 `51e24ef`）
  - 上游 FlClash 是否已修：**是**（`main@3bd22c4` 已移除旧 `delayTest` / `isLock` 实现）
  - 继承 Mihomo 内核：**否**（Go 包装层 `core/common.go` 使用 `mBatch(50)` 做了最终并发上限）
  - 本仓 SlClash 引入：**仪表盘节点弹窗静态快照与缺 `finally` 系本仓新增仪表盘弹窗时引入**

---

### STAB-014: 代理列表偏移跨源索引风险、仪表盘选择器静态快照与出口卡片英文环境显示中文

- **代码定位**：
  - [lib/views/proxies/list.dart](../lib/views/proxies/list.dart#L312-L345), [L463-L473](../lib/views/proxies/list.dart#L463-L473)（`_getGroupOffset` / `_handleChange`）
  - [lib/views/dashboard/widgets/hero_selectors.dart](../lib/views/dashboard/widgets/hero_selectors.dart#L80-L129), [L184-L230](../lib/views/dashboard/widgets/hero_selectors.dart#L184-L230)
  - [lib/views/dashboard/widgets/exit_tile.dart](../lib/views/dashboard/widgets/exit_tile.dart#L108-L109) & [exit_labels.dart](../lib/views/dashboard/widgets/exit_labels.dart#L282-L285)
- **现象与复现**：
  1. `ProxiesListView._getGroupOffset()` 在 `getCurrentGroups()` 中查下标，却直接用该下标访问基于 `_sectionState.groups` 计算的 `_headerOffset[index]` 且无越界保护；分组切换或刷新瞬间存在 `RangeError` 风险。
  2. 仪表盘顶部的订阅选择弹窗与代理组选择弹窗均直接传入打开瞬间的静态 `profiles` / `groups` 列表，弹窗打开期间若发生自动刷新、删除或模式切换不会刷新列表。
  3. 仪表盘出口卡片（`_ExitTile`）调用 `exitCountryName(countryCode)` 始终返回简体中文国家名（如 `'新加坡'`、`'美国'`），在英文界面下出现中英混杂。
- **自动化复现**：[batch2_dashboard_proxies_activity_audit_test.dart](../test/views/batch2_dashboard_proxies_activity_audit_test.dart) 中 `STAB-014` 已复现 `exitCountryName` 忽略语言环境。
- **四维来源归属**：
  - 继承上游 FlClash：**`_getGroupOffset` 继承自 `51e24ef:lib/views/proxies/list.dart` L204**
  - 上游 FlClash 是否已修：**是（`main@3bd22c4` 已移除 `_headerOffset` 数组索引）**
  - 继承 Mihomo 内核：**否**
  - 本仓 SlClash 引入：**仪表盘选择器静态快照与出口卡片中文硬编码系本仓 Bento 仪表盘改造引入**

---

### 批次 2 实机必测清单（Android 真机）

1. **仪表盘核心闭环**：真机点击启停 VPN、切换 Rule/Direct/Global 模式、切换顶部订阅与代理组/节点、测试出口 IP 与延迟探测刷新及 Bento 布局拖拽保存。
2. **代理页与大订阅测速**：含 100+ 节点的真实订阅展开分组、点击单节点测速与整组测速（含吸顶状态点击）、切换单/双列与排序（默认/延迟/名称）、`URLTest`/`Fallback` 固定节点后再次点击取消固定（`unfix`）及「恢复订阅默认」。
3. **Providers 在线更新与本地侧载**：真机在含 HTTP 代理集与规则集的订阅中测试单条更新、全部同步与本地文件侧载，确认更新后代理页节点刷新。
4. **连接 / 请求 / 日志实时观测**：开启代理访问网页，核对连接列表实时更新、单条断连与关闭全部、请求页跟随最新/暂停跟随、日志页搜索/导出日志文件至下载目录。
5. **媒体与健康检测**：真机分别跑 GPT、YouTube、健康检测，验证切项与进页不自动开跑、取消即时停止、结果缓存独立。

---

## 批次 3：工具箱网络与规则设置全量基础功能排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：分应用访问控制（`AccessView` / `AccessControlPanel`）、智能暂停触发应用（`SmartPauseApplicationsPage`）、网络与 VPN（`NetworkPage` / `NetworkEditors`）、DNS（`DnsPage` / `DnsEditors`）、端口与局域网（`PortsPage` / `PortsEditors`）、高级设置与 YAML 工作室（`AdvancedPage` / `YamlStudioPage` / `ConfigScopePage`）、流量与规则（`TrafficRulesPage`）、家庭网络 Tailscale（`TailscaleSettings`）、Geo 资源管理（`ResourcesView` / `ResourceUpdatePlan` / `ResourceUpdateScheduler`）。
- **自动化验证**：
  - 既有相关套件：`network_page_test`、`dns_page_test`、`ports_page_test`、`advanced_page_test`、`config_scope_page_test`、`traffic_rules_page_test`、`tailscale_test`、`smart_pause_applications_test`、`yaml_studio_page_test`、`yaml_override_actions_test`、`yaml_patch_conflict_test`、`advanced_renewal_test`、`resource_update_plan_test`、`resource_binding_test`、`resource_scheduler_test`、`settings_contract_test`、`settings_edit_scope_test`、`settings_ui_test`（共 **181 项通过**）；
  - 新增批次 3 基线与复现测试：[test/views/batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart)（**11 项通过**，覆盖主链路基线 + `STAB-015`~`STAB-020` 自动化复现）。
- **确认主链路正常的部分**：
  - `NetworkPage`（VPN/TUN、允许绕过、系统代理、智能暂停、嗅探、路由模式 `RouteMode` 中英文展示）、`PortsPage`（mixed-port 冲突校验、局域网认证账号掩码与校验）、`AdvancedPage`、`TrafficRulesPage`（模式切换、有效规则搜索与复制、规则集只读脱敏）、`TailscaleSettings`（轮询/防重入/目标网段与检测服务校验）、`YamlStudioPage`（差异对比、凭据脱敏还原、冲突提示）、`SmartPauseApplicationsPage`（不区分大小写搜索、权限刷新、重试加载）及 `ResourceUpdateScheduler`（单会话延迟调度与退避）。

### STAB-015: 分应用代理搜索区分大小写且未去空白，首字母大写搜不到任何应用

- **代码定位**：[lib/views/access.dart](../lib/views/access.dart#L313-L318)
- **现象与复现**：过滤条件写作 `package.label.toLowerCase().contains(query) || package.packageName.contains(query)`，`query` 既未 `.toLowerCase()` 也未 `.trim()`。安卓输入法默认首字母大写（如输入 `Chrome`、`WeChat`、`YouTube`）或联想带尾随空格（`chrome `）时，对小写 `label` 的匹配恒为 `false`，直接返回空列表 `ApplicationsEmpty`。（对比本仓 `SmartPauseApplicationsPage` 已正确 `toLowerCase()`。）
- **自动化复现**：[batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart) 中 `STAB-015` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/views/access.dart` L404-405）｜上游已修 **是**（`main@3bd22c4:lib/views/access.dart` L369/L381 改用 `SearchQuery.whereMatches`）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-016: 分应用剪贴板导入未清洗回车与空行，污染列表并触发异常隐藏计数

- **代码定位**：[lib/views/access.dart](../lib/views/access.dart#L200-L219)
- **现象与复现**：`_importFormClipboard` 直接 `text.split('\n')` 写入列表，未去除 `\r`、首尾空格、空行与非法包名，且 `await Clipboard.getData` 后缺 `mounted` 检查。导入含 `\r\n` 或末尾换行的清单（如 `com.android.chrome\r\ncom.tencent.mm\r\n`）会写入 `["com.android.chrome\r", "com.tencent.mm\r", ""]`，全部无法匹配已装应用，同时在顶栏显示「已保留 3 个未显示的已选应用」。此外 `_exportToClipboard` 未 `await Clipboard.setData` 且无导出成功提示。
- **自动化复现**：[batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart) 中 `STAB-016` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/views/access.dart` L236-243）｜上游已修 **是**（`main@3bd22c4:lib/views/access.dart` L466-473 新增 `_parsePackageNames` 正则清洗）｜继承 Mihomo **否**｜SlClash 引入/放大 **部分放大**（本仓 `preserveAccessSelection` 保留所有未显示条目，非法项不会再在保存时被裁切）。

### STAB-017: 分应用关闭态下「全选」悬浮按钮仍可点击改写列表，且智能选择缺释放保护

- **代码定位**：[lib/views/access.dart](../lib/views/access.dart#L113-L137), [L370-L386](../lib/views/access.dart#L370-L386)
- **现象与复现**：分应用总开关关闭时，应用列表被 `DisabledMask` 置灰拦截，但 `floatingActionButton: _buildSelectedAllButton(...)` 位于 `DisabledMask` 外且未判断 `accessControl.enable`，点击仍会全选/清空列表并触发脏状态。另 `_intelligentSelected` 在 `await getChinaPackageNames()` 后未校验 `mounted`，且接口返回空时仍会全量覆写 `acceptList` 并清空 `rejectList`。
- **自动化复现**：[batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart) 中 `STAB-017` 已复现关闭态全选改写。
- **四维来源归属**：继承 FlClash **是**（`51e24ef:lib/views/access.dart` L434-437 / L87-109）｜上游已修 **是**（`main@3bd22c4:lib/views/access.dart` L392-404 按 `enable` 隐藏全选，L139-163 补 `mounted` 与隐藏项保留）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-018: Geo 资源编辑链接缺失「恢复默认」按钮、未裁剪空白且空提交静默无提示

- **代码定位**：[lib/views/resources.dart](../lib/views/resources.dart#L218-L240), [L276-L348](../lib/views/resources.dart#L276-L348)
- **现象与复现**：`UpdateGeoUrlFormDialog` 接收了 `defaultValue: defaultMap[item.key]` 却从未渲染重置按钮，用户改错镜像后无法在弹窗恢复默认；`_handleUpdate()` 未 `.trim()`，粘贴带首尾空格的合法 URL 会触发原始英文弹窗 `'Invalid url'`；清空后点提交仅 `if (url.isEmpty) return;`，静默无任何校验提示。
- **自动化复现**：[batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart) 中 `STAB-018` 已复现。
- **四维来源归属**：继承 FlClash **否**（`51e24ef:lib/views/resources.dart` L257-272 使用 `InputDialog(resetValue: defaultValue, validator: ...)`，功能完整）｜上游已修 **➖ 上游正常**（`main@3bd22c4` L671-686 仍用 `InputDialog`）｜继承 Mihomo **否**｜SlClash 引入 **是**（UI 改版重写弹窗时遗漏重置与表单校验）。

### STAB-019: Geo 资源更新期间其余同步入口未禁用，点击即弹原始 `StateError`

- **代码定位**：[lib/views/resources.dart](../lib/views/resources.dart#L144-L176), [lib/services/resources/resource_update_plan.dart](../lib/services/resources/resource_update_plan.dart#L159-L162)
- **现象与复现**：`ResourceUpdatePlan.run()` 强制单并发，手动重入抛 `StateError('Resource update in progress')`。但 `ResourcesView` 仅对当前更新行传 `updating: true`，顶栏 `ResourceToolbar` 的全部同步按钮与其余 3 行同步按钮仍可点；用户点击即由 `globalState.safeRun(..., silence: false)` 弹出未本地化的原始异常提示。
- **自动化复现**：[batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart) 中 `STAB-019` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是**（本仓自研串行更新器与 UI 禁用态未联动）。

### STAB-020: DNS 设置页与通用配置列表/映射弹窗硬编码中文，英文环境未本地化

- **代码定位**：[lib/views/config/dns_page.dart](../lib/views/config/dns_page.dart), [dns_editors.dart](../lib/views/config/dns_editors.dart), [config_list_dialog.dart](../lib/views/config/config_list_dialog.dart), [config_map_dialog.dart](../lib/views/config/config_map_dialog.dart)
- **现象与复现**：同批 `NetworkPage`、`PortsPage`、`AdvancedPage`、`TrafficRulesPage`、`TailscaleSettings` 均已通过 `settingsText(context, zh, en)` 支持中英文，但 `DnsPage`/`DnsEditors` 全量硬编码简体中文（如 `'追加系统 DNS'`、`'启用 DNS'`、`'解析模式'`、`'默认 DNS'`、`'请检查服务器地址'`），且 `ConfigListDialog`/`ConfigMapDialog`/`ConfigSourceBadge` 校验与徽标也硬编码中文，英文模式下出现中英割裂。
- **自动化复现**：[batch3_network_config_audit_test.dart](../test/views/batch3_network_config_audit_test.dart) 中 `STAB-020` 已复现。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是**（本仓配置页重构遗漏双语化）。

### 批次 3 实机必测清单（Android 真机）

1. **分应用访问控制**：真机打开分应用页，测试白/黑名单切换、开关关闭/开启、搜索中文与首字母大写英文应用、智能选择、剪贴板导出/导入、退出保存提醒及 VPN 重建后分流生效。
2. **智能暂停触发应用与可信网络**：真机授权「使用情况访问权限」，勾选触发应用与添加家庭局域网 CIDR，验证切入目标应用暂停、离开 30 秒恢复及手动恢复保护。
3. **网络/VPN、DNS、端口与高级覆写**：真机切换 TUN 栈、`route-mode`（绕过私有/自定义）、DNS Fake-IP/Redir-Host 与预设、修改 `mixed-port` 与局域网认证账号、在「配置 YAML」保存高级覆写并在运行中热生效。
4. **Tailscale 家庭网络**：真机在规则模式下登录 Tailscale、绑定家庭 Wi-Fi（精确位置权限）、配置子网目标与服务探测，验证自动直连与注销。
5. **Geo 资源更新**：真机点击单条与全部更新 GEOIP/GEOSITE/MMDB/ASN，核对文件时间戳刷新、自动更新周期持久化及自定义镜像 URL 生效。

---

## 批次 4：应用维护与系统集成全量基础功能排查（2026-12-26）

### 排查范围与测试覆盖

- **覆盖模块**：备份与恢复（`BackupAndRestore` / `WebDAVFormDialog` / `DAVClient` / `BackupRestorePreviewDialog`）、应用设置（`ApplicationSettingView`）、工具页检索与语言切换（`ToolsView`）、主题与桌面图标（`ThemeView` / `LauncherIconItem` / `LauncherIcons.kt`）、关于与版本更新（`AboutView` / `AndroidUpdates` / `UpdateApk.kt` / `AppChangelogDialog`）、MCP 设置（`McpSettingsPage`）、开发者选项与 Beta 诊断（`DeveloperView` / `BetaDiagnosticsView` / `StoreAction`）、Android 系统集成（`TileService.kt` / `TempActivity.kt` / `BroadcastReceiver.kt` / `AndroidManager`）。
- **自动化验证**：
  - 既有相关套件：`backup_dialogs_test`、`beta_diagnostics_test`、`mcp_settings_test`、`settings_groups_test`、`tool_detail_test`、`tools_home_test`、`tools_settings_test`、`tools_shortcuts_test`、`update_test`、`changelog_dialog_test`、`static_theme_test`（共 **90 项通过**）；
  - 新增批次 4 基线与复现测试：[test/views/batch4_maintenance_system_audit_test.dart](../test/views/batch4_maintenance_system_audit_test.dart)（**9 项通过**，覆盖主链路基线 + `STAB-021`~`STAB-025` 自动化复现）。
- **确认主链路正常的部分**：
  - `ApplicationSettingView` 全部 5 项开关（`autoRun`、`hidden` 隐藏最近任务、`closeConnections`、`onlyStatisticsProxy`、`autoCheckUpdate`）与后端链路均已正确接通；
  - `ToolsView` 搜索/语言选择、`McpSettingsPage`（端口/Token 校验与配置复制）、`BetaDiagnosticsView`、`AndroidUpdates` + `UpdateApk.kt`（SHA-256 / ELF arm64 / 签名证书 / versionCode 校验）以及 `TileService.kt` / `TempActivity.kt` / `LauncherIcons.kt`（原子回滚）运行稳健。

### STAB-021: 主题页字体缩放滑块未钳位，恢复旧版或 FlClash 备份直接崩溃

- **代码定位**：[lib/views/theme_colors.dart](../lib/views/theme_colors.dart#L425-L437), [lib/common/constant.dart](../lib/common/constant.dart#L17-L18), [lib/models/config.dart](../lib/models/config.dart#L222-L230)
- **现象与复现**：上游 FlClash 的 `minTextScale = 0.8`、`maxTextScale = 1.4`；本仓收窄为 `[0.9, 1.2]`，但 `TextScale.fromJson` 与 `Slider(min: minTextScale, max: maxTextScale, value: textScale.scale)` 均未 `.clamp(minTextScale, maxTextScale)`。旧版本升级或导入 FlClash 备份含 `scale = 0.8 / 1.3 / 1.4` 时，一打开「主题」页即触发 Flutter `Slider` `AssertionError` 崩溃。
- **自动化复现**：[batch4_maintenance_system_audit_test.dart](../test/views/batch4_maintenance_system_audit_test.dart) 中 `STAB-021` 已复现。
- **四维来源归属**：继承 FlClash **部分继承**（`51e24ef` `Slider` 亦未钳位）｜上游已修 **是**（`main` 重构移除该 `Slider`）｜继承 Mihomo **否**｜SlClash 引入/放大 **是（本仓收窄范围 `[0.9, 1.2]` 放大为必现崩溃）**。

### STAB-022: 恢复出厂设置与清除数据未取消防抖持久化定时器，退出前可能回写配置

- **代码定位**：[lib/providers/actions/store_action.dart](../lib/providers/actions/store_action.dart#L43-L56), [lib/manager/app_manager.dart](../lib/manager/app_manager.dart#L37-L43), [lib/manager/android_manager.dart](../lib/manager/android_manager.dart#L31-L35)
- **现象与复现**：`StoreAction.handleClear()` 先执行 `_resetConfigState()` 改写所有配置 Provider（触发 `savePreferences` 600 ms 与 `saveSharedFile` 1 s 两个防抖定时器），再清空 `SharedPreferences`、删目录并调用非 `await` 的 `handleExit(false)`（最长等待 3 s 停止代理与销毁内核），全程未调用 `debouncer.cancel(...)`。退出超过 600 ms 时，防抖回调会把配置和共享状态写回刚清空的存储。
- **自动化复现**：[batch4_maintenance_system_audit_test.dart](../test/views/batch4_maintenance_system_audit_test.dart) 中 `STAB-022` 已验证未取消防抖会触发回写。
- **四维来源归属**：继承 FlClash **部分继承**（`51e24ef` 未取消防抖）｜上游已修 **否**｜继承 Mihomo **否**｜SlClash 引入/放大 **是（本仓在 `handleClear` 顶部加入 `_resetConfigState()` 主动 100% 触发防抖）**。

### STAB-023: WebDAV 表单未裁剪空白且允许纯空格凭据，本地恢复选文件缺异常保护

- **代码定位**：[lib/views/webdav_dialogs.dart](../lib/views/webdav_dialogs.dart#L205-L213), [L252-L274](../lib/views/webdav_dialogs.dart#L252-L274); [lib/views/backup_and_restore.dart](../lib/views/backup_and_restore.dart#L51-L63), [L101-L126](../lib/views/backup_and_restore.dart#L101-L126), [L180-L185](../lib/views/backup_and_restore.dart#L180-L185)
- **现象与复现**：`WebDAVFormDialog` 未 `.trim()`：前导空格 URL 报错，尾随空格 URL（`Uri.tryParse` 通过）与纯空格账密（`"   "`）直接入库；`_restoreOnLocal()` 调 `picker.pickerFile` 未包 `safeRun`；`_backupOnWebDAV()` 直接用 `_client!` 未快照本地引用；`_updateDAVClient` 在 `build()` 中反复新建客户端且 `ping()` 失败后同页不可重试。
- **自动化复现**：[batch4_maintenance_system_audit_test.dart](../test/views/batch4_maintenance_system_audit_test.dart) 中 `STAB-023` 已复现。
- **四维来源归属**：继承 FlClash **是**（`51e24ef` 一致）｜上游已修 **否**（`main@3bd22c4:backup_and_restore.dart` L133/L372/L375 仍未 `trim` 与捕获）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-024: 开发者「清理缓存」无加载提示与异常兜底，且跨 Isolate 传懒迭代器

- **代码定位**：[lib/views/developer.dart](../lib/views/developer.dart#L21-L31), [L59-L63](../lib/views/developer.dart#L59-L63); [lib/providers/actions/store_action.dart](../lib/providers/actions/store_action.dart#L8-L29)
- **现象与复现**：`DeveloperView._pruneCache` 直接调 `shakingStore()`，无 `loadingRun`/`safeRun` 与完成提示，内核未连接或 `deleteFile` 失败将抛未捕获异常；`shakingStore` 传懒加载 `MappedListIterable` 给 `compute`；`_logsTest` 同秒同步灌入 1000 条日志无提示（受 100 条批上限丢弃并触发 `STAB-011` 同秒重复 Key）。
- **自动化复现**：[batch4_maintenance_system_audit_test.dart](../test/views/batch4_maintenance_system_audit_test.dart) 中 `STAB-024` 已复现日志测试同秒灌入。
- **四维来源归属**：继承 FlClash **是**（`51e24ef` 一致）｜上游已修 **否**（`main@3bd22c4:developer.dart` L91 仍无提示与捕获）｜继承 Mihomo **否**｜SlClash 引入 **否**。

### STAB-025: 「应用图标」选择器与新版更新日志硬编码中文，且检查更新缺防连点

- **代码定位**：[lib/views/launcher_icon.dart](../lib/views/launcher_icon.dart#L12-L19), [L87-L88](../lib/views/launcher_icon.dart#L87-L88), [L235](../lib/views/launcher_icon.dart#L235), [L301](../lib/views/launcher_icon.dart#L301); [lib/common/app_changelog.dart](../lib/common/app_changelog.dart#L13-L100); [lib/views/about.dart](../lib/views/about.dart#L50-L58)
- **现象与复现**：英文模式下 `ThemeView` 其余项均显示英文，唯独嵌入的 `LauncherIconItem` 及弹窗全量硬编码中文（`'应用图标'`、`'默认蓝紫'`、`'应用所选图标'`）；更新日志 `v2.2.2`~`v2.3.1` 未本地化；`AboutView._checkUpdate` 缺防连点保护，慢网下双击并发发起两次更新检查。
- **自动化复现**：[batch4_maintenance_system_audit_test.dart](../test/views/batch4_maintenance_system_audit_test.dart) 中 `STAB-025` 已复现英文模式下图标选择器硬编码中文。
- **四维来源归属**：继承 FlClash **否**｜上游已修 **➖ 不适用**｜继承 Mihomo **否**｜SlClash 引入 **是（本仓新增图标切换与更新日志遗漏双语化）**。

### 批次 4 实机必测清单（Android 真机）

1. **本地与 WebDAV 备份恢复**：真机导出本地备份、上传 WebDAV、拉取远端列表、通过恢复预览分别测试「合并」与「覆盖」，并核对恢复出厂设置重启后数据彻底清空。
2. **应用设置与系统集成**：真机验证「打开应用时启动代理」「隐藏最近任务」「快捷开关磁贴（TileService）」启停、「通知栏停止/恢复」及切换桌面图标（`LauncherIcons`）后桌面正常刷新且不丢图标。
3. **版本更新与 APK 校验**：真机点击「检查更新」，在 Beta/正式版通道下验证新版本弹窗、下载进度、取消下载、未知来源安装权限引导与安装器拉起。
4. **MCP 服务与运行体检**：真机开启 MCP（本地与局域网模式、设置/清空 Token、复制 JSON），并在 Beta 包中验证运行体检记录、导出摘要与关闭清空。



