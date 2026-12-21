# SlClash 运行架构

## 代理与控制

- Android `VpnService` 配置地址、路由、应用范围和 MTU，将 TUN 文件描述符交给 Go。Go 包装层接入 Mihomo TUN 栈，并通过原生回调保护出站 socket，避免这些连接再次进入 VPN。
- Mihomo 处理 DNS、规则和策略组，建立出站连接并转发 TCP/UDP。Flutter 通过 Android 服务管理配置、会话和运行状态。
- Android 原生服务确认 VPN 会话。Flutter UI 重建时从原生会话同步状态。诊断运行中的 VPN 时分别确认服务、TUN 和业务请求的连通性。
- 策略组、代理选择和检测从内核运行时读取数据。使用 `getRuntimeLeafProxies()` 获取包含 Provider 节点的叶子列表。

入口：[VpnService](../android/service/src/main/java/com/follow/clash/service/VpnService.kt) · [RemoteService](../android/service/src/main/java/com/follow/clash/service/RemoteService.kt) · [Go TUN](../core/tun/tun.go) · [Dart CoreController](../lib/core/controller.dart)

## 运行配置

- 原文与 Mihomo 归一化结果来自同一份订阅快照。同一字段以归一化结果为准，并保留原文独有字段。`proxies`、`proxy-groups`、`listeners` 的对象按 `name` 合并。
- 配置脚本的结构化修改合并到保全后的配置。优先跟随订阅，应用补全、DNS 模板和平台托管字段按各自权限处理。在此基础上先应用全局差异，再应用当前订阅差异，提交前执行端口检查、DNS 与 IPv6 一致性和平台约束。覆写独立保存，不回写订阅原文。
- [运行配置](../lib/services/mihomo_config/runtime_document.dart)按订阅编号和所有者隔离差异，刷新时按路径或名称重放。旧版不能证明显式选择的偏好不作覆写。表单与 YAML 共用[同一草稿](../lib/services/mihomo_config/runtime_draft.dart)，保存前重新核对订阅和配置基线。
- [运行回读](../lib/providers/runtime_editor.dart)要求运行中会话、相同修订和内容摘要。分别显示规范化、应用合成、提交、内核解析、运行快照和 Android 服务选项。未回读字段不推断生效。字段范围见[字段索引](runtime-audit/fields.md)。
- 编辑保存使用[单独的离线预检](../core/runtime_preflight.go)，订阅原始结构解析保留原有兼容性。全局修改逐份检查受影响的订阅。脚本预览仅复用同一来源、原始字节与脚本版本的结果。未能核实的脚本另行提示。保存时复核作用域和版本，避免旧操作覆盖新修改。
- DNS 支持订阅配置、应用覆写和自动补全。IPv6 的三个设置分别控制 VPN 地址族接管、内核 IPv6 能力和当前 DNS 来源的普通 AAAA 应答。内核 IPv6 关闭时限制 DNS 的 IPv6 能力，VPN 接管开关独立生效。
- 保留有效订阅和当前会话，按现有事务提交及回退流程处理配置变更。涵盖保存、校验、内核应用和需要时的 VPN 重建。

入口：[订阅原文保全](../lib/services/mihomo_config/source_config.dart) · [字段所有权](../lib/services/mihomo_config/runtime_config_patch.dart) · [配置提交](../lib/services/mihomo_config/runtime_config_commit.dart) · [设置应用队列](../lib/services/settings/settings_apply_queue.dart)

## 订阅源与备份

- [整份订阅下载](../lib/models/profile.dart)要求最终响应为 HTTP 200 且不含 `Content-Range`。不符合条件的响应即使正文是合法 YAML，也会在读取配额、暂存文件前被拒绝。其他下载入口保留各自的响应规则。
- 新增、替换和删除订阅时，[源文件事务](../lib/services/profile_source_journal.dart)先在同卷保存撤销材料，再将提交凭据与订阅行写入同一 SQLite 事务。首次导入、改网址、删除及同 ID 重建都会更换来源标记，同网址刷新保留原标记。
- 冷启动先恢复未结的源文件事务，再处理备份导入恢复。按凭据确认提交结果，未提交时恢复原文件和标记，已提交时核对新文件并完成标记更新。无法确认时保留材料并停止后续处理。原生最后成功运行版本另行管理。
- [统一备份导出](../lib/services/unified_backup_export/source_snapshot.dart)在同一读取保护下取得已提交的订阅行、YAML、当前订阅 ID 和 Worker 归档。释放保护后再处理 Provider，打包前复核写入代次、订阅行和当前选择。遇到未结事务或快照变化时中止导出，等待重试。

