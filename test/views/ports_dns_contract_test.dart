import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/providers/smart_auto_stop.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/config.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/dns_source.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'basic_fixture.dart';

const _shots = String.fromEnvironment('PORT_SHOTS');
const _font = String.fromEnvironment('PORT_FONT');
const _scope = '9/fixture';

Future<void> _capture(WidgetTester tester, String label) async {
  if (_shots.isEmpty) return;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.single;
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      view.paintBounds,
      pixelRatio: 2 / tester.view.devicePixelRatio,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_shots).create(recursive: true);
    await File('$_shots/$label.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
  double width = 384,
  bool accept = true,
  bool simulateReview = true,
  bool ready = true,
  bool dns = false,
  Future<InspectionResult> Function(SettingsRuntimeRecord)? read,
  Document store = const {},
}) async {
  await tester.binding.setSurfaceSize(Size(width, 830));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      if (read != null) ...[
        isStartProvider.overrideWithValue(true),
        basicReadbackProvider.overrideWithValue(read),
      ],
      profilesProvider.overrideWithBuild((_, _) {
        if (!simulateReview) throw StateError('SYNTHETIC_PRIVATE');
        return const [];
      }),

      if (ready)
        ...basicFixture(
          accept: accept,
          simulateReview: simulateReview,
          sourceDns: true,
          base: {
            'port': 7890,
            'socks-port': 7891,
            'ipv6': false,
            'dns': {
              'enable': true,
              'ipv6': true,
              'nameserver': ['system://'],
            },
          },
        )
      else
        basicPreviewProvider.overrideWith((_) async => null),
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 830)),
      currentProfileIdProvider.overrideWithBuild((_, _) => 9),
      currentProfileProvider.overrideWith(
        (_) => const Profile(id: 9, autoUpdateDuration: Duration.zero),
      ),
      activeScopeProvider.overrideWithValue(_scope),
      vpnSettingProvider.overrideWithBuild(
        (_, _) => const VpnProps(ipv6: true),
      ),
      runtimeOverridesProvider.overrideWithBuild((_, _) => store),
      dnsPanelSourceProvider.overrideWithValue(
        const AsyncData(DnsSettingsSource.subscription),
      ),
    ],
  );
  addTearDown(c.dispose);
  globalState.container = c;
  final text = _font.isEmpty
      ? buildSlclashTextTheme()
      : buildSlclashTextTheme().apply(fontFamily: 'PortSC');
  final type = SurgeTypography.fromTextTheme(text);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: globalState.navigatorKey,
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            _font.isEmpty
                ? type
                : type.copyWith(
                    dialogTitle: type.dialogTitle.copyWith(
                      fontFamily: 'PortSC',
                    ),
                    sectionTitle: type.sectionTitle.copyWith(
                      fontFamily: 'PortSC',
                    ),
                    itemLabel: type.itemLabel.copyWith(fontFamily: 'PortSC'),
                  ),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(width == 320 ? 1.6 : 1)),
          child: child!,
        ),
        home: dns
            ? const CommonScaffold(
                title: 'DNS',
                body: DnsListView(renewal: true),
              )
            : const ConfigView(renewal: true),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

