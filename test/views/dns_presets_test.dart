import '../views/basic_fixture.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/dns_source.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  DnsSettingsSource source = DnsSettingsSource.override,
  Dns dns = const Dns(),
  bool dark = false,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      currentProfileProvider.overrideWith(
        (ref) => const Profile(id: 9, autoUpdateDuration: Duration.zero),
      ),
      ...basicFixture(
        sourceDns: source != DnsSettingsSource.automatic,
        template: source == DnsSettingsSource.override,
      ),
      currentProfileIdProvider.overrideWithBuild((_, _) => 9),
      activeScopeProvider.overrideWithValue('9/fixture'),
      dnsPanelSourceProvider.overrideWithValue(AsyncData(source)),
      patchClashConfigProvider.overrideWithBuild(
        (_, _) => PatchClashConfig(dns: dns),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: locale,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(body: DnsListView(renewal: true)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _open(WidgetTester tester, String name) async {
  final finder = find.text(name).first;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'subscription keeps all presets muted and readable without editing',
    (tester) async {
      final container = await _mount(
        tester,
        source: DnsSettingsSource.subscription,
      );
      final original = container.read(patchClashConfigProvider);
      expect(find.text('应用预设 · 只读'), findsNothing);
      expect(find.bySemanticsLabel('应用预设 · 仅查看'), findsOneWidget);
      expect(find.byType(SurgeListSurface), findsNWidgets(4));
      expect(find.text('开'), findsNWidgets(4));
      expect(find.text('关'), findsNWidgets(3));
      expect(find.text('0.0.0.0:1053'), findsOneWidget);
      final base = SurgeTheme.of(tester.element(find.text('来自订阅')));
      final muted = SurgeTheme.of(tester.element(find.text('服务与协议')));
      expect(muted.textPrimary, base.textSecondary);
      expect(muted.textSecondary, isNot(base.textSecondary));
      expect(find.byIcon(SurgeIcons.chevronRight), findsNothing);
      expect(find.byIcon(SurgeIcons.expand), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SurgeListSurface),
          matching: find.byType(SurgeSwitch),
        ),
        findsNothing,
      );
      await _open(tester, '启用 DNS');
      await _open(tester, '监听地址');
      expect(find.byType(InputDialog), findsNothing);
      await _open(tester, '解析模式');
      expect(find.text('DNS 模式'), findsOneWidget);
      expect(find.text('解析 DNS 服务器地址'), findsOneWidget);
      await _open(tester, '日常解析服务器');
      expect(find.byType(ListInputPage), findsNothing);
      expect(find.text('GeoIP'), findsOneWidget);
      expect(container.read(patchClashConfigProvider), original);
      expect(tester.takeException(), isNull);
    },
  );
  for (final source in [
    DnsSettingsSource.override,
    DnsSettingsSource.automatic,
  ]) {
    testWidgets('all twenty presets stay available with $source', (
      tester,
    ) async {
      final container = await _mount(tester, source: source);
      expect(find.byType(SurgeListSurface), findsNWidgets(4));
      expect(find.text('应用预设 · 只读'), findsNothing);
      final controls = find.descendant(
        of: find.byType(SurgeListSurface),
        matching: find.byType(SurgeSwitch),
      );
      expect(controls, findsNWidgets(7));
      expect(find.byIcon(SurgeIcons.chevronRight), findsNWidgets(12));
      expect(find.byIcon(SurgeIcons.expand), findsOneWidget);
      for (final toggle in tester.widgetList<SurgeSwitch>(controls)) {
        expect(toggle.glass, isTrue);
      }
      for (final label in [
        '启用 DNS',
        '预设 IPv6',
        '按分流规则查询',
        'PreferH3',
        '使用 Hosts',
        '使用系统 Hosts',
        'GeoIP',
      ]) {
        await _open(tester, label);
      }
      final changed = container.read(effectivePatchProvider).dns;
      expect(changed.enable, isFalse);
      expect(changed.ipv6, isTrue);
      expect(changed.respectRules, isTrue);
      expect(changed.preferH3, isTrue);
      expect(changed.useHosts, isFalse);
      expect(changed.useSystemHosts, isFalse);
      expect(changed.fallbackFilter.geoip, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'input validates emptiness and mode dialog updates the same config',
    (tester) async {
      final container = await _mount(tester);
      await _open(tester, '监听地址');
      await tester.enterText(find.byType(TextFormField), '');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(find.byType(InputDialog), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '127.0.0.1:8053');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(
        container.read(effectivePatchProvider).dns.listen,
        '127.0.0.1:8053',
      );
      await _open(tester, 'DNS 模式');
      await tester.tap(find.text('redirHost'));
      await tester.pumpAndSettle();
      expect(
        container.read(effectivePatchProvider).dns.enhancedMode,
        DnsMode.redirHost,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'URL previews strip user info, path, query and fragment while preserving editor data',
    (tester) async {
      const raw =
          'https://fake-user:fixture-password@resolver.example.org:8443/private-token?key=secret-query#private-fragment';
      const dns = Dns(
        nameserver: [raw],
        nameserverPolicy: {'geosite:cn': raw},
        fallback: ['tls://example.org:853?auth=fixture'],
      );
      final container = await _mount(tester, dns: dns);
      expect(find.text('https://resolver.example.org:8443'), findsOneWidget);
      expect(
        find.text('geosite:cn → https://resolver.example.org:8443'),
        findsOneWidget,
      );
      expect(find.text('tls://example.org:853'), findsOneWidget);
      expect(
        find.textContaining(
          RegExp(
            'fake-user|fixture|private-token|secret-query|private-fragment',
          ),
        ),
        findsNothing,
      );
      await _open(tester, '日常解析服务器');
      expect(tester.widget<ListInputPage>(find.byType(ListInputPage)).items, [
        raw,
      ]);
      globalState.navigatorKey.currentState!.pop(['192.0.2.1']);
      await tester.pumpAndSettle();
      expect(container.read(effectivePatchProvider).dns.nameserver, [
        '192.0.2.1',
      ]);
      await _open(tester, '域名解析策略');
      expect(
        tester.widget<MapInputPage>(find.byType(MapInputPage)).map,
        dns.nameserverPolicy,
      );
      globalState.navigatorKey.currentState!.pop({'example.org': '192.0.2.2'});
      await tester.pumpAndSettle();
      expect(container.read(effectivePatchProvider).dns.nameserverPolicy, {
        'example.org': '192.0.2.2',
      });
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'narrow dark large English labels wrap and the last group stays reachable',
    (tester) async {
      await _mount(
        tester,
        source: DnsSettingsSource.subscription,
        width: 320,
        scale: 1.8,
        dark: true,
        locale: const Locale('en'),
      );
      expect(find.text('App presets · Read only'), findsNothing);
      await _open(tester, 'Fallback filters');
      await tester.ensureVisible(find.text('Domains'));
      await tester.pumpAndSettle();
      expect(find.text('Domains').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
