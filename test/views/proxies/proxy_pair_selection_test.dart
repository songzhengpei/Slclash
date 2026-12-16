import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' show Proxy, SelectedProxyState;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/views/proxies/proxy_pair_row.dart';

const _long = 'Tokyo Premium Streaming Line 00123';

Widget _pair(
  ProxyLabelPlaybackCoordinator playback, {
  required String name,
  required double width,
  bool renewal = true,
}) {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  final inset = proxySectionInset(refinedPair: true, renewal: renewal);
  return ProviderScope(
    overrides: [
      selectedProxyNameProvider.overrideWith((_, _) => name),
      realSelectedProxyStateProvider(
        name,
      ).overrideWithValue(SelectedProxyState(proxyName: name)),
      delayProvider(proxyName: name, testUrl: null).overrideWithValue(1234),
    ],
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
        body: SizedBox(
          width: width,
          height: 61,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: ProxyPairRow(
              last: true,
              first: ProxyCard(
                groupName: 'G',
                testUrl: null,
                proxy: Proxy(name: name, type: 'VLESS'),
                groupType: GroupType.Selector,
                type: ProxyCardType.expand,
                compactColumn: true,
                refined: true,
                renewal: renewal,
                coordinator: playback,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('single and renewed pairs share the same inset', () {
    expect(proxySectionInset(refinedPair: false, renewal: true), 16);
    expect(proxySectionInset(refinedPair: true, renewal: true), 16);
    expect(proxySectionInset(refinedPair: true, renewal: false), 10);
  });
  for (final width in [344.0, 384.0]) {
    testWidgets('check hugs short name at $width and legacy uses indicator', (
      tester,
    ) async {
      final playback = ProxyLabelPlaybackCoordinator()..setPageActive(true);
      addTearDown(playback.dispose);
      for (final renewal in [false, true]) {
        await tester.pumpWidget(
          _pair(playback, name: 'HK', width: width, renewal: renewal),
        );
        await tester.pump();
        final row = tester.widget<SurgeSelectableRow>(
          find.byType(SurgeSelectableRow),
        );
        expect(
          row.presentation,
          renewal
              ? SurgeSelectionPresentation.subtle
              : SurgeSelectionPresentation.list,
        );
        final check = find.byType(SelectionCheck);
        expect(check, renewal ? findsOneWidget : findsNothing);
        if (renewal) {
          expect(
            tester.getTopLeft(check).dx,
            closeTo(tester.getTopRight(find.byType(EmojiText)).dx, .1),
          );
          expect(
            tester.getSize(find.byType(ProxyCard)).width,
            (width - 32) / 2,
          );
        }
        expect(tester.takeException(), isNull);
      }
    });
    testWidgets('check stays fixed during playback at $width', (tester) async {
      final playback = ProxyLabelPlaybackCoordinator()..setPageActive(true);
      addTearDown(playback.dispose);
      await tester.pumpWidget(_pair(playback, name: _long, width: width));
      await tester.pump();
      final check = find.byType(SelectionCheck);
      final position = tester.getCenter(check);
      expect(
        tester.widget<EmojiText>(find.byType(EmojiText)).text,
        endsWith('00123'),
      );
      expect(
        tester
            .widget<LongPressFullText>(find.byType(LongPressFullText))
            .message,
        _long,
      );
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('scrolling-proxy-label-active')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getCenter(check), position);
      expect(find.text('1234 ms'), findsOneWidget);
      expect(tester.takeException(), isNull);
      playback.setPageActive(false);
      await tester.pumpAndSettle();
    });
  }
}
