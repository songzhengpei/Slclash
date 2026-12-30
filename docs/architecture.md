# SlClash 运行架构

## 代理与控制

- Android `VpnService` 配置地址、路由、应用范围和 MTU，将 TUN 文件描述符交给 Go。Go 包装层接入 Mihomo TUN 栈，并通过原生回调保护出站 socket，避免这些连接再次进入 VPN。
- Mihomo 处理 DNS、规则和策略组，建立出站连接并转发 TCP/UDP。Flutter 通过 Android 服务管理配置、会话和运行状态。
- Android 原生服务确认 VPN 会话。虚拟网卡建立且 TUN 启动后，原生服务生成 [VpnReceipt](../android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt)。Flutter 重建时同步原生会话，[校验回执](../lib/services/settings/vpn_receipt.dart)时只接受与当前运行会话匹配的结果。排查时按 [TUN 契约](android-tun-contract.md)分别确认服务、接管和业务连通性。
- 策略组、代理选择和检测从内核运行时读取数据。使用 `getRuntimeLeafProxies()` 获取包含 Provider 节点的叶子列表。
- 内核调用计时默认关闭。开启后只记录方法、耗时、已编码字符串长度和返回类别，收到响应仍需按命令检查业务结果。此约束覆盖 Dart 调用计时和等待就绪错误。排查现场记录见[运行体检](beta-diagnostics.md)。
- 默认从最近任务划掉应用时停止代理服务；在「工具 → 应用」开启「划掉最近任务保持连接」（`keepVpnOnTaskRemoved`）或开启「从最近任务中隐藏」（`hidden`）时，`VpnController.onTaskRemoved` 忽略任务移除回调以保持 VPN 连接（避免 Android 后台自动裁剪隐藏任务导致断流）。运行中的 `VpnService` / `CommonService` 返回 `START_STICKY`，在实例复用和系统重启（`intent == null`）路径先履行前台服务提升再按策略恢复或优雅停机，`onDestroy` 收尾受限于短超时以防主线程 ANR。
- 单进程内 Go 包装层对会触发 Mihomo `log.Fatalln` / `os.Exit(1)` 的入口（如 `handleGetCountryCode` 中的 `mmdb.IPInstance()`）前置初始化与文件校验守卫，防止冷启竞态或损坏数据库直接杀掉主进程。

入口：[VpnService](../android/service/src/main/java/com/follow/clash/service/VpnService.kt) · [VpnController](../android/service/src/main/java/com/follow/clash/service/VpnController.kt) · [Go TUN](../core/tun/tun.go) · [Dart CoreController](../lib/core/controller.dart)

## 运行配置

- 常用布尔设置直接切换，选项和输入使用短表单。高级字段集中到生效 YAML 预览与按订阅覆写，避免为整个内核生成通用表单。Android 不消费的桌面端口和控制管道留在原文，不提供无效开关。涉及认证的配置只在所属订阅处理。
- 页面、恢复和 MCP 都可提交编辑。[偏好监听](../lib/providers/settings_apply.dart)将变化交给应用队列。订阅切换与运行设置共享 [RuntimeConfigCommitOwner](../lib/services/mihomo_config/runtime_config_commit.dart) 的代次和提交租约，确保最后检查与写入串行。拆分业务动作时必须共享同一个提交所有者。

