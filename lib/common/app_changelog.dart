import 'dart:ui' show Locale;

class AppChangelogEntry {
  const AppChangelogEntry({
    required this.version,
    required this.date,
    required this.changes,
    this.enChanges,
  });

  final String version;
  final String date;
  final List<String> changes;
  final List<String>? enChanges;

  List<String> changesForLocale(Locale locale) {
    if (locale.languageCode != 'zh' && enChanges != null) {
      return enChanges!;
    }
    return changes;
  }
}

const appChangelogEntries = <AppChangelogEntry>[
  AppChangelogEntry(
    version: 'v2.3.3',
    date: '2026-12-30',
    changes: [
      '修复 VPN 未启动时更新 GeoIP、GeoSite、MMDB 与 ASN 资源失败的问题，资源列表隐藏原始链接，编辑弹窗支持查看与一键重置，同步提示区分「已更新」与「已是最新」，失败时展示脱敏后的真实错误。',
      '修复首次安装直接通过通知栏快捷开关启动失败的问题，停机状态下修改的配置在快捷开关拉起时立即生效且不再被旧配置回滚。',
      '补齐 Android 单进程被系统低内存回收后的自恢复与内存压力后台 GC，优化息屏期间前台应用监听与后台健康观测的功耗，通知栏小图标统一为单色图标。',
      '修复备份恢复时单订阅覆写与 Tailscale 作用域映射丢失的问题，删除订阅时同步清理历史运行配置缓存。',
      '统一 MCP 服务按当前订阅生效的覆写范围，补齐英文界面翻译并统一更新日志弹窗与运行体检页的扁平化样式。',
    ],
    enChanges: [
      'Fixed GeoIP, GeoSite, MMDB, and ASN updates when the VPN is stopped; hid raw URLs from resource rows, added effective-URL editing and reset, distinguished "updated" vs. "up to date", and surfaced redacted core errors.',
      'Fixed Quick Settings tile cold-start failures on fresh installs and ensured edits made while stopped apply immediately on tile start instead of rolling back.',
      'Added single-process low-memory recovery and throttled background Go GC on memory pressure, suspended foreground-app polling and health observations while screen-off, and switched the status-bar icon to monochrome.',
      'Preserved per-profile overrides and Tailscale scope mappings across backup restores and cleaned up runtime configuration snapshots when deleting profiles.',
      'Aligned MCP overrides with per-profile scoping, completed English translations, and unified flat styling in the changelog dialog and diagnostics screen.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.3.2',
    date: '2026-12-30',
    changes: [
      '更新 Mihomo 内核至 v1.19.36，合并 Android 单进程架构，改善切网、休眠与后台断流。',
      '新增「划掉最近任务保持连接」开关，修复开启「隐藏最近任务」后后台断开 VPN 的问题。',
      '重构订阅覆写中心，支持 JS 脚本、附加规则与高级 YAML 三层叠加，YAML 对比与预览支持自动换行和缩放。',
      '设置改为按当前订阅生效，精简冗余开关并统一单层卡片、弹窗与右上角重置布局。',
      '优化 Tailscale 家庭网络切网自愈，新增控制面与 DERP 前置代理、设备列表及 Disco Ping。',
      '修复仪表盘规则命中读取失败、三站延迟 YouTube 国旗缺失、代理单双栏重置与快速退后台设置未落盘。',
    ],
    enChanges: [
      'Updated Mihomo core to v1.19.36 and unified Android into a single-process architecture for steadier network handover and background stability.',
      'Added "Keep VPN after swipe" and fixed Hide from Recents unexpectedly disconnecting the VPN in the background.',
      'Rebuilt Profile Overrides with composable JS scripts, added rules, and YAML patches, plus word-wrap and pinch zoom in YAML diff and preview.',
      'Scoped settings to the active profile, trimmed redundant toggles, and unified flat cards, dialogs, and top-right reset actions.',
      'Improved Tailscale handover recovery and added control/DERP proxy routing, device list, and Disco Ping.',
      'Fixed Dashboard rule hits readout, YouTube flag detection, proxy column persistence across restarts/updates, and immediate save on backgrounding.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.3.1',
    date: '2026-12-25',
    changes: [
      '修复订阅原地更新删除历史已选节点后激活失败的问题，自动回退到默认或首项并保留其他分组选择。',
      '家庭网络支持绑定家庭 Wi-Fi，优先直连已选的本地目标。',
      '恢复应用内下载更新，支持 Beta 与正式版升级。',
      '修复手动恢复代理前未重新确认 VPN 权限与会话状态的问题。',
    ],
    enChanges: [
      'Fixed profile update activation failure when a previously selected node is removed; falls back to the default or first node while preserving other groups.',
      'Home Network now supports binding home Wi-Fi to prefer direct connections to selected local targets.',
      'Restored in-app update downloads for both Beta and stable releases.',
      'Fixed manual proxy resume not re-verifying VPN permission and session state beforehand.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.3.0',
    date: '2026-12-24',
    changes: ['修复扫码无响应，扫描订阅二维码后自动填写名称和链接并添加到订阅列表。'],
    enChanges: [
      'Fixed unresponsive QR code scanning; scanning a subscription QR code now fills in the name and URL and adds it automatically.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.9',
    date: '2026-12-24',
    changes: [
      '更新 Mihomo 内核至 v1.19.35，默认使用 Mips 协议栈。',
      '新增 Tailscale 家庭网络，支持随代理连接并自动识别家庭网段。',
      '新增 MCP 服务，可通过 AI 助手查看连接、检测节点和排查网络问题。',
      '工具页新增分组和搜索，DNS、网络和流量规则可共用或按订阅单独设置。',
      '支持对比和编辑 YAML 配置，新增备用 DNS 按需查询和 Fake-IP 映射选项。',
      '代理组可单独恢复订阅默认选择，优化节点列表和流媒体检测结果展示。',
      '优化仪表盘布局、流量趋势和规则命中统计，减少离开页面后的刷新。',
      '智能暂停支持匹配手机和 Wi-Fi 网关地址，通知栏同步显示暂停状态。',
      '恢复备份前可预览内容，选择合并或覆盖本机订阅。',
      '优化订阅和资源自动更新，修复请求列表未实时刷新的问题。',
    ],
    enChanges: [
      'Updated Mihomo core to v1.19.35 with the Mips TUN stack enabled by default.',
      'Added Tailscale Home Network with proxy-linked startup and automatic subnet discovery.',
      'Added MCP server so AI assistants can inspect connections, test nodes, and diagnose issues.',
      'Added grouping and search on the Tools page; DNS, Network, and Traffic Rules support shared or per-profile settings.',
      'Added YAML diffing and editing, on-demand fallback DNS queries, and Fake-IP mapping options.',
      'Added per-group reset to profile defaults and improved node list and streaming check displays.',
      'Refined Dashboard layout, traffic trends, and rule hit stats while reducing off-screen refreshes.',
      'Smart Pause now matches device and Wi-Fi gateway addresses and shows pause status in the notification.',
      'Added backup restore preview with merge or overwrite options.',
      'Improved automatic profile and resource updates and fixed live refresh in the Requests view.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.8',
    date: '2026-12-20',
    changes: [
      '全新界面设计，重塑导航、卡片、弹窗与交互动效，优化深色模式体验。',
      '全新仪表盘，支持长按编辑、自由排列及个性化信息组件。',
      '新增多款可切换的应用图标。',
      '优化网络切换、智能暂停及代理异常恢复机制。',
      '改善节点健康检测、流媒体检测及策略组选择的准确性。',
      '增强订阅更新、备份恢复及应用更新的安全性与可靠性。',
      '修复多项已知问题，提升整体运行稳定性。',
    ],
    enChanges: [
      'Redesigned UI with refreshed navigation, cards, dialogs, motion, and dark mode polish.',
      'New Dashboard supporting long-press editing, custom arrangement, and modular widgets.',
      'Added multiple switchable app launcher icons.',
      'Improved network handover, Smart Pause, and proxy recovery.',
      'Improved accuracy of health checks, streaming checks, and proxy group selection.',
      'Enhanced security and reliability for profile updates, backup/restore, and app updates.',
      'Fixed multiple known issues to improve overall stability.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.7',
    date: '2026-12-11',
    changes: [
      '更新 Mihomo 内核至 v1.19.34。',
      '改善 Wi-Fi 与移动数据切换后的恢复，隔离旧网络的代理连接和 DNS 查询。',
      '修复建连取消与首包握手超时，修复 VPN 接管后端口残留及连接状态误报。',
    ],
    enChanges: [
      'Updated Mihomo core to v1.19.34.',
      'Improved recovery after Wi-Fi/cellular switches by isolating stale connections and DNS queries.',
      'Fixed connection cancellation, first-packet handshake timeouts, leftover ports, and false connection status after VPN takeover.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.6',
    date: '2026-10-28',
    changes: [
      '更新 Mihomo 内核至最新稳定版 v1.19.33。',
      '优化公共 Wi-Fi 认证完成及网络恢复后的连接清理，减少失效连接残留。',
      '统一节点与策略组面板样式，修复访问控制设置对齐问题。',
    ],
    enChanges: [
      'Updated Mihomo core to stable v1.19.33.',
      'Improved connection cleanup after captive portal login and network recovery.',
      'Unified proxy and group panel styling and fixed Access Control alignment.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.5',
    date: '2026-10-15',
    changes: ['修复v2.2.4引入的bug，完善智能暂停体验。'],
    enChanges: ['Fixed issues introduced in v2.2.4 and refined Smart Pause.'],
  ),
  AppChangelogEntry(
    version: 'v2.2.4',
    date: '2026-10-14',
    changes: [
      '新增按应用触发的智能暂停，兼容少数启动时检测 VPN 环境的应用。',
      '更新 Mihomo 内核至最新稳定版 v1.19.32。',
    ],
    enChanges: [
      'Added per-app Smart Pause triggers for apps that check VPN status on launch.',
      'Updated Mihomo core to stable v1.19.32.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.3',
    date: '2026-09-12',
    changes: ['优化界面长按反馈显示'],
    enChanges: ['Improved long-press visual feedback.'],
  ),
  AppChangelogEntry(
    version: 'v2.2.2',
    date: '2026-09-11',
    changes: [
      '解决了一些影响使用体验的bug',
      '修复订阅排序偶发失效',
      '调整主题色彩预设',
      '优化首次订阅导入的内核预热',
      '优化UI文案显示',
      '减少弹窗噪音',
    ],
    enChanges: [
      'Fixed several usability bugs.',
      'Fixed intermittent profile reordering failure.',
      'Adjusted theme color presets.',
      'Improved core warm-up on initial profile import.',
      'Polished UI copy and formatting.',
      'Reduced dialog noise.',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.2.1',
    date: '2026-09-10',
    changes: ['修复网络、DNS、自定义规则等设置未正确生效的问题；优化仪表盘延迟数值显示，避免文字拥挤或裁切。'],
  ),
  AppChangelogEntry(
    version: 'v2.2.0',
    date: '2026-09-09',
    changes: ['优化大量订阅下代理界面卡顿问题', '整理了一些启动链路上的时序问题'],
  ),
  AppChangelogEntry(
    version: 'v2.1.9',
    date: '2026-09-07',
    changes: ['降低订阅同步内存占用', '优化代理被回收后的恢复'],
  ),
  AppChangelogEntry(
    version: 'v2.1.8',
    date: '2026-09-07',
    changes: ['提升代理留存能力，优化后台低内存回收'],
  ),
  AppChangelogEntry(
    version: 'v2.1.5',
    date: '2026-09-02',
    changes: [
      '优化代理页超长节点名称显示，卡片折叠展开滚动动画，节点卡片长按显示叶子节点全称',
      '修复双开、分身应用网络受限',
      '更新版本号',
      '优化应用内更新检查与下载，GitHub 访问受限时自动使用加速线路并校验 APK 完整性',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.1.4',
    date: '2026-09-01',
    changes: ['优化流媒体检测YouTube检测结果'],
  ),
  AppChangelogEntry(
    version: 'v2.1.3',
    date: '2026-08-31',
    changes: ['优化代理留存能力', '优化仪表盘UI显示'],
  ),
  AppChangelogEntry(
    version: 'v2.1.2',
    date: '2026-08-25',
    changes: ['优化显示体验', '提升静态色彩模式下的视觉效果'],
  ),
  AppChangelogEntry(
    version: 'v2.1.1',
    date: '2026-08-25',
    changes: [
      '优化 VPN 启停、服务连接及状态同步，减少后台运行、界面重建和首次启动时的异常状态。',
      '优化订阅与配置更新链路，加强 Mihomo 配置校验与字段保护，降低更新失败或配置被意外覆盖的风险。',
      '优化代理组、节点更新及延迟预热流程，减少配置切换时的竞争与等待，提升日常使用流畅度。',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.1.0',
    date: '2026-08-21',
    changes: [
      '重构 Mihomo 配置兼容逻辑，提升原生配置的兼容性与稳定性。',
      '优化代理组选择、节点固定及状态同步，更贴近 Mihomo 原生行为。',
      '优化网络诊断、智能暂停与 VPN 运行逻辑，提升日常使用稳定性。',
      '优化启动、页面切换和后台任务，降低不必要的资源占用。',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.0.9',
    date: '2026-08-17',
    changes: [
      '优化英文界面文案与文字缩放适配，减少多处文本截断。 优化流媒体检测界面及模式选择菜单显示。 修复 Worker 备份恢复时误清空脚本、规则和策略组的问题。 优化订阅类型标签与订阅名称的对齐效果。',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.0.8',
    date: '2026-07-24',
    changes: ['修复仅统计代理流量 优化订阅卡信息布局'],
  ),
  AppChangelogEntry(
    version: 'v2.0.7',
    date: '2026-07-22',
    changes: [
      'changelog207Item1',
      'changelog207Item2',
      'changelog207Item3',
      'changelog207Item4',
    ],
  ),
  AppChangelogEntry(
    version: 'v2.0.5',
    date: '2026-07-19',
    changes: ['changelog205Item1', 'changelog205Item2', 'changelog205Item3'],
  ),
  AppChangelogEntry(
    version: 'v2.0.4',
    date: '2026-07-17',
    changes: ['changelog204Item1', 'changelog204Item2', 'changelog204Item3'],
  ),
];

const lastShownChangelogVersionKey = 'lastShownChangelogVersion';

bool shouldShowChangelogAfterUpdate({
  required bool wasUpdated,
  required String? lastShownVersion,
  List<AppChangelogEntry> entries = appChangelogEntries,
}) {
  if (!wasUpdated || entries.isEmpty) return false;
  return lastShownVersion != entries.first.version;
}
