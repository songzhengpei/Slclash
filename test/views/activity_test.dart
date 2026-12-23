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
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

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
        ResourceToolbar(onSync: sync, onSchedule: schedule),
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
  testWidgets(
    'resource toolbar groups manual sync and auto update in one capsule',
    (tester) async {
      final taps = <String>[];
      await mount(
        tester,
        ResourceToolbar(
          onSync: () => taps.add('sync'),
          onSchedule: () => taps.add('schedule'),
        ),
      );
      expect(find.byType(SurgeManagementToolbar), findsOneWidget);
      final buttons = find.byType(ManagementButton);
      expect(buttons, findsNWidgets(2));
      await tester.tap(buttons.first);
      await tester.tap(buttons.last);
      expect(taps, ['sync', 'schedule']);
    },
  );

  testWidgets(
    'frequency selection stays open without redundant captions and uses a single glass sheet',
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
      expect(find.text('满七天后首次打开自动更新'), findsNothing);
      await tester.tap(find.text('每日'));
      await tester.pumpAndSettle();
      expect(find.text('每天首次打开资源页自动更新'), findsNothing);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('仅手动更新资源文件'), findsNothing);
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
        value: ResourceAutoUpdateMode.everySevenDays,
        onChanged: choices.add,
      ),
    );
    final picker = find.byType(ResourceSchedulePicker);
    final context = tester.element(picker);
    for (final mode in ResourceAutoUpdateMode.values) {
      await tester.tap(find.text(mode.title(context)));
      await tester.pumpAndSettle();
      expect(find.byType(Text), findsNWidgets(4));
      expect(choices.last, mode);
    }
    expect(find.text('首次打开资源页时触发'), findsNothing);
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
    for (final label in [...chains, 'DomainSuffix']) {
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
    await tester.tap(find.text('info'));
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
    await tester.tap(find.byType(ManagementButton).last);
    await tester.tap(find.byIcon(SurgeIcons.edit).first);
    await tester.tap(find.byIcon(SurgeIcons.sync).first);
    expect(events, ['schedule', 'edit', 'sync']);
    expect(tester.takeException(), isNull);
  });
  testWidgets('filtered empty state is distinct from no records', (
    tester,
  ) async {
    for (final filtered in [true, false]) {
      await mount(
        tester,
        ActivityEmpty(page: PageLabel.logs, filtered: filtered, label: '暂无日志'),
      );
      expect(find.text(filtered ? '没有匹配的记录' : '暂无日志'), findsOneWidget);
    }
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
            icon: const Icon(SurgeIcons.block),
          ),
        ),
      ]),
      width: 320,
      scale: 1.3,
    );
    expect(find.text(':443'), findsOneWidget);
    await tester.tap(find.byIcon(SurgeIcons.block));
    expect(closed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
