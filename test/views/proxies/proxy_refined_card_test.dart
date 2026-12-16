import 'dart:ui' as ui;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' show Proxy, SelectedProxyState;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _name = 'HK 01 long example streaming group Premium';
const _target = '🇭🇰 long example resolved destination 0123';
final _active = find.byKey(const ValueKey('scrolling-proxy-label-active'));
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

Widget _card(
  ProxyLabelPlaybackCoordinator playback, {
  bool selected = true,
  bool reduced = false,
  String name = _name,
  String target = _target,
  int delay = 19,
}) => ProviderScope(
  overrides: [
    selectedProxyNameProvider.overrideWith((_, _) => selected ? name : null),
    realSelectedProxyStateProvider(
      name,
    ).overrideWithValue(SelectedProxyState(group: true, proxyName: target)),
    delayProvider(proxyName: name, testUrl: null).overrideWithValue(delay),
  ],
  child: MaterialApp(
    theme: _theme,
    localizationsDelegates: const [AppLocalizations.delegate],
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(384, 800),
        disableAnimations: reduced,
      ),
      child: Scaffold(
        body: ListView(
          children: [
            Center(
              child: SizedBox(
                width: 182,
                height: 61,
                child: ProxyCard(
                  groupName: 'G',
                  testUrl: null,
                  proxy: Proxy(name: name, type: 'Selector'),
                  groupType: GroupType.Selector,
                  type: ProxyCardType.expand,
                  compactColumn: true,
                  refined: true,
                  coordinator: playback,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

String _playing(WidgetTester tester) => tester
    .widget<EmojiText>(
      find.descendant(of: _active, matching: find.byType(EmojiText)),
    )
    .text;

void main() {
  testWidgets('selected label preserves the docked edge on both stops', (
    tester,
  ) async {
    final playback = ProxyLabelPlaybackCoordinator()..setPageActive(true);
    addTearDown(playback.dispose);
    await tester.pumpWidget(_card(playback, target: 'HK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 801));
    await tester.pump();
    final label = tester.element(_active);
    final mask = find.ancestor(of: _active, matching: find.byType(ShaderMask));
    Future<(int, int)?> edgeAlpha() {
      final shader = tester.widget<ShaderMask>(mask).shaderCallback;
      return tester.runAsync(() async {
        const bounds = Rect.fromLTWH(0, 0, 120, 1);
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        final gradient = shader(bounds);
        canvas.drawRect(bounds, Paint()..shader = gradient);
        final picture = recorder.endRecording();
        final image = await picture.toImage(120, 1);
        final pixels = await image.toByteData();
        final result = (pixels!.getUint8(3), pixels.getUint8(479));
        image.dispose();
        picture.dispose();
        gradient.dispose();
        return result;
      });
    }

    final start = await edgeAlpha();
    expect(start!.$1, 255);
    expect(start.$2, lessThan(20));
    await tester.pump(const Duration(milliseconds: 2000));
    final middle = await edgeAlpha();
    expect(middle!.$1, lessThan(20));
    expect(middle.$2, lessThan(20));
    await tester.pump(const Duration(milliseconds: 2100));
    final end = await edgeAlpha();
    expect(end!.$1, lessThan(20));
    expect(end.$2, 255);
    expect(tester.element(_active), same(label));
    playback.setPageActive(false);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unselected names use one continuous ellipsis and their actual end',
    (tester) async {
      final playback = ProxyLabelPlaybackCoordinator()..setPageActive(true);
      addTearDown(playback.dispose);
      await tester.pumpWidget(_card(playback, selected: false));
      await tester.pump(const Duration(seconds: 1));
      final labels = tester.widgetList<EmojiText>(find.byType(EmojiText));
      expect(labels, hasLength(2));
      expect(labels.first.text, endsWith('…ium'));
      expect(labels.last.text, endsWith('…0123'));
      expect(_active, findsNothing);
      expect(
        tester
            .widget<LongPressFullText>(find.byType(LongPressFullText))
            .message,
        '$_name: $_target · Selector',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected names play in order, independently of delay refresh and scrolling',
    (tester) async {
      final playback = ProxyLabelPlaybackCoordinator()..setPageActive(true);
      addTearDown(playback.dispose);
      await tester.pumpWidget(_card(playback));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pump();
      expect(_playing(tester), _name);
      final position = tester.getTopRight(find.byType(ProxyDelayPill));
      await tester.pump(const Duration(milliseconds: 350));
      final before = tester
          .widget<SingleChildScrollView>(_active)
          .controller!
          .offset;
      expect(before, greaterThan(0));
      await tester.pumpWidget(_card(playback, delay: 1928));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_playing(tester), _name);
      expect(
        tester.widget<SingleChildScrollView>(_active).controller!.offset,
        greaterThan(before),
      );
      expect(tester.getTopRight(find.byType(ProxyDelayPill)), position);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pump();
      expect(_playing(tester), _target);
      playback.setListScrolling(true);
      await tester.pump();
      expect(_active, findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(_active, findsNothing);
      playback.setListScrolling(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 801));
      expect(_playing(tester), _target);
      playback.setPageActive(false);
      await tester.pump();
      expect(_active, findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(playback.hasActivePlayback, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (name, target, reduced, expected) in [
    ('HK', '01', false, null),
    ('HK', _target, false, _target),
    (_name, '01', false, _name),
    (_name, _target, true, null),
  ]) {
    testWidgets('individual overflow $name / $target / reduced=$reduced', (
      tester,
    ) async {
      final playback = ProxyLabelPlaybackCoordinator()..setPageActive(true);
      addTearDown(playback.dispose);
      await tester.pumpWidget(
        _card(playback, name: name, target: target, reduced: reduced),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pump();
      if (expected == null) {
        expect(_active, findsNothing);
      } else {
        expect(_playing(tester), expected);
      }
      playback.setPageActive(false);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }
}