## 下载与证书校验

- [Dart 网络客户端](../lib/common/http.dart)沿用当前安全上下文的证书校验。默认路由对 `127.0.0.1` 直连，对其他目标在 VPN 运行且未暂停时使用本地混合端口，其他时候直连。内置公网 IP 和地区查询的远程接口仅使用 HTTPS。
- [应用的 Dio 下载](../lib/common/redirect_adapter.dart)与内核的 Provider、地理资源下载逐跳检查目标。进入 HTTPS 后禁止降级到 HTTP，跨源时不转发原请求的凭据和自定义头。仍支持用户明确填写的 HTTP 地址，首段明文传输没有证书保护。
- GPT 和 YouTube 检测只跟随 HTTPS 跳转。健康检测的 URLTest 不跟随跳转。节点的 `skip-cert-verify` 由 Mihomo 按节点配置处理。配置脚本文件的下载受应用规则约束，脚本运行时的 XHR 使用独立客户端，不经过 Dio 的跳转检查。

## 地理资源更新

- 订阅的 `geo-auto-update` 和按小时计的 `geo-update-interval` 在配置合成中保留。Android 嵌入式内核未注册 Mihomo 独立程序的小时更新任务，重载配置不会启动新的后台循环。
- [应用计划](../lib/services/resources/resource_update_plan.dart)只在打开资源页时检查。默认每 7 天，可选 1 天、3 天或关闭。订阅字段不会改变此计划。关闭后仍可手动更新。
- GEOIP、GEOSITE、MMDB 和 ASN 分别记账，按内核生效的资源地址更新。确认成功才推进该项周期，内容相同也可成功。失败后按项退避，手动操作可提前重试。旧版整批时间不能证明单项成功，升级后首次打开可能重新检查。

## 智能暂停与网络恢复

- 智能暂停可由可信 IP/CIDR 或选中的前台应用触发。应用条件需要使用情况访问权限。离开选中应用后保留 30 秒，再和可信网络条件一起判断是否恢复。手动停止结束会话，手动恢复临时压制自动暂停，直到触发条件解除。
- 启用切换清理时，物理网络切换、公共 Wi-Fi 完成认证、网络重新可用或部分同网络地址变化可触发恢复。恢复先重置 DNS 传输，再关闭已跟踪的业务连接。
- 观察到出站网络变化后，Android 通知内核重置 DNS 传输并推进网络版本。支持的代理协议和复用传输按版本隔离底层连接，具体范围见 [Mihomo 补丁](../core/patches/mihomo/README.md)。主动关闭已跟踪业务连接仍由切换清理开关控制。

入口：[网络观察](../android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt) · [前台应用观察](../android/service/src/main/java/com/follow/clash/service/ForegroundAppObserver.kt) · [Go 连接管理](../core/hub.go)

## 媒体检测与界面

- GPT、YouTube 和健康检测各自独立运行。进入媒体检测页不会发起 GPT 或 YouTube 检测。健康检测限制并发，复用有效缓存，并跳过冷却中的节点。
- GPT 的 trace 只观测请求地区。clean 表示地区通过内置规则，无法证明账号可登录或完整对话可用。
- YouTube 页面响应、地区、Premium 标记与推断分开解释。仅明确的 CN 地区与确认状态一致时计数。正文中的 google.cn 字样只算推断，Premium 不可用仍保留原地区。历史排序和缓存期限沿用原候选分组，原样本在读取时重新判定。
- 内核调用计时默认关闭。开启后只记录方法、耗时、已编码字符串长度和返回类别，收到响应仍需按命令检查业务结果。此约束覆盖 Dart 调用计时和等待就绪错误。
- UI 使用 Material `TextTheme` 和 `SurgeTypography` 语义角色。修改全局字阶从主题定义入手，组件沿用现有角色。

入口：[媒体检测回归](../test/views/profiles/media_check_test.dart) · [字体主题](../lib/theme/typography/) · [字体检查](../test/theme/typography/)
