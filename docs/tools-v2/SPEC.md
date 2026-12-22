# SlClash Tools v2 · 架构规格与信息架构（SPEC）

> 配套文件：[开发宪章](CHARTER.md)。所有模块均以本文档为单一事实规格。

---

## 1. 单一真相源：配置合成管道（`ConfigPipeline`）

解决 `v2.2.8` 中 `_makeRealProfileTask` 盲目使用 `PatchClashConfig` 默认值覆盖订阅配置的问题。所有预览、展示与实际运行共用同一条纯函数管道：

```text
订阅原文（永不改写）
  ↓ 1. Mihomo 规范化 + 原文未知键保全（复用现有 source_config.dart）
  ↓ 2. 订阅脚本 / 附加规则 / 自定义组与规则
  ↓ 3. 应用移动端补全（仅订阅缺项时补齐，如缺 DNS / 端口 / 移动端默认值）
  ↓ 4. 全局默认覆写（仅允许白名单内的非敏感标量/列表项）
  ↓ 5. 当前订阅局部覆写（结构化覆写 + Tier 3 覆写 YAML，最高用户优先级）
  ↓ 6. 平台与安全约束（顶层 ipv6=false 限制 dns.ipv6、追加系统 DNS、端口避让、锁定托管键）
  ↓
EffectiveConfig（最终生效配置 + 每个字段的精确来源与约束信息）
```

### 统一对外模型：`EffectiveField<T>`
UI 层只读取 `EffectiveConfig.field(path)`，不再在页面里手写多层来源推断：

- `value`：当前生效值
- `source`（极简 5 态，仅 3 态贴轻标签）：
  - `profile` — 订阅原配（**首屏静默干净，不贴标签**）
  - `coreDefault` — 内核常规默认（订阅未写的普通可选开关，**首屏静默干净，不贴标签**）
  - `appDefault` — **自动补全**（仅客户端为跑通 Mihomo 主动注入的必要补全项才贴轻胶囊）
  - `globalOverride` — **共用设置**（轻胶囊提示）
  - `profileOverride` — **已修改**（轻胶囊提示；改回继承值时自动清除，支持一键「恢复原值」）
- `constraint`（可选）：受其他项限制时的一句人话说明（例如 *“代理 IPv6 已关闭，当前暂不解析 IPv6”*），绝不回写篡改用户意图。
- `liveNote`（可选）：仅当内核运行值与配置期望不同（如端口自动避让为 `7892`）或 VPN 未建立时轻提示。

### 三层存储归属（彻底消灭双轨）
1. **本机设备层**（全局共用，即时生效）：`vpnProps`（VPN 开关、系统代理、VPN IPv6、智能暂停、应用范围、允许绕过）、`networkProps`（路由模式、绕过域名、追加系统 DNS）、`appSettingProps.testUrl`。
2. **运行配置覆写层**（新增简洁模型 `ConfigOverrides` 持久化于 `Config`）：
   - `global`：`Map<String, dynamic>`，仅接受白名单内的非敏感键（含常用 DNS 覆写项，严格拦截含凭据的 URL 及认证/节点/密钥）；
   - `profiles`：`Map<String, ProfileOverrideEntry>`（按稳定订阅范围键隔离），包含该订阅的结构化 `fields` 与可选 `yamlPatch`（Tier 3 兜底）；
   - **升级兼容**：读取旧版 `v2.2.8` 配置时默认空 `ConfigOverrides`，绝不把历史 `PatchClashConfig` 默认值推断为用户显式覆写。
3. **订阅原有覆写层**：保留现有「标准附加规则 / 自定义策略组与规则 / 脚本」，统一收敛到工具页「订阅覆写与脚本」。
4. **交互与反馈规范（M1.5 定版，M4 增强范围提示，推广至全工具页）**：
   - 全部二级弹层统一采用居中磨砂 **`CommonDialog`（标题居中）** + 可复用 `ConfigListDialog` / `ConfigMapDialog`（告别多行大文本框和底部黑条）；
   - 顶部状态反馈统一走既有 `SettingsApplyFeedback`（`globalState.showNotifier`），绝不使用底部常驻黑色 `SnackBar`，且**明确告知本次修改的作用范围**（「仅对当前订阅生效 / 已保存至当前订阅」vs「已作为全局覆写生效（所有订阅）/ 已保存为全局覆写（所有订阅）」vs「本机设置已生效 / 已保存」）。

