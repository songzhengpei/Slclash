import 'package:fl_clash/providers/providers.dart' show delayProvider;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' show Group, Profile, Proxy;
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/views/proxies/empty.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/null_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(Widget child, {double scale = 1}) {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  return ProviderScope(
    overrides: [delayProvider.overrideWith((_, _) => null)],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [
          SurgeTypography.fromTextTheme(text),
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        ],
      ),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  test('only confirmed absence of profiles overrides group loading', () {
    const profiles = [
      Profile(id: 1, label: 'Example', autoUpdateDuration: Duration.zero),
    ];
    const empty = AsyncData<List<Profile>>([]);
    expect(proxyProfilesConfirmedEmpty(const AsyncLoading(), []), isFalse);
    expect(
      proxyProfilesConfirmedEmpty(
        const AsyncError('read', StackTrace.empty),
        [],
      ),
      isFalse,
    );
    expect(proxyProfilesConfirmedEmpty(const AsyncData(profiles), []), isFalse);
    expect(proxyProfilesConfirmedEmpty(empty, profiles), isFalse);
    expect(proxyProfilesConfirmedEmpty(empty, []), isTrue);
  });

  testWidgets('short viewport keeps one accessible action and all detail', (
    tester,
  ) async {
    var taps = 0;
    for (final kind in ProxiesEmptyStateKind.values) {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 270,
            height: 180,
            child: ProxiesEmptyState(
              renewed: true,
              kind: kind,
              label: kind.name,
              description:
                  'A provider may be unavailable. Please try again later.',
              actionLabel: 'Refresh groups',
              onAction: () => taps++,
            ),
          ),
          scale: 1.8,
        ),
      );
      expect(tester.takeException(), isNull);
      if (kind == ProxiesEmptyStateKind.loading) {
        final progress = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        expect(progress.backgroundColor, isNotNull);
        expect(find.byType(EmptyStatusAction), findsNothing);
      } else {
        final action = find.byType(EmptyStatusAction);
        await tester.ensureVisible(action);
        await tester.pump();
        await tester.tap(action);
      }
    }
    expect(taps, 4);
  });

  testWidgets('empty header has a subtitle and cannot start a fold', (
    tester,
  ) async {
    final coordinator = ProxyLabelPlaybackCoordinator();
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 352,
          height: 74,
          child: ListHeader(
            renewed: true,
            enterAnimated: false,
            group: const Group(name: 'Test', type: GroupType.Selector),
            isExpand: false,
            onChange: (_) => fail('empty fold'),
            onScrollToSelected: (_) => fail('empty locate'),
            labelPlaybackCoordinator: coordinator,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ScrollingProxyLabel>(find.byType(ScrollingProxyLabel)).text,
      'Proxy group is empty',
    );
    await tester.tapAt(tester.getCenter(find.byType(ListHeader)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty node sheet and unmatched search have distinct controls', (
    tester,
  ) async {
    Widget sheet(List<Proxy> nodes) => host(
      DashboardNodeSelectionSheet(
        renewed: true,
        group: Group(type: GroupType.Selector, name: 'Test', all: nodes),
        currentProxyName: 'Alpha',
      ),
    );
    await tester.pumpWidget(sheet([]));
    await tester.pumpAndSettle();
    expect(find.text('Proxy group is empty'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(sheet([const Proxy(name: 'Alpha', type: 'ss')]));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pump();
    expect(find.text('No Search results'), findsOneWidget);
    final locate = find.widgetWithIcon(IconButton, SurgeIcons.selector);
    expect(tester.widget<IconButton>(locate).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump();
    expect(tester.widget<IconButton>(locate).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
