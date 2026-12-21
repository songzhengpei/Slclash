import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/null_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:re_editor/re_editor.dart';

const _size = Size(384, 803);
const _yaml = '''# Example profile
mode: rule
ipv6: true

dns:
  enable: true
  nameserver:
    - 192.0.2.1
    - 192.0.2.2
  fallback:
    - 198.51.100.1

hosts:
  local.example: 127.0.0.1''';

Widget _list() => const ListInputPage(
  renewal: true,
  title: '域名列表',
  items: [
    'localhost',
    '*.example.org',
    'services.example.net',
    '*.local',
    'updates.example.org',
    '*.example.com',
  ],
  titleBuilder: Text.new,
);
Widget _map() => MapInputPage(
  renewal: true,
  title: 'Hosts',
  map: const {
    'local.example': '127.0.0.1',
    'api.example.org': '192.0.2.120',
    'images.example.net': '198.51.100.1',
    'cdn.example.org': '2001:db8:85a3:0000:0000:8a2e:0370:7334',
  },
  titleBuilder: (v) => Text(v.key),
  subtitleBuilder: (v) => Text(v.value),
);
Widget _scan(VoidCallback onPick, VoidCallback onTorch) => ScanViewfinder(
  scanWindow: Rect.fromCenter(
    center: _size.center(Offset.zero),
    width: _size.width * .67,
    height: _size.width * .67,
  ),
  camera: const SizedBox.expand(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff33454d), Color(0xffa9b5ad), Color(0xff5d6662)],
        ),
      ),
    ),
  ),
  torch: ScanTorchButton(state: TorchState.off, onTap: onTorch),
  onPick: onPick,
);
Widget _error() => InitErrorScreen(
  renewal: true,
  error: 'FormatException: https://example.org/private?key=SENTINEL',
  stack: StackTrace.fromString(
    '#0      Settings.load (file:///private/SENTINEL/settings.dart:31)\n#1      App.initialize (app.dart:23)\n#2      main (main.dart:12)',
  ),
);

Future<void> _mount(
  WidgetTester tester,
  Widget page, {
  Size size = _size,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: const Locale('zh', 'CN'),
        home: const Scaffold(),
        initialRoute: '/view',
        routes: {
          '/view': (_) => RepaintBoundary(key: const Key('page'), child: page),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('empty map keeps one add action and no secondary action', (
    tester,
  ) async {
    await _mount(
      tester,
      MapInputPage(
        renewal: true,
        title: 'Hosts',
        map: const {},
        titleBuilder: (v) => Text(v.key),
      ),
    );
    final status = tester.widget<NullStatus>(find.byType(NullStatus));
    expect(status.emptyIcon, SurgeIcons.code);
    expect(status.action, isNull);
    expect(find.byIcon(SurgeIcons.add), findsOneWidget);
  });

  testWidgets('list: reorder, select all and delete', (tester) async {
    await _mount(tester, _list());
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(0, 2);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('localhost')).dy,
      greaterThan(tester.getTopLeft(find.text('services.example.net')).dy),
    );
    final selector = find.byType(SurgeSelectIndicator).first;
    expect(tester.getSize(selector), const Size.square(21));
    expect(
      tester.getSize(
        find.ancestor(of: selector, matching: find.byType(IconButton)),
      ),
      const Size.square(48),
    );
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(tester.widget<SurgeSelectIndicator>(selector).selected, isTrue);
    await tester.tap(find.byIcon(SurgeIcons.selectAll));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(SurgeIcons.delete));
    await tester.pumpAndSettle();
    expect(find.text('localhost'), findsNothing);
    final status = tester.widget<NullStatus>(find.byType(NullStatus));
    expect(status.emptyIcon, SurgeIcons.list);
    expect(status.action, isNull);
    expect(find.byIcon(SurgeIcons.add), findsOneWidget);
  });
  testWidgets(
    'map keeps full values below their keys and removes only selected entry',
    (tester) async {
      await _mount(tester, _map(), size: const Size(320, 650));
      expect(
        tester.getTopLeft(find.text('127.0.0.1')).dy,
        greaterThan(tester.getTopLeft(find.text('local.example')).dy),
      );
      expect(find.textContaining('2001:db8'), findsOneWidget);
      await tester.tap(find.byType(SurgeSelectIndicator).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(SurgeIcons.delete));
      await tester.pumpAndSettle();
      expect(find.text('local.example'), findsNothing);
      expect(find.text('api.example.org'), findsOneWidget);
    },
  );
  testWidgets(
    'editor keeps dirty save and exposes search and replace at 320dp',
    (tester) async {
      String? saved;
      await _mount(
        tester,
        EditorPage(
          renewal: true,
          title: '示例配置',
          content: _yaml,
          onSave: (_, title, body) => saved = body,
        ),
        size: const Size(320, 650),
      );
      final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
      expect(editor.readOnly, isFalse);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await tester.tap(find.byIcon(SurgeIcons.save));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      editor.controller!.text = 'edited';
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(SurgeIcons.save));
      await tester.pumpAndSettle();
      expect(saved, 'edited');
      await tester.tap(find.byIcon(SurgeIcons.search));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('展开替换'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('全部替换'), findsOneWidget);
      expect(find.byTooltip('收起替换'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('全部替换'), findsNothing);
      expect(editor.controller!.text, 'edited');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('leaving a dirty profile offers save, back and discard', (
    tester,
  ) async {
    final checked = <String>[];
    await _mount(
      tester,
      EditorPage(
        renewal: true,
        title: '示例配置',
        content: _yaml,
        validateProfile: (data) async {
          checked.add(data);
          return '';
        },
      ),
    );
    final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
    editor.controller!.text = 'mode: direct';
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('保存配置修改？', findRichText: true), findsWidgets);
    expect(find.text('放弃修改'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(editor.controller!.text, 'mode: direct');
    expect(checked, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    expect(checked, ['mode: direct']);
    expect(find.byType(EditorPage), findsNothing);
  });
  test(
    'empty and invalid QR captures stay open, valid text URL is accepted',
    () {
      expect(scannedProfileUrl(const []), isNull);
      expect(scannedProfileUrl(const [Barcode(rawValue: 'not a URL')]), isNull);
      expect(
        scannedProfileUrl(const [
          Barcode(rawValue: 'ftp://example.org'),
          Barcode(rawValue: ' https://example.org/test '),
        ]),
        'https://example.org/test',
      );
    },
  );

  testWidgets('viewfinder actions without a camera', (tester) async {
    var actions = 0;
    await _mount(tester, _scan(() => actions++, () => actions++));
    await tester.tap(find.text('从相册选择'));
    await tester.tap(find.byTooltip('手电筒'));
    expect(actions, 2);
  });
  testWidgets(
    'startup failure copies error and stack without extensions or providers',
    (tester) async {
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(MaterialApp(home: _error()));
      await tester.tap(find.text('Copy details'));
      await tester.pumpAndSettle();
      expect(copied, contains('FormatException'));
      expect(copied, contains('Settings.load'));
      expect(copied, isNot(contains('SENTINEL')));
      expect(find.textContaining('SENTINEL'), findsNothing);
    },
  );
}