---

## 2. 工具页信息架构（统一收口 · 扁平化 · 总结性副标题）

沿用 R40 现代分组卡片风格，一级目录定型为 4 组，右侧总结性文本概括各页核心能力（不再用单一字段值如 `Fake-IP` / `VPN 模式` 片面代指整页）：

1. **运行工具**：请求 · 连接 · 资源 · 日志（四宫格快捷卡）
2. **网络连接**：
   - `网络与 VPN` — `IPv6 · 嗅探 · VPN`（M3.5 已定版：当前订阅纯 `IPv6` + `sniffer.*`，所有订阅含共用覆写 + 本机 VPN/智能暂停/路由）
   - `DNS` — `解析 · 策略 · Hosts`（M1.5 已定版）
   - `端口与局域网` — `代理端口 · 局域网 · 认证`（M4：混合端口避让 / 独立 HTTP·SOCKS 端口 / 局域网开关 / 单订阅认证 / 本机回环控制端口）
   - `分应用代理` — `全部应用` / `仅选中` / `排除所选`（复用 `AccessView`，替代易混淆的「应用范围 / 未启用」）
3. **代理与分流**（M5 彻底扁平化，删除旧 `AdvancedConfigView` 二级菜单并移走配置页订阅 `more → 覆写`）：
   - `流量与规则` — `模式 · 分流规则 · 规则集`（M5：代理模式与首页同步 / 简陋订阅无规则直连引导 / 生效规则与规则集查看）
   - `订阅覆写` — `标准规则 · 自定义组 · 绑定脚本`（M5 从配置页订阅 `more → 覆写` 迁移至此，直接作用于当前订阅 `OverwriteView`）
   - `附加规则` — `全局共用附加规则`（M5 从旧二级菜单直接提至一级，打开 `AddedRulesView`）
   - `覆写脚本` — `管理 JS 覆写脚本`（M5 从旧二级菜单直接提至一级，打开 `ScriptsView`）
   - `高级设置` — `内核参数 · 配置 YAML`（M4/M4.5 已定版：Android 有效核心内核项 + 本机测速链接 + 统一「配置 YAML（对比 · 编辑）」）
4. **应用与维护**：应用程序（`启动 · 流量统计 · 清理`） · 主题 · 语言 · 备份与恢复（`WebDAV · 本地导入导出`） · 开发者选项（`调试与日志工具`） · 关于（`版本 · 源码 · 许可`）

---

## 3. Tier 1 核心可视化字段总表（30 项）

> 规则：以下 31 项做消费级原生控件（保留英文小字副标题，二级弹层统一居中磨砂 `CommonDialog`）；其余所有 Mihomo 高级/冷门字段通过「高级设置 → 覆写 YAML（高级）」编辑，Android 不消费字段严禁进入常规页面。

