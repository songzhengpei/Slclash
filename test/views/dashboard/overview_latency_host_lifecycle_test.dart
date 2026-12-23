import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_bento_grid.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DashboardResponsiveLayout _layout(double width) {
  return DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: DashboardResponsiveLayout.referenceViewportHeight,
    textScaler: TextScaler.noScaling,
  );
}

Widget _app(DashboardResponsiveLayout layout, {Widget? child}) {
  final textTheme = buildSlclashTextTheme();
  final typography = SurgeTypography.fromTextTheme(textTheme);
  return ProviderScope(
    overrides: [
      uiAutoRefreshEnabledProvider.overrideWithValue(false),
      appForegroundProvider.overrideWithValue(true),
      currentPageLabelProvider.overrideWithValue(PageLabel.dashboard),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      theme: ThemeData(
        textTheme: textTheme,
        extensions: [SurgeTheme.light(), typography],
      ),
      home: Scaffold(
        body: SizedBox(
          width: layout.viewportWidth,
          height: 720,
          child:
              child ??
              OverviewModuleBlock(
                layout: layout,
                module: DashboardModule.latency,
              ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(OverviewLatencyHostLifecycle.reset);

  testWidgets(
    'narrow station samples announce complete readings without a live probe',
    (tester) async {
      final layout = _layout(320);
      await tester.pumpWidget(
        _app(
          layout,
          child: DashboardBentoGrid(
            layout: layout,
            modules: const [DashboardModule.latency],
            tileBuilder: (layout, module) => OverviewModuleBlock(
              layout: layout,
              module: module,
              preview: true,
              sample: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'GitHub, 香港, 68 ms',
        'YouTube, 日本, 142 ms',
        'ChatGPT, 新加坡, 103 ms',
      ]) {
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(label))),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const ValueKey(DashboardModule.latency)));
      await tester.pump(const Duration(seconds: 61));
      expect(OverviewLatencyHostLifecycle.mounts, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only a long press on the module opens the editor', (
    tester,
  ) async {
    final layout = _layout(384);
    final edits = <DashboardModule>[];
    await tester.pumpWidget(
      _app(
        layout,
        child: DashboardBentoGrid(
          layout: layout,
          modules: const [DashboardModule.traffic],
          onLongPressModule: edits.add,
          tileBuilder: (layout, module) => OverviewModuleBlock(
            layout: layout,
            module: module,
            preview: true,
            sample: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final tile = find.byKey(const ValueKey(DashboardModule.traffic));
    await tester.tap(tile);
    expect(edits, isEmpty);
    await tester.longPress(tile);
    expect(edits, [DashboardModule.traffic]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'delayed preferences and hidden rows never mount a probe, swapping keeps its session',
    (tester) async {
      final layout = _layout(384);
      Future<void> display(
        List<DashboardModule> modules, {
        bool ready = true,
      }) async {
        await tester.pumpWidget(
          _app(
            layout,
            child: DashboardBentoGrid(
              layout: layout,
              modules: ready ? modules : const [],
              tileBuilder: (layout, module) => module == DashboardModule.latency
                  ? OverviewModuleBlock(layout: layout, module: module)
                  : const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      const active = [DashboardModule.usage, DashboardModule.latency];
      const hidden = [DashboardModule.runtime, DashboardModule.usage];
      await display(active, ready: false);
      await display(hidden);
      expect(OverviewLatencyHostLifecycle.mounts, 0);
      await display(active);
      final station = find.byType(OverviewModuleBlock);
      final initial = tester.getTopLeft(station);
      await display(active.reversed.toList());
      expect(tester.getTopLeft(station).dy, lessThan(initial.dy));
      expect(OverviewLatencyHostLifecycle.mounts, 1);
      expect(OverviewLatencyHostLifecycle.disposes, 0);
      await display(hidden);
      expect(station, findsNothing);
      expect(OverviewLatencyHostLifecycle.disposes, 1);
      await tester.pump(const Duration(seconds: 61));
      await display(active);
      expect(OverviewLatencyHostLifecycle.mounts, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(OverviewLatencyHostLifecycle.disposes, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'session changes reuse the host and cancel queued retests on dispose',
    (tester) async {
      await tester.pumpWidget(_app(_layout(384)));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OverviewModuleBlock)),
        listen: false,
      );
      for (final (runtime, paused) in <(int?, bool)>[
        (100, false),
        (null, true),
        (200, false),
        (null, false),
      ]) {
        container.read(runTimeProvider.notifier).value = runtime;
        container.read(isSmartStoppedProvider.notifier).set(paused);
        await tester.pump(const Duration(milliseconds: 16));
        expect(OverviewLatencyHostLifecycle.mounts, 1);
        expect(OverviewLatencyHostLifecycle.disposes, 0);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
      expect(OverviewLatencyHostLifecycle.disposes, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reflow breakpoint does not remount OverviewLatencyHost state', (
    tester,
  ) async {
    final wide = _layout(384);
    final narrow = _layout(225);
    expect(wide.requiresReflow, isFalse);
    expect(narrow.requiresReflow, isTrue);

    await tester.pumpWidget(_app(wide));
    await tester.pump();
    expect(OverviewLatencyHostLifecycle.mounts, 1);
    expect(OverviewLatencyHostLifecycle.disposes, 0);

    await tester.pumpWidget(_app(narrow));
    await tester.pump();
    expect(
      OverviewLatencyHostLifecycle.mounts,
      1,
      reason: 'false → true reflow must keep LatencyHost state',
    );
    expect(OverviewLatencyHostLifecycle.disposes, 0);

    await tester.pumpWidget(_app(wide));
    await tester.pump();
    expect(
      OverviewLatencyHostLifecycle.mounts,
      1,
      reason: 'true → false reflow must keep LatencyHost state',
    );
    expect(OverviewLatencyHostLifecycle.disposes, 0);
    expect(tester.takeException(), isNull);
  });
}