- [ConfigPipeline](../lib/services/mihomo_config/config_pipeline.dart) 以[同一份订阅快照](../lib/services/mihomo_config/source_config.dart)的原文和 Mihomo 归一化结果为底，保留原文独有的字段。`proxies`、`proxy-groups`、`listeners` 中的对象按 `name` 合并。合成和预览均不改写订阅原文。
- 按订阅支持三层可叠加覆写（`JS 脚本 → 附加规则 → yamlPatch`）：[配置合成流程](../lib/providers/actions/setup_action.dart)先在归一化副本上执行 JS 脚本并合并差异回原文，再叠加附加规则与自定义策略组，随后补齐移动端所需的 DNS、端口等缺项，再依次应用 [ConfigOverrides](../lib/services/mihomo_config/config_overrides.dart) 的全局覆写（方案 B）与当前订阅的结构化 `fields` 及高级覆写 `yamlPatch`，最后处理端口避让、追加系统 DNS 和应用托管字段。
- 旧版 `PatchClashConfig` 只提供本机 `tun` 与 `geoXUrl` 参数（用户自定义 `geox-url` 键会写入合成配置，未改动键与未知兄弟字段保留订阅原文）。缺项按固定默认值补齐，不继承旧局域网开关、DNS 地址或端口。缺项时客户端补入 `tcp-concurrent: true`、`unified-delay: true`、`log-level: warning` 并标注「自动补全」；`find-process-mode` 沿用内核默认值 `strict`。订阅已显式声明的值（含 `false`）保持原文。源订阅未启用 `dns.enable: true` 时，自动补全 `dns.enable: true`、`dns.enhanced-mode: fake-ip`、`default-nameserver: [223.5.5.5, 119.29.29.29]`、`nameserver: [https://doh.pub/dns-query, https://dns.alidns.com/dns-query]`（不再混入明文 `system://`，由本机 `追加系统 DNS` 控制）、最小必要 `fake-ip-filter` 与无历史脏条目的 `nameserver-policy`（仅保留 `geosite:cn`），并标注「自动补全」。
- 附加分流规则运行时查询顺序与 UI 列表从上到下保持一致（`order ASC`），且当前订阅附加规则优先于全局附加规则。
- `globalState.ua`（订阅下载请求 UA）与配置合成管线统一读取 `ConfigOverrides` 中的有效 `global-ua`（当前订阅 `yamlPatch` > 当前订阅 `fields` > 全局覆写 > 应用默认 UA）。
- `ConfigOverrides.global` 采用方案 B 全局白名单（`globalOverrideWhitelist`），仅保留 `mode`、`mixed-port`、`allow-lan`、`external-controller` 四项跨订阅全局设置；其余可编辑 Mihomo 字段均归属当前订阅作用域。`ConfigOverrides.profiles[scopeKey]` 按订阅 ID 和来源标记隔离，先应用结构化 `fields`，再合并高级覆写 `yamlPatch`。同网址刷新保留覆写，更换来源后不沿用旧覆写。
- 设置页修改或恢复受高级覆写控制的字段时，[确认后移除冲突路径](../lib/views/config/config_override_actions.dart)并一次提交。保留其他键和注释。无法安全处理 YAML 别名时中止，交由用户在高级覆写中编辑。
- [应用内请求](../lib/common/http.dart)、仪表盘诊断和更新参数通过 [effectiveMixedPortProvider](../lib/providers/state.dart) 读取已确认运行配置的混合端口。尚无运行记录时，依次查找当前订阅和全局覆写、合成结果、默认端口 7890。自动分配时使用避让后的端口。
- [EffectiveConfig](../lib/services/mihomo_config/effective_config.dart) 提供运行与预览共用的 YAML。设置页通过 `EffectiveField` 读取生效值、配置值、来源和限制。顶层 `ipv6` 关闭时限制 `dns.ipv6`，保留用户设置的 DNS 解析偏好。
- Android VPN 虚拟网卡的 IPv6 地址族跟随生效 YAML 的 `ipv6`。[启动和编辑设置](../lib/services/settings/settings_contract.dart)时从生效配置生成 VPN 参数。运行中地址族变化时重建网卡，[切换或刷新订阅](../android/service/src/main/java/com/follow/clash/service/ProfileIpv6.kt)时在同一会话锁内提交配置和网卡变更，提交失败时尝试恢复原网卡。
- 仪表盘通过 [effectiveModeProvider](../lib/providers/state.dart) 与[流量与规则](../lib/views/config/traffic_rules_page.dart)使用同一生效模式。仪表盘切换模式时一次写入全局 `mode` 并清除当前订阅冲突的模式覆写，其他订阅的局部设置保留。
- [设置应用队列](../lib/services/settings/settings_apply_queue.dart)分别跟踪已保存的偏好和已确认的运行配置。仅变更 `mode`、`allow-lan`、`log-level` 等热字段时，[运行提交](../lib/services/settings/settings_commit.dart)核对变更前后的 YAML，只发送已变更的字段。无法确认仅有热字段变化时重载配置。应用失败时按原会话和配置版本回退，保留后续编辑。
- 方案 B 下 DNS 服务器、策略值、域名过滤规则与 Hosts 均按当前订阅作用域保存并单独校验；共享端点安全校验仍拒绝含凭据、个人路径、查询参数、私有标识子域或 DNS Stamp 的地址。
- `authentication` 只允许单订阅覆写。账号列表、[配置 YAML](../lib/views/config/yaml_studio_page.dart) 的原文与生效预览、差异对比和覆写编辑均[隐藏密码](../lib/views/config/authentication_mask.dart)。保存时只按原位置还原未改动的密码占位符。[规则集详情和分流页 YAML 摘要](../lib/views/config/traffic_rules_views.dart)仅展示规则集名称、类型、行为和来源协议与主机，省略凭据、路径、参数和请求头。