### A. DNS（M1/M1.5 标杆，10 项）
| # | 显示名 | 键 | 归属 | 可全局 | 控件 | 补全/约束 |
|---|---|---|---|---|---|---|
| 1 | 启用 DNS | `dns.enable` | 订阅 | ✅ | 行内 Switch | 订阅未启用时主动补全并标「自动补全」 |
| 2 | 解析模式 & Fake-IP 设置 | `dns.enhanced-mode`、`fake-ip-range`、`fake-ip-filter` | 订阅 | ✅ | 居中单选 / 居中列表弹窗 | 简陋订阅补全 `fake-ip` |
| 3 | IPv6 解析 | `dns.ipv6` | 订阅 | ✅ | 行内 Switch | 顶层 `ipv6=false` 时轻提示受限，保留意图 |
| 4 | 默认 DNS | `dns.nameserver` | 订阅 | ✅ | 居中清单弹窗 + 常用预设 | 缺项补全预设并标「自动补全」 |
| 5 | 备用 DNS（含备用过滤策略） | `dns.fallback`、`dns.fallback-filter.*` | 订阅 | ✅ | 居中清单弹窗 | 空时显示「未启用」 |
| 6 | 基础 DNS | `dns.default-nameserver` | 订阅 | ✅ | 居中清单弹窗 | 仅解析加密 DNS 域名的纯 IP；简陋订阅补全 |
| 7 | 节点域名 DNS | `dns.proxy-server-nameserver` | 订阅 | ✅ | 居中清单弹窗 | 一级平铺展示 |
| 8 | 域名解析策略 / 自定义 Hosts | `dns.nameserver-policy`、`hosts` | 订阅 | ✅ | 居中键值清单弹窗（点条编辑） | 一级平铺展示 |
| 9 | 遵循分流规则 / 优先 HTTP/3 / 启用自定义 Hosts / 启用系统 Hosts | `dns.respect-rules`、`dns.prefer-h3`、`dns.use-hosts`、`dns.use-system-hosts` | 订阅 | ✅ | 行内 Switch | 普通可选默认归 `coreDefault`（静默不贴补全） |
| 10 | 追加系统 DNS | `networkProps.appendSystemDns` | **所有订阅** | — | 行内 Switch | 归入「所有订阅」视图，当前订阅页保持纯净 |

### B. 网络与 VPN（M3 / M3.5，与 DNS 页完全统一的「当前订阅 | 所有订阅」双视图）
| # | 显示名 | 键 | 归属 | 可全局 | 控件 |
|---|---|---|---|---|---|
| 11 | IPv6（统一总开关） | `ipv6`（自动同步 Android VPN IPv6 网卡） | 订阅 | ✅ | 行内 Switch（缺项移动端默认关标「自动补全」；开/关自动同步内核与 VPN 虚拟网卡，不再保留独立的 `vpnProps.ipv6` 开关） |
| 12 | 流量嗅探总开关与核心选项 | `sniffer.enable`、`override-destination`、`force-dns-mapping`、`parse-pure-ip` | 订阅 | ✅ | 行内 Switch（如实反映订阅原值，可选默认归 `coreDefault` 静默） |
| 13 | 嗅探协议端口与域名/网段 | `sniffer.sniff`、`skip-domain`、`force-domain`、`skip-src-address`、`skip-dst-address` | 订阅 | ✅ | 居中弹窗编辑 / 居中清单弹窗（如实反映订阅里的 `skip-domain` 等） |
| 14 | VPN 接管（TUN） | `vpnProps.enable` | **所有订阅（本机）** | — | 行内 Switch（明确即 Android TUN 开关，仅在「所有订阅」视图展示） |
| 15 | 允许绕过 / 系统代理 & 系统代理绕过域名 | `vpnProps.allowBypass`、`vpnProps.systemProxy`、`networkProps.bypassDomain` | **所有订阅（本机）** | — | 行内 Switch + 居中清单弹窗（绕过域名仅在开启「系统代理」时展开并注明仅作用于 HTTP 系统代理） |
| 16 | 智能暂停（可信网络 & 触发应用） | `vpnProps.smartAutoStop` | **所有订阅（本机）** | — | 行内 Switch + 展开子项（可信网络单行预览 + 项数，居中清单弹窗 / 复用触发应用页） |
| 17 | 路由模式 & TUN 协议栈 | `networkProps.routeMode` / `tun.stack` / `tun.route-address` | **所有订阅（本机）** | — | 居中单选 + 自定义 CIDR 居中清单弹窗（不暴露无效 `tun.mtu`） |

> 注：原生 `VpnReceipt` 仅保留在底层会话校验链路（`settings_commit.dart` / `VpnReceipt.kt`），不再在设置页展示冗余的「VPN 连接状态」入口。

