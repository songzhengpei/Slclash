import 'package:fl_clash/common/app_changelog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('v2.3.3 announces the updates since v2.3.2', () {
    expect(appChangelogEntries.first.version, 'v2.3.3');
    expect(appChangelogEntries.first.date, '2026-12-30');
    expect(appChangelogEntries.first.changes, hasLength(5));
    expect(appChangelogEntries.first.enChanges, hasLength(5));
  });

  test('keeps the history through v2.3.2, v2.3.1 and v2.3.0', () {
    final prev232 = appChangelogEntries[1];
    expect(prev232.version, 'v2.3.2');
    expect(prev232.date, '2026-12-30');
    expect(prev232.changes, hasLength(6));
    expect(prev232.enChanges, hasLength(6));

    final prev = appChangelogEntries[2];
    expect(prev.version, 'v2.3.1');
    expect(prev.date, '2026-12-25');
    expect(prev.changes, [
      '修复订阅原地更新删除历史已选节点后激活失败的问题，自动回退到默认或首项并保留其他分组选择。',
      '家庭网络支持绑定家庭 Wi-Fi，优先直连已选的本地目标。',
      '恢复应用内下载更新，支持 Beta 与正式版升级。',
      '修复手动恢复代理前未重新确认 VPN 权限与会话状态的问题。',
    ]);
    final history = appChangelogEntries.skip(3).toList();
    expect(history.first.version, 'v2.3.0');
    expect(history.first.date, '2026-12-24');
    expect(history.first.changes, ['修复扫码无响应，扫描订阅二维码后自动填写名称和链接并添加到订阅列表。']);
    expect(history[1].version, 'v2.2.9');
    expect(history[1].date, '2026-12-24');
    expect(history[1].changes, [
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
    ]);
    expect(history[2].version, 'v2.2.8');
    expect(history[2].date, '2026-12-20');
    expect(history[2].changes, [
      '全新界面设计，重塑导航、卡片、弹窗与交互动效，优化深色模式体验。',
      '全新仪表盘，支持长按编辑、自由排列及个性化信息组件。',
      '新增多款可切换的应用图标。',
      '优化网络切换、智能暂停及代理异常恢复机制。',
      '改善节点健康检测、流媒体检测及策略组选择的准确性。',
      '增强订阅更新、备份恢复及应用更新的安全性与可靠性。',
      '修复多项已知问题，提升整体运行稳定性。',
    ]);
    expect(history[3].version, 'v2.2.7');
    expect(history[3].date, '2026-12-11');
    expect(history[3].changes, [
      '更新 Mihomo 内核至 v1.19.34。',
      '改善 Wi-Fi 与移动数据切换后的恢复，隔离旧网络的代理连接和 DNS 查询。',
      '修复建连取消与首包握手超时，修复 VPN 接管后端口残留及连接状态误报。',
    ]);
    expect(history[4].version, 'v2.2.6');
    expect(history[4].changes, [
      '更新 Mihomo 内核至最新稳定版 v1.19.33。',
      '优化公共 Wi-Fi 认证完成及网络恢复后的连接清理，减少失效连接残留。',
      '统一节点与策略组面板样式，修复访问控制设置对齐问题。',
    ]);
    expect(history[5].version, 'v2.2.5');
    expect(
      appChangelogEntries.map((entry) => entry.version),
      isNot(contains('v2.1.6')),
    );
    expect(
      appChangelogEntries.map((entry) => entry.version),
      isNot(contains('v2.1.7')),
    );
  });

  test('fresh installs do not show the changelog automatically', () {
    expect(
      shouldShowChangelogAfterUpdate(wasUpdated: false, lastShownVersion: null),
      isFalse,
    );
  });

  test('an updated install shows the latest changelog once', () {
    expect(
      shouldShowChangelogAfterUpdate(wasUpdated: true, lastShownVersion: null),
      isTrue,
    );
    expect(
      shouldShowChangelogAfterUpdate(
        wasUpdated: true,
        lastShownVersion: appChangelogEntries.first.version,
      ),
      isFalse,
    );
  });
}