Future<void> _tap(WidgetTester tester, String name) async {
  final item = find.text(name).first;
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  if (_shots.isNotEmpty && _font.isNotEmpty) {
    setUpAll(() async {
      final data = ByteData.sublistView(await File(_font).readAsBytes());
      for (final name in ['Roboto', 'Ahem', 'PortSC']) {
        await (FontLoader(name)..addFont(Future.value(data))).load();
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
  }
  testWidgets('port dialog retires readings while retaining the user draft', (
    tester,
  ) async {
    final requests = <Completer<InspectionResult>>[];
    final c = await _mount(
      tester,
      read: (_) {
        final next = Completer<InspectionResult>();
        requests.add(next);
        return next.future;
      },
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(() => settingsRuntimeRecord.value = null);
    settingsRuntimeRecord.value = SettingsRuntimeRecord(
      c.read(configProvider),
      'mixed-port: 7892',
      configRevision: 'one',
      document: c.read(basicDocumentProvider)!,
    );
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    void reply(int index, int port) => requests[index].complete((
      InspectionStatus.received,
      {
        'live': {'mixed-port': port},
      },
    ));
    reply(0, 7892);
    await tester.pumpAndSettle();
    expect(find.text('回读 7892'), findsOneWidget);
    await _tap(tester, '端口');
    expect(find.textContaining('内核回读 7892'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '8190');
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(requests, hasLength(2));
    expect(find.textContaining('回读 7892'), findsNothing);
    expect(find.textContaining('实际监听未核实'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    reply(1, 7777);
    await tester.pump(const Duration(seconds: 31));
    expect(requests, hasLength(2));
    expect(find.textContaining('7777'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
    reply(2, 7892);
    await tester.pumpAndSettle();
    expect(find.textContaining('内核回读 7892'), findsOneWidget);
    c.read(isSmartStoppedProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(find.textContaining('回读 7892'), findsNothing);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text,
      '8190',
    );
    expect(c.read(runtimeOverridesProvider), isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('预计 7892'), findsOneWidget);
    expect(c.read(runtimeOverridesProvider), isEmpty);
  });
  testWidgets('R4 no preview cannot open an editor with the historical port', (
    tester,
  ) async {
    final c = await _mount(tester, ready: false);
    expect(find.textContaining('7890'), findsNothing);
    await _tap(tester, '端口');
    expect(find.byType(TextFormField), findsNothing);
    expect(c.read(runtimeOverridesProvider), isEmpty);
  });
  testWidgets(
    'R4 current preview takes precedence. New scope fixed port can be reverted.',
    (tester) async {
      final c = await _mount(
        tester,
        store: {
          _scope: makeEdits({'mixed-port': 7892}, {'mixed-port': 8190}),
        },
      );
      expect(find.text('预计 8190'), findsOneWidget);
      await _tap(tester, '端口');
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '8190',
      );
      await _tap(tester, '恢复跟随');
      expect(c.read(runtimeOverridesProvider), isEmpty);
      expect(find.text('预计 7892'), findsOneWidget);
      await _tap(tester, '端口');
      await _tap(tester, '固定当前值');
      expect(
        c.read(runtimeOverridesProvider)[_scope]['["mixed-port"]']['set'],
        7892,
      );
      await _tap(tester, '端口');
      await tester.tap(find.byType(CommonExpandIcon));
      await tester.pumpAndSettle();
      await _tap(tester, '重置五项为应用默认值');
      expect(c.read(runtimeOverridesProvider)[_scope], hasLength(5));
      expect(c.read(basicPatchProvider)!.mixedPort, 7890);
      expect(c.read(basicPatchProvider)!.port, 0);
    },
  );
  testWidgets(
    'cancelling port review retains unsaved input and does not persist',
    (tester) async {
      final c = await _mount(tester, accept: false);
      await _tap(tester, '端口');
      await tester.enterText(find.byType(TextFormField), '8123');
      await _tap(tester, find.text('提交').evaluate().isNotEmpty ? '提交' : '保存');
      expect(c.read(runtimeOverridesProvider), isEmpty);
      expect(find.text('8123'), findsOneWidget);
      await _tap(tester, '取消');
      expect(find.text('预计 7892'), findsOneWidget);
    },
  );
  testWidgets('DNS cancellation retains all three requests', (tester) async {
    final c = await _mount(tester, dns: true, accept: false);
    await _tap(tester, '开启内核 IPv6');
    await _tap(tester, '覆写订阅 DNS');
    expect(c.read(runtimeOverridesProvider), isEmpty);
    expect(c.read(vpnSettingProvider).ipv6, isTrue);
    expect(c.read(basicPatchProvider)!.ipv6, isFalse);
    expect(find.textContaining('受内核 IPv6 限制'), findsOneWidget);
  });
  for (final dns in [false, true]) {
    testWidgets(
      'production review rejects unavailable profile list and cancels safely (DNS $dns)',
      (tester) async {
        final c = await _mount(tester, dns: dns, simulateReview: false);
        if (dns) {
          await _tap(tester, '覆写订阅 DNS');
        } else {
          await _tap(tester, '端口');
          await _tap(tester, '固定当前值');
        }
        expect(find.text('确认修改'), findsOneWidget);
        expect(find.text('保存修改'), findsNothing);
        expect(find.textContaining('SYNTHETIC_PRIVATE'), findsNothing);
        await tester.tap(find.text('取消').last);
        await tester.pumpAndSettle();
        expect(find.text('确认修改'), findsNothing);
        expect(c.read(runtimeOverridesProvider), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final spec in StaticThemeSpec.values) {
    for (final width in [320.0, 384.0]) {
      final name =
          '${spec.preset.name}-${spec.brightness.name}-${width.toInt()}';
      testWidgets('$name port preview, explanation and return', (tester) async {
        await _mount(tester, width: width, spec: spec);
        expect(find.text('预计 7892'), findsOneWidget);
        await _capture(tester, '$name-basic');
        await _tap(tester, '端口');
        expect(find.textContaining('7890–7891'), findsOneWidget);
        expect(find.textContaining('实际监听未核实'), findsOneWidget);
        await _capture(tester, '$name-port');
        await _tap(tester, '取消');
        expect(tester.takeException(), isNull);
      });
      testWidgets('$name DNS source, independent IPv6 and read-only presets', (
        tester,
      ) async {
        await _mount(tester, width: width, spec: spec, dns: true);
        expect(find.textContaining('VPN IPv6 计划开启'), findsOneWidget);
        expect(find.textContaining('受内核 IPv6 限制'), findsOneWidget);
        expect(find.text('预设 IPv6'), findsOneWidget);
        await _capture(tester, '$name-dns');
        await tester.ensureVisible(find.text('备用筛选'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