### C. 端口与局域网（M4 / M4.5，5 项）
| # | 显示名 | 键 | 归属 | 可全局 | 控件 |
|---|---|---|---|---|---|
| 18 | 混合代理端口 | `mixed-port` | 订阅 | ✅ | 居中数字输入（支持自动分配；避让时提示实际端口） |
| 19 | 独立 HTTP / SOCKS 端口 | `port` / `socks-port` | 订阅 | ✅ | 首屏 1 行汇总（均为 0 时显示「未启用」），居中双输入框 |
| 20 | 允许局域网连接 | `allow-lan` | 订阅 | ✅ | 行内 Switch（无认证开启时温和提示风险） |
| 21 | 局域网认证账号 | `authentication` | 订阅 | **❌ 严禁全局** | 仅当前订阅，单层居中磨砂弹窗（脱敏列表 + 内联用户名/密码输入） |
| 22 | 本地控制端口 | `external-controller` | 订阅 | ✅ | 行内 Switch（仅 `127.0.0.1` 回环） |

### D. 代理、分流与高级（M4–M5，8 项）
| # | 显示名 | 键 | 归属 | 可全局 | 控件 |
|---|---|---|---|---|---|
| 23 | 代理模式 | `mode` | 订阅 | ✅ | 分段控件（规则 / 全局 / 直连） |
| 24 | 无规则直连提示与默认出口 | `rules` 检测 | 订阅 | ❌ | 顶部引导卡（仅极简无规则订阅显示，可一键加可撤销 `MATCH`） |
| 25 | 测速链接 | `appSettingProps.testUrl` | **所有订阅（本机）** | — | 居中输入（摘要隐藏路径/参数） |
| 26 | 统一延迟 | `unified-delay` | 订阅 | ✅ | 行内 Switch |
| 27 | TCP 并发连接 | `tcp-concurrent` | 订阅 | ✅ | 行内 Switch |
| 28 | 进程匹配模式 | `find-process-mode` | 订阅 | ✅ | 居中单选 |
| 29 | 日志级别 | `log-level` | 订阅 | ✅ | 居中单选 |
| 30 | 保活间隔 / 地理数据加载器 / UA | `keep-alive-interval`、`geodata-loader`、`global-ua` | 订阅 | ✅ | 简洁行项 + 居中编辑弹窗 |

---

## 4. 里程碑规划（逐模块签发，每步真机拍板）

- **M0（底座）**：`ConfigOverrides`、`ConfigPipeline` + `EffectiveField`、精简版 `effective_runtime.go`、`VpnReceipt.kt`、接入 `settings_contract` 与 `getProfile`、5 条核心契约单测。
- **M1 / M1.5（DNS 标杆）**：全新 DNS 页 + 居中磨砂弹窗套件 + 删除旧 `DnsSettingsPage` → 真机验收定版。
- **M2（工具首页 + 备份预览修正）**：统一工具首页骨架、搜索、备份精准预览弹窗。
- **M3 / M3.5（网络与 VPN 精修定版）**：移除独立「我的修改与 YAML」入口与备份外层重复「恢复策略」；删除旧 `network.dart` / `network_settings.dart`；双视图纯净隔离（`当前订阅` 纯 `ipv6` + 完整 `sniffer.*`，`所有订阅` 含共用覆写 + 本机 VPN/智能暂停/路由），IPv6 合二为一自动同步 Android VPN 网卡 → 真机验收定版。
- **M4 / M4.5（端口局域网 + 高级设置 + 统一 YAML 中心与全页体验精修）**：端口避让、独立 HTTP/SOCKS 端口双视图开放、单订阅脱敏认证单层内联弹窗、7 项核心内核参数 + 本机测速链接；清理旧 `ConfigView` 与 `general.dart`；全局紧凑不挡条顶部作用域提示、来源胶囊移至副标题行首根治折行、统一「配置 YAML（差异对比 · 生效/原文 · 高级覆写）」一体化页面。
- **M5（代理、规则与订阅覆写扁平化收敛）**：拆掉旧 `AdvancedConfigView` 二级菜单并移走配置页订阅 `more → 覆写`，工具首页「代理与分流」一级平铺 `流量与规则 / 附加规则 / 覆写脚本 / 高级设置`，落地全新「流量与规则」页（含极简无规则订阅引导）。
- **M6（减法收尾）**：清理过渡标志与死代码、更新架构文档、全链路真机验收。
