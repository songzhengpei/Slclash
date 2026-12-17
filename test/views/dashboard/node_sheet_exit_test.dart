import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' show Group, Proxy;
import 'package:fl_clash/providers/providers.dart' show delayProvider;
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final rebound in [false, true]) {
    testWidgets(
      'node sheet releases delay listeners after barrier dismissal, rebound=$rebound',
      (tester) async {
        const size = Size(384, 854);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const spec = StaticThemeSpec.grayBlackLight;
        final text = buildSlclashTextTheme();
        final live = <String>{};
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              delayProvider.overrideWith((ref, args) {
                live.add(args.proxyName);
                ref.onDispose(() => live.remove(args.proxyName));
                return null;
              }),
            ],
            child: MaterialApp(
              localizationsDelegates: const [AppLocalizations.delegate],
              theme: ThemeData(
                colorScheme: spec.colorScheme,
                textTheme: text,
                extensions: [
                  SurgeTypography.fromTextTheme(text),
                  SurgeTheme.fromColors(
                    spec.colors,
                    stateColors: spec.stateColors,
                  ),
                ],
              ),
              home: const Scaffold(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Riverpod keeps a callback registered without requesting a new frame.
        final baseline = tester.binding.transientCallbackCount;
        final context = tester.element(find.byType(Scaffold));
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          barrierColor: previewSheetBarrier(context),
          sheetAnimationStyle: bottomSheetAnimationStyle(context),
          builder: (_) => SizedBox(
            height: size.height * .65,
            child: const SheetProvider(
              type: SheetType.bottomSheet,
              child: DashboardNodeSelectionSheet(
                renewed: true,
                group: Group(
                  type: GroupType.Selector,
                  name: 'Demo',
                  all: [
                    Proxy(name: 'Alpha', type: 'ss'),
                    Proxy(name: 'Beta', type: 'ss'),
                  ],
                ),
                currentProxyName: 'Alpha',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final sheet = find.byType(DashboardNodeSelectionSheet);
        final route = ModalRoute.of(tester.element(sheet))!;
        expect(route, isA<ModalBottomSheetRoute<void>>());
        expect(live, unorderedEquals(['Alpha', 'Beta']));

        if (rebound) {
          final top = tester.getTopLeft(sheet).dy;
          final gesture = await tester.startGesture(
            Offset(size.width / 2, top + 8),
          );
          await gesture.moveBy(const Offset(0, 32));
          await gesture.moveBy(const Offset(0, 72));
          await tester.pump();
          expect(tester.getTopLeft(sheet).dy, greaterThan(top));
          await gesture.up();
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(sheet).dy, closeTo(top, .1));
          expect(route.isCurrent, isTrue);
        }

        await tester.tapAt(const Offset(192, 80));
        await tester.pump();
        await tester.pump(SurgeMotion.sheetExit ~/ 2);
        expect(route.animation!.status, AnimationStatus.reverse);
        expect(sheet, findsOneWidget);
        expect(live, unorderedEquals(['Alpha', 'Beta']));

        await tester.pumpAndSettle(const Duration(milliseconds: 16));
        expect(sheet, findsNothing);
        await route.completed;
        // Keep the parent scope alive for Riverpod's auto-disposal grace frame.
        await tester.pump(Duration.zero);
        expect(live, isEmpty);
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.binding.transientCallbackCount, baseline);
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  }
}
