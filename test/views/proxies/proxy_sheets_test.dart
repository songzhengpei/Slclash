import 'dart:ui' show Tristate;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' show Group;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/proxy_toolbar.dart';
import 'package:fl_clash/views/proxies/setting.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _text = buildSlclashTextTheme();
const _spec = StaticThemeSpec.grayBlackLight;
final _theme = ThemeData(
  colorScheme: _spec.colorScheme,
  textTheme: _text,
  extensions: [
    SurgeTypography.fromTextTheme(_text),
    SurgeTheme.fromColors(_spec.colors, stateColors: _spec.stateColors),
  ],
);

Widget _host(Widget child, {bool zh = true, double scale = 1}) => ProviderScope(
  child: MaterialApp(
    theme: _theme,
    locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: child),
      ),
    ),
  ),
);

Widget _sheet(Widget child) => Align(
  alignment: Alignment.bottomCenter,
  child: SheetSurface(
    finish: SheetFinish.layered,
    color: _spec.colors.card,
    header: const SizedBox(height: 76),
    body: child,
  ),
);

class _RestoreActions extends ProxiesAction {
  final restored = <String>[];

  @override
  void restoreSelectorDefault(String groupName) => restored.add(groupName);
}

const _sample = [
  Group(name: '日常线路', type: GroupType.Selector),
  Group(name: '自动选择', type: GroupType.URLTest),
  Group(name: '已恢复', type: GroupType.Selector),
  Group(name: '未选择', type: GroupType.Selector),
];
const _chosen = {
  '日常线路': '测试节点 A',
  '自动选择': '测试节点 B',
  '已恢复': '',
  '不存在': '测试节点 C',
};

Future<ProviderContainer> _mountSettings(
  WidgetTester tester, {
  int? owner = 9,
  List<Group> groups = _sample,
  Map<String, String> chosen = _chosen,
  double width = 384,
  double scale = 1,
}) async {
  final size = Size(width, 720);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(bottom: 24);
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final c = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      isMobileViewProvider.overrideWithValue(true),
      groupsProvider.overrideWithBuild((_, _) => groups),
      groupsOwnerProfileIdProvider.overrideWithBuild((_, _) => owner),
      currentProfileIdProvider.overrideWithBuild((_, _) => 9),
      selectedMapProvider.overrideWithValue(chosen),
      proxiesActionProvider.overrideWith(_RestoreActions.new),
    ],
  );
  globalState.container = c;
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: _theme,
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSheet<void>(
                context: context,
                props: const SheetProps(
                  isScrollControlled: true,
                  materialPreview: true,
                ),
                builder: (_) => const ProxySettingsSheet(columns: 1),
              ),
              child: const Text('打开设置'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开设置'));
  await tester.pumpAndSettle();
  return c;
}