入口：[订阅规则合成](../lib/common/task.dart) · [字段所有权](../lib/services/mihomo_config/runtime_config_patch.dart) · [配置提交](../lib/services/mihomo_config/runtime_config_commit.dart)

## 家庭网络

在「工具 → 网络与 VPN → Tailscale」配置。随代理连接默认关闭。首次启动规则模式代理，打开开关或点「Tailscale 账号」后在系统浏览器登录。返回页面后自动刷新状态。若需要管理员批准，先在 Tailscale 管理台批准设备。无需修改订阅或创建密钥。

- [本机设置](../lib/services/home_network.dart)与设备身份保存在 Android 私有 no_backup 目录。新配置默认允许所有订阅，含后续新增的订阅。手动限定后按订阅 ID 和来源标识授权，升级保留已有范围。只有前台主动操作会打开登录页。[账号查询](../core/home_account.go)检查当前会话、来源和设置版本。仅登录请求可返回官方设备授权地址，普通状态查询只返回状态、候选网段、本机与同网设备信息。[托管补丁](../core/patches/mihomo/tailscale-managed-login.patch)在源头关闭该实例的两种 tsnet 日志，并将 Android `netns` 保护钩子、默认路由更新与物理切网信号接入 `netmon` / `magicsock`（含 `InjectEvent`、`Rebind`/`ReSTUN` 与启动期滞后切网重放）。「注销账号」关闭随代理连接并移除本机身份，保留家庭网络设置，不会在管理后台撤销设备。
- 登录后返回设置页，开启「访问家庭子网」且尚未设置目标时，会自动选择 Tailscale 报告的私网 IPv4 主路由。已有地址或手动清空后不会自动改写。可在「目标地址」选择网段或添加单机 IP、CIDR、完整 MagicDNS 名称；单独开启「访问 Tailscale 设备」开关即可自动纳入 `100.64.0.0/10` 与 `fd7a:115c:a1e0::/48` 设备网段，并在[状态与设备页](../lib/views/config/tailscale_devices.dart)查看本机与节点在线状态、发起本地 Disco Ping。空列表允许登录，不添加分流规则。家庭子网需要常在线的子网路由器发布网段、路由获准且访问策略允许。请避免与本地网络重叠。分应用范围和 VPN 绕过设置仍然有效。
- 仅向最终运行文档绑定本机配置版本、来源、启用的目标及按订阅保存的[控制面/DERP 代理选择](../lib/views/config/tailscale_proxy_picker.dart)（`DialerProxy` 仅作用于 TCP 控制与 DERP 拨号，UDP WireGuard P2P 保持直连）。订阅原文、覆写、预览和统一备份不包含客户端托管节点。[Go 包装层](../core/home_plan.go)在上游完成分组后添加受限出口和优先规则。关闭「访问家庭子网」会暂停私网 IPv4 规则和相关检测，保留已选地址和 Tailscale 设备规则。完整 MagicDNS 主机名使用对应出站的专用 DNS 策略。代理组、全节点测速和媒体检测排除托管实例。直连或全局模式不执行家庭分流，家庭目标遵循当前模式。
- 「家庭网络本地优先」默认关闭，复用「目标地址」。用户确认后在本机保存 Wi-Fi 名称、默认网关和前缀长度。仅当已授权的私网 IPv4 目标也在本机直连网段时，[本地出站](../core/home_wifi.go)才会请 [Android](../android/service/src/main/java/com/follow/clash/service/HomeWifi.kt) 核对当前 Wi-Fi 并绑定套接字。名称、网关或前缀变化、无法读取身份或绑定失败时沿用 Tailscale。更换绑定需用户确认，不随切网修改。关闭本地优先会清除绑定，关闭「访问家庭子网」仅暂停使用。智能暂停条件独立。
- [托管出站](../core/home_session.go)随原生监听启动和关闭，不依赖 Flutter 常驻或 TCP 测试。「已连接」代表 Tailscale 已进入运行状态并取得地址。「连接检测」可选，清空检测地址即可取消。仅对选定目标建立 TCP 连接，不发送业务数据。失败后按 5、15、45 秒有限重试，切网或手动操作可重新检测。服务不可达不能单独判定账号失效。
- 电脑端用 `go -C core test "-tags=with_gvisor,cmfa" -run TestHome .` 检查实际构建标签下的出站生命周期。回环控制端只验证连接发起与关闭，家庭访问仍需真实网络验证。

