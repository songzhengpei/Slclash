import '../views/basic_fixture.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/dns_source.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Core extends CoreAction {
  _Core(this.ready);

  final Future<bool> Function() ready;

  @override
  Future<bool> ensureCoreReady() => ready();
}

void main() {
  late ProviderContainer container;
  late int attempts;
  late int reads;
  Future<void> mount(
    WidgetTester tester, {
    int? id = 1,
    Future<bool> Function()? ready,
    required Future<DnsSettingsSource?> Function(Ref ref) source,
    DnsInspection? outcome,
    bool large = false,
  }) async {
    attempts = 0;
    reads = 0;
    container = ProviderContainer(
      overrides: [
        ...basicFixture(),
        dnsInspectionProvider.overrideWith((_) async => outcome),
        activeScopeProvider.overrideWith(
          (ref) => id == null ? null : '$id/test',
        ),
        currentProfileProvider.overrideWith((ref) {
          final current = ref.watch(currentProfileIdProvider);
          return current == null
              ? null
              : Profile(id: current, autoUpdateDuration: Duration.zero);
        }),
        coreActionProvider.overrideWith(
          () => _Core(() async {
            attempts++;
            return ready == null ? true : await ready();
          }),
        ),
        dnsSettingsSourceProvider.overrideWith((ref) async {
          reads++;
          return source(ref);
        }),
      ],
    );
    addTearDown(container.dispose);
    container.read(currentProfileIdProvider.notifier).value = id;
    final text = buildSlclashTextTheme();
    await tester.binding.setSurfaceSize(Size(large ? 320 : 384, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          locale: large ? const Locale('en') : const Locale('zh'),
          theme: ThemeData(
            brightness: large ? Brightness.dark : Brightness.light,
            textTheme: text,
            extensions: [
              large ? SurgeTheme.dark() : SurgeTheme.light(),
              SurgeTypography.fromTextTheme(text),
            ],
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
            child: child!,
          ),
          home: Scaffold(
            body: DnsSourcePanel(
              presetsBuilder: (editable) =>
                  Text(editable ? 'editable' : 'read only'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (value, label, editable) in [
    (DnsSettingsSource.subscription, '来自订阅', false),
    (DnsSettingsSource.override, '使用应用设置', true),
    (DnsSettingsSource.automatic, '应用已自动补全', true),
  ]) {
    testWidgets('preset and reset gates agree for $value', (tester) async {
      await mount(tester, source: (_) async => value);
      expect(find.text(label), findsOneWidget);
      expect(find.text(editable ? 'editable' : 'read only'), findsOneWidget);
      expect(container.read(dnsPanelSourceProvider).editable, editable);
      expect(find.byType(SurgeSwitch), findsOneWidget);
      expect(attempts, 1);
      expect(reads, 1);
      if (value == DnsSettingsSource.automatic) {
        expect(find.textContaining('补入系统 DNS'), findsOneWidget);
        expect(container.read(overrideDnsProvider), isFalse);
      }
    });
  }

  testWidgets(
    'subscription DNS distinguishes requested, constrained and parsed IPv6',
    (tester) async {
      await mount(
        tester,
        source: (_) async => DnsSettingsSource.subscription,
        outcome: (
          source: DnsSettingsSource.subscription,
          ipv6: const DnsIpv6Outcome(true, false, false),
          parsed: false,
          script: false,
        ),
      );
      expect(
        find.textContaining('DNS 返回 IPv6 地址 · 已读取配置 · 关闭'),
        findsOneWidget,
      );
      expect(find.textContaining('代理未开启 IPv6'), findsOneWidget);
      expect(find.text('read only'), findsOneWidget);
      expect(container.read(overrideDnsProvider), false);
    },
  );

  testWidgets(
    'no profile avoids core and source lookups, cannot silently change global preference',
    (tester) async {
      await mount(tester, id: null, source: (_) async => null);
      expect(find.text('未选择订阅'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      expect(find.byType(SurgeSwitch), findsNothing);
      expect(container.read(overrideDnsProvider), isFalse);
      expect(container.read(runtimeOverridesProvider), isEmpty);
      expect(attempts, 0);
      expect(reads, 0);
    },
  );

  testWidgets('cold start retries once before reading, manual retry recovers', (
    tester,
  ) async {
    await mount(
      tester,
      ready: () async => attempts > 2,
      source: (_) async => DnsSettingsSource.automatic,
    );
    expect(find.text('正在确认来源'), findsOneWidget);
    expect(reads, 0);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法确认'), findsOneWidget);
    expect(attempts, 2);
    expect(reads, 0);
    expect(container.read(dnsPanelSourceProvider).editable, isFalse);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(attempts, 3);
    expect(reads, 1);
    expect(find.text('应用已自动补全'), findsOneWidget);
  });

  testWidgets('second initialization succeeds and reads the source once', (
    tester,
  ) async {
    await mount(
      tester,
      ready: () async => attempts == 2,
      source: (_) async => DnsSettingsSource.subscription,
    );
    expect(reads, 0);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(reads, 1);
    expect(find.text('来自订阅'), findsOneWidget);
  });

  testWidgets('no stale edit controls when toggling override', (tester) async {
    final pending = Completer<DnsSettingsSource?>();
    await mount(
      tester,
      source: (ref) async {
        if (ref.watch(scopedOverrideDnsProvider)) return pending.future;
        return DnsSettingsSource.automatic;
      },
    );
    expect(find.text('editable'), findsOneWidget);
    await tester.tap(find.text('使用应用的 DNS 设置'));
    await tester.pumpAndSettle();
    expect(find.text('editable'), findsNothing);
    expect(container.read(dnsPanelSourceProvider).editable, isFalse);
    pending.complete(DnsSettingsSource.override);
    await tester.pumpAndSettle();
    expect(find.text('使用应用设置'), findsOneWidget);
    expect(attempts, 1);
  });

  testWidgets(
    'late readiness cannot publish for another profile or a closed page',
    (tester) async {
      final first = Completer<bool>();
      final second = Completer<bool>();
      await mount(
        tester,
        ready: () => attempts == 1 ? first.future : second.future,
        source: (_) async => DnsSettingsSource.override,
      );
      container.read(currentProfileIdProvider.notifier).value = 2;
      await tester.pumpAndSettle();
      first.complete(true);
      await tester.pumpAndSettle();
      expect(reads, 0);
      expect(attempts, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      second.complete(true);
      await tester.pumpAndSettle();
      expect(reads, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unresolved source is retryable at large text sizes', (
    tester,
  ) async {
    await mount(
      tester,
      large: true,
      source: (_) async => reads > 1 ? DnsSettingsSource.subscription : null,
    );
    expect(find.text('Source unavailable'), findsOneWidget);
    expect(find.text('read only'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('From subscription'), findsOneWidget);
    expect(find.text('read only'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