Future<void> _openRestore(WidgetTester tester) async {
  await tester.ensureVisible(find.text('恢复订阅默认'));
  await tester.tap(find.text('恢复订阅默认'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'restore lists only manual selectors and submits one group once',
    (tester) async {
      final c = await _mountSettings(tester);
      final actions = c.read(proxiesActionProvider.notifier) as _RestoreActions;
      final heading = find.text('代理组');
      final icons = find.text('图标样式');
      expect(heading, findsOneWidget);
      expect(
        tester.widget<Text>(heading).style,
        tester.widget<Text>(icons).style,
      );
      final position = tester.getTopLeft(heading);
      final previous = tester.getTopLeft(icons);
      expect(position.dx, previous.dx);
      expect(
        position.dy - previous.dy,
        closeTo(previous.dy - tester.getTopLeft(find.text('排序')).dy, 1),
      );
      double gap(String title, String target) {
        final surface = find
            .ancestor(
              of: find.text(target),
              matching: find.byType(SurgePressable),
            )
            .first;
        return tester.getTopLeft(surface).dy -
            tester.getBottomLeft(find.text(title)).dy;
      }

      final restoreGap = gap('代理组', '恢复订阅默认');
      for (final (title, choice) in [
        ('列数', '单列'),
        ('排序', '默认'),
        ('图标样式', '无'),
      ]) {
        expect(restoreGap, closeTo(gap(title, choice), 0.01), reason: title);
      }
      expect(find.text('1 组'), findsOneWidget);
      await _openRestore(tester);
      expect(find.text('测试节点 A'), findsOneWidget);
      expect(find.textContaining('当前选择 · '), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(DecoratedSliver), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byIcon(SurgeIcons.back), findsOneWidget);
      expect(find.byIcon(SurgeIcons.close), findsNothing);
      expect(find.byIcon(SurgeIcons.undo), findsOneWidget);
      expect(find.bySemanticsLabel('恢复日常线路的订阅默认'), findsOneWidget);
      for (final name in ['自动选择', '已恢复', '未选择', '不存在']) {
        expect(find.text(name), findsNothing);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(actions.restored, isEmpty);
      await _openRestore(tester);
      await tester.tap(find.byIcon(SurgeIcons.back));
      await tester.pumpAndSettle();
      expect(actions.restored, isEmpty);
      expect(find.byIcon(SurgeIcons.close), findsOneWidget);
      await _openRestore(tester);
      await tester.tap(find.text('日常线路'));
      await tester.pumpAndSettle();
      expect(actions.restored, ['日常线路']);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('图标样式'), findsOneWidget);
    },
  );

  for (final owner in [null, 10, 9]) {
    testWidgets('no eligible choice for owner $owner', (tester) async {
      await _mountSettings(
        tester,
        owner: owner,
        chosen: owner == 9 ? const {} : _chosen,
      );
      expect(find.text('代理组'), findsNothing);
      expect(find.text('恢复订阅默认'), findsNothing);
      expect(find.text('图标样式'), findsOneWidget);
    });
  }

  testWidgets('a stale picker cannot restore a group in a new profile', (
    tester,
  ) async {
    final c = await _mountSettings(tester);
    await _openRestore(tester);
    final actions = c.read(proxiesActionProvider.notifier) as _RestoreActions;
    final stale = tester
        .widget<SurgePressable>(find.byKey(const ValueKey('日常线路')))
        .onTap!;
    c.read(currentProfileIdProvider.notifier).value = 10;
    c.read(groupsOwnerProfileIdProvider.notifier).set(10);
    stale();
    await tester.pumpAndSettle();
    expect(find.text('日常线路'), findsNothing);
    expect(find.textContaining('订阅已切换'), findsOneWidget);
    expect(actions.restored, isEmpty);
  });

  testWidgets(
    'long group names scroll to the last choice above the safe area',
    (tester) async {
      final names = List.generate(50, (i) => '跨区域影音长名称测试线路 · 香港与新加坡高可用备用线路 $i');
      final c = await _mountSettings(
        tester,
        width: 320,
        scale: 1.2,
        groups: [
          for (final name in names) Group(name: name, type: GroupType.Selector),
        ],
        chosen: {for (final name in names) name: '当前选择测试节点 123'},
      );
      await _openRestore(tester);
      await tester.scrollUntilVisible(
        find.text(names.last),
        350,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text(names.last)).dy, lessThan(696));
      await tester.tap(find.text(names.last));
      await tester.pumpAndSettle();
      expect(
        (c.read(proxiesActionProvider.notifier) as _RestoreActions).restored,
        [names.last],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'direct targets preserve dimensions, long press and optional providers',
    (tester) async {
      var settings = 0;
      var providers = 0;
      Widget toolbar(bool available) => _host(
        Center(
          child: ProxyToolbar(
            onSettings: () => settings++,
            onProviders: available ? () => providers++ : null,
          ),
        ),
      );
      await tester.pumpWidget(toolbar(true));
      await tester.pumpAndSettle();
      final left = find.byTooltip('提供者');
      final right = find.byTooltip('设置');
      expect(tester.getSize(left), const Size.square(48));
      expect(tester.getSize(right), const Size.square(48));
      expect(tester.getTopRight(left), tester.getTopLeft(right));
      expect(find.byType(CommonPopupBox), findsNothing);
      expect(find.bySemanticsLabel('设置'), findsOneWidget);
      expect(find.bySemanticsLabel('提供者'), findsOneWidget);
      await tester.tap(left);
      await tester.pumpAndSettle();
      expect((providers, settings), (1, 0));
      await tester.tap(right);
      await tester.pumpAndSettle();
      expect((providers, settings), (1, 1));
      await tester.longPress(right);
      await tester.pumpAndSettle();
      expect(find.text('设置'), findsOneWidget);
      expect((providers, settings), (1, 1));
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.pumpWidget(toolbar(false));
      await tester.pumpAndSettle();
      expect(left, findsNothing);
      expect(tester.getSize(right), const Size.square(48));
      await tester.tap(right);
      await tester.pumpAndSettle();
      expect((providers, settings), (1, 2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'settings update all three independent choices and fit their content',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(384, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var columns = 1;
      await tester.pumpWidget(
        _host(
          _sheet(
            StatefulBuilder(
              builder: (_, update) => ProxiesSetting(
                columns: columns,
                onColumnsChanged: (v) => update(() => columns = v),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProxiesSetting)),
      );
      final initial = container.read(proxiesStyleSettingProvider);
      // All three rows use the proxy settings' original glass selector.
      for (final label in ['单列', '默认', '无']) {
        expect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(SurgePressable),
          ),
          findsOneWidget,
        );
      }
      expect(find.byIcon(SurgeIcons.confirm), findsNothing);
      expect(tester.getSize(find.byType(SheetSurface)).height, lessThan(500));
      expect(find.byType(BackdropFilter), findsOneWidget);
      for (final target in tester.widgetList<SurgePressable>(
        find.byType(SurgePressable),
      )) {
        expect(
          tester.getSize(find.byWidget(target)).height,
          greaterThanOrEqualTo(44),
        );
      }
      await tester.tap(find.text('双列'));
      await tester.pumpAndSettle();
      expect(columns, 2);
      expect(container.read(proxiesStyleSettingProvider), initial);
      expect(
        tester.getSemantics(find.text('双列')).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      await tester.tap(find.text('延迟'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅图标'));
      await tester.pumpAndSettle();
      final updated = container.read(proxiesStyleSettingProvider);
      expect(updated.sortType, ProxiesSortType.delay);
      expect(updated.iconStyle, ProxiesIconStyle.icon);
      expect(columns, 2);
      expect(find.byIcon(SurgeIcons.confirm), findsNothing);
      for (final label in ['双列', '延迟', '仅图标']) {
        expect(
          tester.getSemantics(find.text(label)).flagsCollection.isSelected,
          Tristate.isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.1, 2.0]) {
    testWidgets(
      'narrow sheet disables pairing and keeps English labels readable at $scale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 520));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          _host(
            _sheet(const ProxiesSetting(columns: 1)),
            zh: false,
            scale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('1 column'), findsOneWidget);
        expect(find.byIcon(SurgeIcons.confirm), findsNothing);
        final two = tester.getSemantics(find.text('2 columns'));
        expect(two.flagsCollection.isEnabled, Tristate.isFalse);
        expect(two.flagsCollection.isSelected, Tristate.isFalse);
        expect(
          tester.getSemantics(find.text('1 column')).flagsCollection.isSelected,
          Tristate.isTrue,
        );
        if (scale <= 1.2) {
          final middle = tester.getCenter(find.text('Standard')).dy;
          for (final label in ['none', 'Icon']) {
            expect(tester.getCenter(find.text(label)).dy, closeTo(middle, .5));
          }
        }
        await tester.ensureVisible(find.text('Standard'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Standard'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