## 订阅源与备份

- 选择订阅后，由 [CoreManager](../lib/manager/core_manager.dart) 触发一次[订阅切换](../lib/services/providers/profile_switch.dart)。同一运行版本的页面和恢复请求共享结果。配置提交后等待来源与分组就绪，失败不自动重复提交。再次选择同一订阅也按新的运行版本区分。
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
- [应用计划](../lib/services/resources/resource_update_plan.dart)由 [ResourceUpdateScheduler](../lib/services/resources/resource_update_scheduler.dart) 在 VPN 运行会话进入稳定期后自动调度检查（与页面可见性解耦），失败后按有界退避重试（1 分钟至 6 小时）。默认每 7 天，可选 1 天、3 天或关闭，订阅字段不会改变此计划。关闭后仍可手动同步，自动调度与手动更新均传入当前内核生效的资源 URL。
- GEOIP、GEOSITE、MMDB 和 ASN 分别记账，按内核生效的资源地址更新。确认成功才推进该项周期，内容相同也可成功。失败后按项退避，手动操作可提前重试。旧版整批时间不能证明单项成功，升级后首次打开可能重新检查。

## 智能暂停与网络恢复

- 暂停期间其他 VPN 应用可能取得 Android VPN 使用权。[手动恢复](../android/app/src/main/kotlin/com/follow/clash/ManualResume.kt)在暂停状态重新调用 `VpnService.prepare`，等待授权时不持有会话锁。停止操作会使等待中的请求失效。授权后核对原会话 ID 和启动时间，原生服务在锁内复核并确认 TUN 可用。失败时提示并回读原生状态，不以完整启动代替恢复。自动策略和 MCP 恢复不触发此授权流程。
- 智能暂停在 Wi-Fi 下同时匹配手机 IPv4 和默认网关，任一地址命中可信 IP/CIDR 即可触发。不同 Wi-Fi 可能使用相同的网关地址。暂停期间常驻通知显示「智能暂停中」。也可由选中的前台应用触发。应用条件需要使用情况访问权限。离开选中应用后保留 30 秒，再和可信网络条件一起判断是否恢复。手动停止结束会话，手动恢复临时压制自动暂停，直到触发条件解除。同一运行会话切换订阅、更新配置或切换节点时延续保护。配置提交成功后只把原有的网络和应用连续性凭据绑定到新版本，不把新触发条件当成原条件。进程恢复仍核对会话、配置版本、启动轮次和规则。
- 控制服务接管已有会话后，先保留待核验的手动恢复凭据，观察到连续条件才启用。降级运行时凭据绑定到最终保留的恢复配置。前台应用的命中和连续时间取自同一次观察，使用记录读取失败时最多沿用已确认的状态 30 秒，离开应用的保留期不会因此续期。锁屏冻结现有状态，解锁后重新核验。
- 启用切换清理时，物理网络切换、公共 Wi-Fi 完成认证、网络重新可用或部分同网络地址变化可触发恢复。恢复先重置 DNS 传输，再关闭已跟踪的业务连接。
- 观察到出站网络变化后，Android 通知内核重置 DNS 传输并推进网络版本。支持的代理协议和复用传输按版本隔离底层连接，具体范围见 [Mihomo 补丁](../core/patches/mihomo/README.md)。主动关闭已跟踪业务连接仍由切换清理开关控制。

入口：[网络观察](../android/service/src/main/java/com/follow/clash/service/NetworkObserver.kt) · [前台应用观察](../android/service/src/main/java/com/follow/clash/service/ForegroundAppObserver.kt) · [Go 连接管理](../core/hub.go)

## 离页与恢复

