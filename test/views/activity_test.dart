import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/views/connection/item.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/views/resources.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

Future<void> mount(
  WidgetTester tester,
  Widget body, {
  double width = 384,
  double scale = 1,
}) async {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  final surge = SurgeTheme.fromColors(
    spec.colors,
    stateColors: spec.stateColors,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [SurgeTypography.fromTextTheme(text), surge],
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      locale: const Locale('zh', 'CN'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Container(
            color: surge.background,
            width: width,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: body,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

TrackerInfo entry(String host) => TrackerInfo(
  id: host,
  start: DateTime(2026, 12, 16, 11, 42, 38),
  metadata: Metadata(network: 'tcp', host: host, destinationPort: '443'),
  chains: const ['香港 03', '自动选择'],
  rule: 'DomainSuffix',
  rulePayload: 'example.org',
  upload: 2680,
  download: 54210,
);
Widget list(List<Widget> children) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: SurgeListSurface(child: Column(children: children)),
);

Widget resources(VoidCallback edit, VoidCallback sync, VoidCallback schedule) =>
    Column(
      children: [
        ResourceScheduleRow(description: '每 7 天 · 打开时检查', onTap: schedule),
        list([
          for (final name in ['GEOIP', 'GEOSITE', 'MMDB', 'ASN'])
            ResourceDataRow(
              label: name,
              description: '3.25 MB  ·  2 天前',
              updating: false,
              showDivider: name != 'ASN',
              onEdit: edit,
              onUpdate: sync,
            ),
        ]),
      ],
    );

void main() {
  configureAuditFonts();
  for (final compact in [false, true]) {
    testWidgets('resource actions stay legible compact=$compact', (
      tester,
    ) async {
      await mountTools(
        tester,
        page: Builder(
          builder: (context) => CommonScaffold(
            backgroundColor: SurgeTheme.of(context).background,
            appBarActions: [resourceSyncAction(context, () {})],
            title: context.appLocalizations.resources,
            body: SingleChildScrollView(child: resources(() {}, () {}, () {})),
          ),
        ),
        width: compact ? 320 : 384,
        scale: compact ? 1.3 : 1,
        dark: compact,
      );
      expect(tester.takeException(), isNull);
      await captureAudit(tester, 'resources-${compact ? 320 : 384}');
    });
  }
  for (final diagnostics in [false, true]) {
    testWidgets('clearing search resets log filters diagnostics=$diagnostics', (
      tester,
    ) async {
      BetaDiagnostics.overrideAvailableForTesting = diagnostics;
      addTearDown(() => BetaDiagnostics.overrideAvailableForTesting = null);
      final container = await mountTools(
        tester,
        page: const LogsView(renewal: true),
        width: 320,
        dark: true,
        scale: 1.3,
      );
      final logs = container.read(logsProvider.notifier);
      logs.value = FixedList<Log>(
        100,
        list: [
          const Log(dateTime: '11:00:00', payload: 'example.org'),
          const Log(
            dateTime: '11:01:00',
            payload: 'example.com',
            logLevel: LogLevel.warning,
          ),
        ],
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('信息'));
      await tester.pumpAndSettle();
      expect(find.text('example.com'), findsNothing);
      await tester.tap(find.byTooltip(AppLocalizations.current.search).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'absent');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的记录'), findsOneWidget);
      await tester.tap(find.text('清除筛选'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('example.org'), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      expect(logs.value.length, 2);
      expect(tester.takeException(), isNull);
      if (diagnostics) await captureAudit(tester, 'log-levels-320');
    });
  }

  testWidgets(
    'resource toolbar exposes sync directly without a second schedule entry',
    (tester) async {
      var taps = 0;
      await mount(
        tester,
        Builder(
          builder: (context) => SlAppBarActionsRenderer(
            actions: [resourceSyncAction(context, () => taps++)],
          ),
        ),
      );
      expect(find.byIcon(SurgeIcons.schedule), findsNothing);
      expect(find.byTooltip('全部更新'), findsOneWidget);
      await tester.tap(find.byIcon(SurgeIcons.sync));
      expect(taps, 1);
    },
  );

  testWidgets(
    'frequency selection stays open, describes the new value and uses a single glass sheet',
    (tester) async {
      final choices = <ResourceAutoUpdateMode>[];
      await mount(
        tester,
        SizedBox(
          height: 500,
          child: SheetSurface(
            finish: SheetFinish.layered,
            glass04: true,
            color: Colors.white,
            header: const SizedBox.shrink(),
            body: ResourceSchedulePicker(
              value: ResourceAutoUpdateMode.everySevenDays,
              onChanged: choices.add,
            ),
          ),
        ),
        width: 320,
        scale: 1.5,
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byType(SurgeSelectIndicator), findsNothing);
      expect(find.text('每 7 天 · 打开时检查'), findsOneWidget);
      await tester.tap(find.text('每天'));
      await tester.pumpAndSettle();
      expect(find.text('每天 · 打开时检查'), findsOneWidget);
      await tester.tap(find.text('手动'));
      await tester.pumpAndSettle();
      expect(find.text('仅手动更新文件'), findsOneWidget);
      expect(choices, [
        ResourceAutoUpdateMode.daily,
        ResourceAutoUpdateMode.off,
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('R53 keeps frequency choices without the changing caption', (
    tester,
  ) async {
    final choices = <ResourceAutoUpdateMode>[];
    await mount(
      tester,
      ResourceSchedulePicker(
        renewal: true,
        value: ResourceAutoUpdateMode.everySevenDays,
        onChanged: choices.add,
      ),
    );
    final picker = find.byType(ResourceSchedulePicker);
    final context = tester.element(picker);
    for (final mode in ResourceAutoUpdateMode.values) {
      await tester.tap(find.text(mode.title(context)));
      await tester.pumpAndSettle();
      expect(find.text(mode.subtitle(context)), findsNothing);
      expect(choices.last, mode);
    }
    expect(find.text('打开这一页时，自动更新到期的文件。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard focus activates follow without a raised resting edge', (
    tester,
  ) async {
    var presses = 0;
    await mount(
      tester,
      FollowActivityButton(following: false, onTap: () => presses++),
    );
    final button = find.byType(FollowActivityButton);
    final material = tester.widget<Material>(
      find.descendant(of: button, matching: find.byType(Material)),
    );
    expect(material.elevation, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(presses, 1);
  });

  testWidgets('chains and rules wrap completely and stay tappable', (
    tester,
  ) async {
    final events = <String>[];
    final chains = ['香港 03', '自动选择', '备用组 09'];
    await mount(
      tester,
      list([
        ActivityTrackerRow(
          info: entry('example.org').copyWith(chains: chains),
          onKeyword: events.add,
        ),
      ]),
      width: 320,
      scale: 1.3,
    );
    final row = tester.getRect(find.byType(ActivityTrackerRow));
    for (final label in [...chains, '域名后缀']) {
      final text = find.text(label);
      expect(row.contains(tester.getCenter(text)), isTrue);
      if (chains.contains(label)) await tester.tap(text);
    }
    expect(events, chains);
    expect(tester.takeException(), isNull);
  });
  testWidgets('chain, level and follow actions stay independent', (
    tester,
  ) async {
    final events = <String>[];
    await mount(
      tester,
      list([
        ActivityTrackerRow(info: entry('example.org'), onKeyword: events.add),
        ActivityLogRow(
          log: const Log(
            dateTime: '2026-12-16 11:42:38',
            payload: 'example.org',
          ),
          onClick: events.add,
        ),
        FollowActivityButton(
          following: true,
          onTap: () => events.add('follow'),
        ),
      ]),
    );
    await tester.tap(find.text('香港 03'));
    await tester.tap(find.text('信息'));
    await tester.tap(find.text('暂停跟随'));
    expect(events, ['香港 03', 'info', 'follow']);
  });
  testWidgets('resource controls remain independent on narrow screens', (
    tester,
  ) async {
    final events = <String>[];
    await mount(
      tester,
      resources(
        () => events.add('edit'),
        () => events.add('sync'),
        () => events.add('schedule'),
      ),
      width: 320,
      scale: 1.4,
    );
    expect(find.byTooltip('修改下载地址'), findsNWidgets(4));
    expect(find.byTooltip('更新此文件'), findsNWidgets(4));
    expect(find.text('分流数据更新频率'), findsOneWidget);
    expect(find.text('域名分类 · GeoSite'), findsOneWidget);
    await tester.tap(find.text('每 7 天 · 打开时检查'));
    await tester.tap(find.byIcon(SurgeIcons.edit).first);
    await tester.tap(find.byIcon(SurgeIcons.sync).first);
    expect(events, ['schedule', 'edit', 'sync']);
    expect(tester.takeException(), isNull);
  });
  testWidgets('filtered empty state is distinct from no records', (
    tester,
  ) async {
    var resets = 0;
    for (final filtered in [true, false]) {
      await mount(
        tester,
        ActivityEmpty(
          page: PageLabel.logs,
          filtered: filtered,
          onClear: () => resets++,
        ),
      );
      expect(find.text(filtered ? '没有匹配的记录' : '还没有运行日志'), findsOneWidget);
      if (filtered) {
        await tester.tap(find.text('清除筛选'));
      } else {
        expect(find.text('清除筛选'), findsNothing);
      }
      expect(resets, 1);
    }
  });
  testWidgets('connection details distinguish process, UID and raw rule', (
    tester,
  ) async {
    final info = entry('example.org');
    await mount(
      tester,
      SizedBox(
        height: 480,
        child: TrackerInfoDetailView(
          trackerInfo: info.copyWith(
            metadata: info.metadata.copyWith(
              uid: 10001,
              dnsMode: DnsMode.fakeIp,
            ),
          ),
        ),
      ),
      width: 320,
      scale: 1.3,
    );
    expect(find.text('发起应用'), findsNothing);
    expect(find.text('域名后缀'), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    expect(find.text('DomainSuffix(example.org)'), findsNothing);
    await tester.tap(find.text('连接详情'));
    await tester.pumpAndSettle();
    expect(find.text('DomainSuffix(example.org)'), findsOneWidget);
    expect(find.text('虚拟地址 (fake-ip)'), findsOneWidget);
    expect(find.text('10001'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('long destinations keep the port and independent close action', (
    tester,
  ) async {
    var closed = false;
    await mount(
      tester,
      list([
        ActivityTrackerRow(
          info: entry('unusually-long-destination-001.example.org'),
          trailing: IconButton(
            onPressed: () => closed = true,
            icon: const Icon(SurgeIcons.close),
          ),
        ),
      ]),
      width: 320,
      scale: 1.3,
    );
    expect(find.text(':443'), findsOneWidget);
    expect(find.byTooltip('断开此连接'), findsOneWidget);
    expect(find.byTooltip('阻断'), findsNothing);
    await tester.tap(find.byIcon(SurgeIcons.close));
    expect(closed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
