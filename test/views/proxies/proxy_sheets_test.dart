import 'dart:ui' show Tristate;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/header_lab.dart';
import 'package:fl_clash/views/proxies/proxy_toolbar.dart';
import 'package:fl_clash/views/proxies/setting.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_lab.dart';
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
    glass04: true,
    color: _spec.colors.card,
    header: const SizedBox(height: 76),
    body: child,
  ),
);

void main() {
  testWidgets(
    'direct targets preserve dimensions, long press and optional providers',
    (tester) async {
      final lab = HeaderLab();
      addTearDown(lab.dispose);
      var settings = 0;
      var providers = 0;
      Widget toolbar(bool available) => _host(
        Center(
          child: ProxyToolbar.sheets(
            onSettings: () => settings++,
            onProviders: available ? () => providers++ : null,
            wrapMore: (widget) => lab.target(counts: () => [], child: widget),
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
      expect(find.text('04 轻透磨砂'), findsOneWidget);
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
        await tester.ensureVisible(find.text('Standard'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Standard'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