- 仪表盘按前台状态、会话和页签控制采样。遮挡、切页、暂停与停止的区别见[更新与恢复](dashboard.md#更新与恢复)。
- [订阅相对时间](../lib/views/profiles/profile_labels.dart)仅在前台配置页可见时计时，文字不变时跳过重绘，重新可见立即校正。
- [日志页](../lib/views/logs.dart)首次布局定位到末尾，保持原顺序，之后按筛选和暂停跟随状态更新。手机日志页与 MCP 通过独立租约共享内核日志流。

## 媒体检测

- 进入页面和切项只加载目标与缓存。冷启动直达当前订阅时，优先使用已确认归属的运行时节点，缺失时按代理页流程准备并保护现有 VPN。Provider 文件缓存数量不代表运行时节点数。非当前订阅和普通文件按自身配置解析。加载失败不能报零。
- GPT、YouTube 和健康检测各自运行和缓存。手动检测期间锁定参数，并发范围 1–10。健康定时观测独立调度，复用有效缓存并跳过冷却节点。切换订阅、清理单项或取消后，迟到响应不得覆盖新结果。
- 摘要只计有效样本。GPT 统计识别出地区的节点，trace 的 clean 表示地区通过内置规则，不能据此判断账号登录或对话可用。GPT 与 YouTube 各读本项 `region`，用[本地地区表](../lib/views/profiles/media_check_region.dart)显示名称，避免共享 `regionText` 串项。
- YouTube 分开解释页面响应、地区、Premium 和推断。只统计明确 CN 且确认送中的节点。正文里的 google.cn 只算推断，GL 是解析依据，Premium 不可用仍保留原地区。排序和缓存期限沿用原候选分组，读取历史样本时重新判定。
- 健康摘要统计历史稳定节点。达标率需结合样本数，一次成功可显示 100%，稳定性仍按历史判据计算。

[页面与缓存回归](../test/views/profiles/media_check_test.dart) · [地区解析](../test/views/profiles/media_check_region_test.dart) · [观测调度](../test/providers/health_observation_test.dart)

## MCP 控制面

[SlClash MCP](mcp.md) 默认关闭。端口、监听选项与密钥只保存在本机，不进入统一备份。覆写复用 `ConfigOverrides` 和 `SettingsApplyQueue` 单写者通道，保留订阅原文。地址预览与自动枚举见[局域网接入](mcp.md#三步局域网接入)，工具注册与权限见[开发约束](mcp.md#开发约束)。

## 演进与修复原则

后续修复缺陷与演进核心链路时，除保证功能与稳定性外，必须同时遵守以下工程约束，防止系统复杂度失控：

- **单一事实来源**：VPN 会话、物理网络与 DNS、代理选中项和运行配置各只保留一个权威状态拥有者；跨层与跨语言边界只做状态投影或单向事件通知，避免多处复制状态机再互相拉扯对账。
- **减法优先，拒绝防御性堆叠**：修问题先拆清根因，优先通过合并状态、收口所有权或删除冗余层来消除缺陷；禁止为了“更稳”继续叠加新锁、新围栏、新标志位、无界重试或补偿分支。若一个修复引入的复杂度高于它消除的根因，必须重新设计。
- **体验不退化**：保持冷启动、切网恢复、切换订阅和选节点路径短、响应快；禁止用全局阻塞等待、频繁全量重载或“局部异常拒载整体”（如单个空分组阻塞整页加载）换取保守安全。
- **边界隔离、内部简洁**：超时上限、格式校验和异常捕获收敛在跨层/跨语言边界（Flutter ↔ Android ↔ Go、外部订阅/网络响应），确保单次异常不锁死全局队列也不击穿事件流；边界内部保持短小直接，不写层层重复判空和无意义兜底。
- **优先平台与内核原生能力**：能用 Android 系统标准能力（如 `VpnService` 前台生命周期、`registerBestMatchingNetworkCallback`、`ApplicationExitInfo`）或 Mihomo 公开接口解决的，不自造平行追踪机制；同步控制模块边界，避免单文件继续膨胀。
- **OS 生命周期与跨边界运行时契约**：系统回调必须结合应用特性语义联合审视（如 `excludeFromRecents` 触发 `recent-task-trimmed -> onTaskRemoved` 不等同于用户划掉任务，Doze、`onRevoke` 与网络切换各自独立处理）；Go/Mihomo 边界避免无防护的隐藏接口断言并隔离 CGO panic；Flutter `MethodChannel.Result` 须通过主线程包装器遵守 `@UiThread` 契约并维护 R8/ProGuard keep 规则；单进程内所有后台协程作用域必须配置 `CoroutineExceptionHandler`，防止局部系统/广播异常击穿主进程。
