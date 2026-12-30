import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/config_hierarchy.dart';
import 'package:fl_clash/views/config/sniffer_page.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

import 'config_page_harness.dart';

const _snifferSource = {
  'sniffer': {
    'enable': true,
    'override-destination': true,
    'force-dns-mapping': true,
    'parse-pure-ip': true,
    'sniff': {
      'HTTP': {
        'ports': [80, '8080-8880'],
        'override-destination': false,
      },
      'TLS': {
        'ports': [443, 8443],
      },
      'QUIC': {
        'ports': [443],
      },
    },
    'skip-domain': ['+.example.org', 'api.example.net'],
    'force-domain': ['+.example.com'],
    'skip-src-address': ['192.0.2.0/24'],
    'skip-dst-address': ['2001:db8::/32'],
  },
};

Map<String, dynamic> _profileFields(ProviderContainer container) =>
    container
        .read(configOverridesProvider)
        .profiles[configTestScope]
        ?.fields ??
    const {};

bool _switchValue(WidgetTester tester, String title) => tester
    .widget<ConfigSwitchTile>(find.widgetWithText(ConfigSwitchTile, title))
    .value;

Future<void> _press(WidgetTester tester, String text) async {
  final matches = find.text(text);
  if (matches.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      matches,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  final target = matches.last;
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _toggleEdit(
  WidgetTester tester, {
  bool english = false,
}) async {
  final tooltip = english ? 'Edit profile settings' : '编辑此订阅配置';
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'toggles sniffer options in profile scope, dims subordinate rows, previews YAML, and resets',
    (tester) async {
      final container = await mountConfigPage(
        tester,
        const SnifferPage(),
        source: const {},
        height: 1200,
      );

      expect(find.text('流量嗅探'), findsOneWidget);
      expect(find.text('嗅探参数'), findsOneWidget);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      expect(_switchValue(tester, '启用流量嗅探'), isFalse);
      expect(
        tester
            .widget<ConfigEmphasisGroup>(find.byType(ConfigEmphasisGroup))
            .dimmed,
        isTrue,
      );

      // Read-only tap does not mutate overrides.
      await _press(tester, '启用流量嗅探');
      expect(
        container.read(configOverridesProvider),
        const ConfigOverrides.empty(),
      );
      await tester.pump(const Duration(seconds: 3));

      // Read-only list tap opens YAML preview instead of editor dialog.
      await _press(tester, '跳过嗅探域名');
      expect(find.byType(ConfigYamlDialog), findsOneWidget);
      await _press(tester, '关闭');

      await _toggleEdit(tester);
      await _press(tester, '启用流量嗅探');
      expect(_switchValue(tester, '启用流量嗅探'), isTrue);
      expect(
        tester
            .widget<ConfigEmphasisGroup>(find.byType(ConfigEmphasisGroup))
            .dimmed,
        isFalse,
      );
      expect(container.read(configOverridesProvider).global, isEmpty);
      expect(_profileFields(container)['sniffer.enable'], isTrue);

      await _press(tester, '覆盖目标地址');
      await _press(tester, '强制 DNS 映射嗅探');
      await _press(tester, '纯 IP 流量嗅探');
      expect(_profileFields(container), {
        'sniffer.enable': true,
        'sniffer.override-destination': false,
        'sniffer.force-dns-mapping': false,
        'sniffer.parse-pure-ip': false,
      });

      // AppBar YAML preview reflects profile edits.
      await tester.tap(find.byTooltip('查看生效 YAML'));
      await tester.pumpAndSettle();
      final yamlText = tester
          .widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog))
          .yaml;
      final parsed = loadYaml(yamlText) as Map;
      final sniffer = parsed['sniffer'] as Map;
      expect(sniffer['enable'], isTrue);
      expect(sniffer['override-destination'], isFalse);
      await _press(tester, '关闭');

      // Disabling page editing prompts confirmation and restores all defaults.
      await _toggleEdit(tester);
      expect(find.text('关闭流量嗅探编辑？'), findsOneWidget);
      await _press(tester, '恢复默认');
      expect(
        container.read(configOverridesProvider),
        const ConfigOverrides.empty(),
      );
      expect(_switchValue(tester, '启用流量嗅探'), isFalse);
    },
  );

  testWidgets(
    'edits, validates, and resets protocol ports in profile scope',
    (tester) async {
      final container = await mountConfigPage(
        tester,
        const SnifferPage(),
        source: _snifferSource,
        height: 1200,
      );

      expect(find.text('3 项'), findsOneWidget);
      await _toggleEdit(tester);
      await _press(tester, '嗅探协议与端口');
      expect(
        tester.widget<CommonDialog>(find.byType(CommonDialog).last).title,
        '嗅探协议与端口',
      );

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));

      await tester.enterText(fields.at(0), '70000');
      await tester.enterText(fields.at(1), '8443-443');
      await tester.enterText(fields.at(2), 'not-a-port');
      await _press(tester, '保存');
      expect(find.textContaining('1–65535'), findsNWidgets(3));
      expect(_profileFields(container), isEmpty);

      await tester.enterText(fields.at(0), '80, 8080-8880, 9000');
      await tester.enterText(fields.at(1), '');
      await tester.enterText(fields.at(2), '443，8443');
      await _press(tester, '保存');

      expect(container.read(configOverridesProvider).global, isEmpty);
      expect(_profileFields(container)['sniffer.sniff'], {
        'HTTP': {
          'ports': ['80', '8080-8880', '9000'],
          'override-destination': false,
        },
        'QUIC': {
          'ports': ['443', '8443'],
        },
      });
      expect(find.text('2 项'), findsNWidgets(2));

      await _press(tester, '嗅探协议与端口');
      await tester.tap(find.byTooltip('恢复订阅默认').last);
      await tester.pumpAndSettle();
      expect(
        container.read(configOverridesProvider),
        const ConfigOverrides.empty(),
      );
      expect(find.text('3 项'), findsOneWidget);
    },
  );

  testWidgets(
    'edits, validates, and resets domain and CIDR lists in profile scope',
    (tester) async {
      final container = await mountConfigPage(
        tester,
        const SnifferPage(),
        source: _snifferSource,
        height: 1200,
      );

      await _toggleEdit(tester);

      // Skip domains validation + save + row reset.
      await _press(tester, '跳过嗅探域名');
      expect(find.byType(ConfigListDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'invalid domain');
      await _press(tester, '保存');
      expect(find.byType(ConfigListDialog), findsOneWidget);
      expect(find.text('请输入不含空格或凭据的域名'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '+.new-skip.example');
      await _press(tester, '保存');
      expect(find.byType(ConfigListDialog), findsNothing);
      expect(container.read(configOverridesProvider).global, isEmpty);
      expect(
        _profileFields(container)['sniffer.skip-domain'],
        contains('+.new-skip.example'),
      );
      await tester.tap(find.byTooltip('恢复订阅默认'));
      await tester.pumpAndSettle();
      expect(_profileFields(container), isEmpty);

      // Force domains save + dialog reset.
      await _press(tester, '强制嗅探域名');
      await tester.enterText(find.byType(TextField), 'force.example.org');
      await _press(tester, '保存');
      expect(
        _profileFields(container)['sniffer.force-domain'],
        contains('force.example.org'),
      );
      await _press(tester, '强制嗅探域名');
      await tester.tap(find.byTooltip('恢复订阅默认').last);
      await tester.pumpAndSettle();
      expect(_profileFields(container), isEmpty);

      // Source CIDR validation + save + reset.
      await _press(tester, '跳过源 IP 网段');
      await tester.enterText(find.byType(TextField), '10.0.0.0/99');
      await _press(tester, '保存');
      expect(find.byType(ConfigListDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), '10.10.0.0/16');
      await _press(tester, '保存');
      expect(
        _profileFields(container)['sniffer.skip-src-address'],
        contains('10.10.0.0/16'),
      );
      await tester.tap(find.byTooltip('恢复订阅默认'));
      await tester.pumpAndSettle();
      expect(_profileFields(container), isEmpty);
    },
  );

  testWidgets(
    'renders English locale labels and supports editing in dark narrow viewport',
    (tester) async {
      final container = await mountConfigPage(
        tester,
        const SnifferPage(),
        source: _snifferSource,
        locale: const Locale('en'),
        dark: true,
        width: 320,
        height: 1200,
      );

      expect(find.text('Traffic sniffing'), findsOneWidget);
      expect(find.text('Sniffing options'), findsOneWidget);
      expect(find.text('Current profile · 日常线路'), findsOneWidget);
      for (final label in [
        'Enable sniffing',
        'Override destination',
        'Sniff DNS mappings',
        'Sniff IP-only traffic',
        'Sniffing protocols & ports',
        'Skip domains',
        'Force sniffing for domains',
        'Skip source networks',
        'Skip destination networks',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Edit'), findsOneWidget);

      await _toggleEdit(tester, english: true);
      expect(find.text('Editing'), findsOneWidget);

      await _press(tester, 'Sniffing protocols & ports');
      expect(find.text('HTTP ports'), findsOneWidget);
      expect(find.text('TLS ports'), findsOneWidget);
      expect(find.text('QUIC ports'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '99999');
      await _press(tester, 'Save');
      expect(
        find.text('Enter ports from 1 to 65535 or an ascending range'),
        findsOneWidget,
      );
      await tester.enterText(fields.at(0), '80, 8080');
      await _press(tester, 'Save');
      final sniff =
          _profileFields(container)['sniffer.sniff'] as Map<String, dynamic>;
      expect((sniff['HTTP'] as Map<String, dynamic>)['ports'], ['80', '8080']);

      await _press(tester, 'Skip domains');
      await tester.enterText(find.byType(TextField), 'en-skip.example');
      await _press(tester, 'Save');
      expect(
        _profileFields(container)['sniffer.skip-domain'],
        contains('en-skip.example'),
      );

      await _press(tester, 'Skip domains');
      await tester.tap(find.byTooltip('Reset').last);
      await tester.pumpAndSettle();
      expect(_profileFields(container).containsKey('sniffer.skip-domain'), isFalse);

      await tester.tap(find.byTooltip('View effective YAML'));
      await tester.pumpAndSettle();
      expect(find.text('Effective YAML'), findsOneWidget);
      await _press(tester, 'Close');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('hides sniffer sections when no profile is selected', (
    tester,
  ) async {
    await mountConfigPage(
      tester,
      const SnifferPage(),
      selected: false,
      locale: const Locale('en'),
    );

    expect(find.text('Traffic sniffing'), findsOneWidget);
    expect(find.text('Sniffing options'), findsNothing);
    expect(find.byTooltip('View effective YAML'), findsNothing);
  });
}
