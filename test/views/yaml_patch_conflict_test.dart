import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/advanced_page.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/dns_page.dart';
import 'package:fl_clash/views/config/sniffer_page.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'config_page_harness.dart';

const _release = '解除高级覆写控制';
const _tcp = 'TCP 并发连接';

Future<void> _tap(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'TCP concurrent cancellation keeps YAML, accepting releases only that key',
    (t) async {
      const retained = '# retained\nprofile: {store-fake-ip: true}\n';
      final edits = const ConfigOverrides.empty().setYamlPatch(
        configTestScope,
        'tcp-concurrent: false\n$retained',
      );
      final c = await mountConfigPage(t, const AdvancedPage(), edits: edits);
      ConfigSwitchTile tile() => t.widget<ConfigSwitchTile>(
        find.widgetWithText(ConfigSwitchTile, _tcp),
      );
      expect(tile().value, false);
      await _tap(t, _tcp);
      expect(find.byType(CommonDialog), findsOneWidget);
      expect(find.text(_release), findsWidgets);
      await _tap(t, '取消');
      expect(c.read(configOverridesProvider), edits);
      expect(tile().value, false);
      await _tap(t, _tcp);
      await _tap(t, _release);
      final entry = c.read(configOverridesProvider).profiles[configTestScope]!;
      expect(entry.yamlPatch, retained);
      // With tcp-concurrent defaulting to true, releasing the false patch
      // restores the inherited true value without storing a redundant override.
      expect(entry.fields, isEmpty);
      expect(tile().value, true);
    },
  );

  for (final (page, title, patch) in [
    (const SnifferPage(), '启用流量嗅探', 'sniffer: {enable: true}'),
    (const DnsPage(), 'IPv6 解析', 'dns:\n  ipv6: true'),
  ]) {
    testWidgets('$title reset button restores an inherited value under YAML', (
      t,
    ) async {
      final edits = const ConfigOverrides.empty().setYamlPatch(
        configTestScope,
        patch,
      );
      final c = await mountConfigPage(
        t,
        page,
        edits: edits,
        source: const {'ipv6': true},
      );
      await t.scrollUntilVisible(
        find.text(title),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(find.text(title));
      await t.tap(find.byTooltip('恢复订阅默认'));
      await t.pumpAndSettle();
      expect(find.byType(CommonDialog), findsOneWidget);
      await _tap(t, _release);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    });
  }

  testWidgets('a personal DNS remains editable on the current profile', (
    t,
  ) async {
    const url = 'https://dns.nextdns.io/abc?custom=demo';
    final c = await mountConfigPage(
      t,
      const DnsPage(),
      source: const {
        'dns': {
          'enable': true,
          'nameserver': ['9.9.9.9'],
        },
      },
      height: 1400,
    );
    await t.tap(find.byTooltip('编辑此订阅配置'));
    await t.pumpAndSettle();
    await _tap(t, '节点域名 DNS');
    await t.enterText(find.byType(TextField), url);
    await _tap(t, '保存');
    final result = c.read(configOverridesProvider);
    expect(result.global, isEmpty);
    expect(
      result.profiles[configTestScope]!.fields['dns.proxy-server-nameserver'],
      [url],
    );
  });
}
