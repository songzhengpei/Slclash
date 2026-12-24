import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' show Group;
import 'package:fl_clash/providers/providers.dart'
    show selectedProxyNameProvider;
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/fade_box.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _text = buildSlclashTextTheme();
final _spec = StaticThemeSpec.values.first;
final _theme = ThemeData(
  colorScheme: _spec.colorScheme,
  textTheme: _text,
  extensions: [
    SurgeTypography.fromTextTheme(_text),
    SurgeTheme.fromColors(_spec.colors, stateColors: _spec.stateColors),
  ],
);

Widget _host(Widget child, {bool reduced = false}) => MaterialApp(
  theme: _theme,
  localizationsDelegates: const [AppLocalizations.delegate],
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(384, 800),
      disableAnimations: reduced,
    ),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('later headers are visible on the first frame after each fold', (
    tester,
  ) async {
    final coordinator = ProxyLabelPlaybackCoordinator();
    addTearDown(coordinator.dispose);
    Future<void> pumpRows(int nodes) => tester.pumpWidget(
      ProviderScope(
        overrides: [selectedProxyNameProvider.overrideWith((_, _) => null)],
        child: _host(
          ListView.builder(
            itemCount: nodes + 4,
            itemExtent: 74,
            itemBuilder: (_, index) {
              if (index > 0 && index <= nodes) return const SizedBox();
              final name = 'Group ${index == 0 ? 0 : index - nodes}';
              return ListHeader(
                key: ValueKey(name),
                group: Group(name: name, type: GroupType.Selector),
                isExpand: index == 0 && nodes > 0,
                onChange: (_) {},
                onScrollToSelected: (_) {},
                labelPlaybackCoordinator: coordinator,
              );
            },
          ),
        ),
      ),
    );
    for (final nodes in [2, 40]) {
      await pumpRows(nodes);
      await tester.pumpAndSettle();
      await pumpRows(0);
      expect(find.byType(ListHeader), findsNWidgets(4));
      expect(find.byType(FadeScaleEnterBox), findsNothing);
      final first = tester.getTopLeft(
        find.byKey(const ValueKey('Group 0')).first,
      );
      for (var i = 1; i < 4; i++) {
        final header = find.byKey(ValueKey('Group $i')).first;
        expect(tester.getTopLeft(header).dy, first.dy + 74 * i);
        expect(header.hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'path keeps its replay identity and uses available subtitle space',
    (tester) async {
      final coordinator = ProxyLabelPlaybackCoordinator();
      addTearDown(coordinator.dispose);
      const name = 'Group A / Group B / A very long node name';
      Future<void> pump(double width, {String path = name}) =>
          tester.pumpWidget(
            _host(
              SizedBox(
                width: width,
                child: ProxyHeaderSubtitle(
                  displayLabel: path,
                  ownerKey: 'Group A',
                  order: 2,
                  coordinator: coordinator,
                  expanded: true,
                ),
              ),
            ),
          );
      final label = find.byType(ScrollingProxyLabel);
      final type = find.text('LoadBalance');
      await pump(240);
      final originalHeight = tester.getSize(label).height;
      for (final width in [240.0, 148.0]) {
        await pump(width);
        final caption = tester.widget<ScrollingProxyLabel>(label);
        expect(caption.text, name);
        expect(caption.ownerKey, 'Group A');
        expect(caption.coordinator, same(coordinator));
        expect(caption.order, 2);
        expect(caption.replayToken, true);
        expect(caption.enableInternalLongPress, isFalse);
        expect(tester.getSize(label).height, originalHeight);
        expect(tester.getSize(label).width, greaterThan(width / 2));
        expect(type, findsNothing);
        expect(tester.takeException(), isNull);
      }
      await pump(86);
      expect(label, findsOneWidget);
      expect(type, findsNothing);
      expect(tester.takeException(), isNull);
      await pump(86, path: '');
      expect(label, findsNothing);
      expect(type, findsNothing);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'same toggle center and hit area across changes, reduced=$reduced',
      (tester) async {
        var taps = 0;
        Future<void> pump(bool expanded) => tester.pumpWidget(
          _host(
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ProxyHeaderActions(
                  expanded: expanded,
                  toggleLabel: expanded ? 'Collapse' : 'Expand',
                  onToggle: () => taps++,
                  expandedActions: [
                    SoftOsDockButton(
                      tooltip: 'Locate',
                      icon: Icons.place,
                      onTap: () {},
                    ),
                    const SoftOsDockDivider(height: 18),
                    SoftOsDockButton(
                      tooltip: 'Test',
                      icon: Icons.network_check,
                      onTap: () {},
                    ),
                    const SoftOsDockDivider(height: 18),
                  ],
                ),
              ],
            ),
            reduced: reduced,
          ),
        );
        final button = find.byTooltip('Expand');
        await pump(false);
        final target = tester.getRect(button);
        await tester.tap(button);
        expect(taps, 1);
        await pump(true);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();
        final collapse = find.byTooltip('Collapse');
        expect(tester.getRect(collapse), target);
        await tester.tap(collapse);
        expect(taps, 2);
        await pump(false);
        await tester.pumpAndSettle();
        expect(tester.getRect(button), target);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
