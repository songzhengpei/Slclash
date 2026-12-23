import 'dart:async';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/views/developer.dart';
import 'package:fl_clash/views/theme.dart';
import 'package:fl_clash/views/tool_detail.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget page, {
  bool large = false,
  bool bound = false,
  SurgeTheme? palette,
}) async {
  final size = Size(large ? 320 : 384, 803);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  if (bound) {
    container.read(davSettingProvider.notifier).value = const DAVProps(
      uri: 'https://sample.invalid',
      user: 'private-account',
      password: 'fixture',
      fileName: 'private-folder/SlClash.zip',
    );
  }
  final text = buildSlclashTextTheme();
  final spec = large
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: large ? const Locale('en') : const Locale('zh', 'CN'),
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            palette ??
                SurgeTheme.fromColors(
                  spec.colors,
                  stateColors: spec.stateColors,
                ),
          ],
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  group('launcher icon', () {
    String current = 'default';
    final writes = <String>[];
    Future<String> Function(String)? onWrite;
    bool readFailure = false;
    setUp(() {
      current = 'default';
      writes.clear();
      onWrite = null;
      readFailure = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(App().methodChannel, (call) async {
            if (call.method == 'getLauncherIcon') {
              if (readFailure) throw PlatformException(code: 'read');
              return current;
            }
            expect(call.method, 'setLauncherIcon');
            final id = call.arguments as String;
            writes.add(id);
            current = await (onWrite?.call(id) ?? Future.value(id));
            return current;
          });
    });
    Finder option(String id) => find.byKey(ValueKey('launcher-$id'));
    void checkSelection(WidgetTester tester, String id) {
      final item = option(id);
      final cell = tester.getRect(item);
      final thumbnail = tester.getRect(
        find.descendant(of: item, matching: find.byType(OverflowBox)),
      );
      final check = tester.getRect(
        find.descendant(of: item, matching: find.byType(SlIcon)),
      );
      expect(thumbnail.center, offsetMoreOrLessEquals(cell.center));
      expect(check.left, greaterThan(thumbnail.right));
      expect(
        check.center,
        offsetMoreOrLessEquals(
          Offset((thumbnail.right + cell.right) / 2, cell.center.dy),
        ),
      );
    }

    Finder apply() => find.widgetWithText(FilledButton, '应用所选图标');
    Future<void> tap(WidgetTester tester, Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    for (final renewal in [true, false]) {
      testWidgets('preview and dismiss, renewal=$renewal', (tester) async {
        await _mount(tester, ThemeView(renewal: renewal));
        await tap(tester, find.text('应用图标'));
        expect(tester.widget<FilledButton>(apply()).onPressed, isNull);
        final original = find.descendant(
          of: option('default'),
          matching: find.byType(Image),
        );
        expect(
          tester.widget<Image>(original).image,
          const AssetImage('assets/images/icon/launcher_default.png'),
        );
        expect(tester.getSize(original), const Size.square(69));
        checkSelection(tester, 'default');
        expect(
          tester.getCenter(option('default')).dy,
          tester.getCenter(option('04a')).dy,
        );
        expect(
          tester.getCenter(option('10c')).dx,
          tester.getCenter(apply()).dx,
        );
        expect(
          find.descendant(
            of: option('default'),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color ==
                      SurgeTheme.of(
                        tester.element(option('default')),
                      ).selectedFill,
            ),
          ),
          findsNothing,
        );
        final targets = <Rect>[];
        for (final color in ['04', '06', '09', '10']) {
          for (final finish in ['a', 'b', 'c']) {
            final item = option(color + finish);
            expect(item, findsOneWidget);
            final image = find.descendant(
              of: item,
              matching: find.byType(SvgPicture),
            );
            expect(tester.getSize(image), const Size.square(69));
            expect(tester.getSize(item).height, greaterThanOrEqualTo(48));
            final node = tester.getSemantics(item);
            expect(node.label, isNotEmpty);
            var transform = Matrix4.identity();
            for (SemanticsNode? n = node; n != null; n = n.parent) {
              if (n.transform case final matrix?) {
                transform = matrix.multiplied(transform);
              }
            }
            final bounds = MatrixUtils.transformRect(transform, node.rect);
            expect(targets.any(bounds.overlaps), isFalse);
            targets.add(bounds);
            expect(
              bounds.center,
              offsetMoreOrLessEquals(
                tester.getCenter(item) * tester.view.devicePixelRatio,
              ),
            );
          }
        }
        await tap(tester, option('04b'));
        checkSelection(tester, '04b');
        expect(find.text('翡翠 · 柔光玻璃'), findsOneWidget);
        expect(tester.widget<FilledButton>(apply()).onPressed, isNotNull);
        await tap(tester, option('default'));
        expect(tester.widget<FilledButton>(apply()).onPressed, isNull);
        await tap(tester, option('10c'));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(writes, isEmpty);
        expect(find.text('默认蓝紫'), findsOneWidget);
      });
    }
    testWidgets('about uses the native launcher icon without writing it', (
      tester,
    ) async {
      current = '06c';
      await _mount(tester, const AboutView(renewal: true));
      final image = tester.widget<SvgPicture>(find.byType(SvgPicture).first);
      expect(
        (image.bytesLoader as SvgAssetLoader).assetName,
        'assets/images/icon/launcher_06c.svg',
      );
      expect(writes, isEmpty);
    });
    testWidgets('failed read, failed write, retry and single in-flight apply', (
      tester,
    ) async {
      readFailure = true;
      current = '09c';
      await _mount(tester, const ThemeView(renewal: true));
      expect(find.text('点按重试'), findsOneWidget);
      readFailure = false;
      await tap(tester, find.text('点按重试'));
      expect(find.text('绯红 · 折射玻璃'), findsOneWidget);
      await tap(tester, find.text('应用图标'));
      await tap(tester, option('06a'));
      onWrite = (_) async => throw PlatformException(code: 'write');
      await tap(tester, apply());
      expect(find.text('更换失败，请重试'), findsOneWidget);
      expect(current, '09c');
      final pending = Completer<String>();
      onWrite = (_) => pending.future;
      await tester.tap(apply());
      await tester.tap(apply());
      await tester.pumpAndSettle();
      expect(writes, ['06a', '06a']);
      pending.complete('06a');
      await tester.pumpAndSettle();
      expect(find.text('钛银 · 纯渐变'), findsOneWidget);
      expect(apply(), findsNothing);
      onWrite = null;
      await tap(tester, find.text('应用图标'));
      await tap(tester, option('default'));
      await tap(tester, apply());
      expect(current, 'default');
      expect(find.text('默认蓝紫'), findsOneWidget);
    });
    testWidgets('only a confirmed launcher id counts as success', (
      tester,
    ) async {
      current = '04c';
      await _mount(tester, const ThemeView(renewal: true));
      await tap(tester, find.text('应用图标'));
      await tap(tester, option('09b'));
      onWrite = (_) async => '04c';
      await tap(tester, apply());
      expect(find.text('更换失败，请重试'), findsOneWidget);
      expect(find.text('绯红 · 柔光玻璃'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('翡翠 · 折射玻璃'), findsOneWidget);
      expect(writes, ['09b']);
    });
    testWidgets('large dark text scrolls on narrow viewport', (tester) async {
      await _mount(tester, const ThemeView(renewal: true), large: true);
      await tester.scrollUntilVisible(
        find.text('应用图标'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.text('应用图标'));
      await tester.binding.setSurfaceSize(const Size(320, 500));
      await tester.pumpAndSettle();
      await tap(tester, option('10c'));
      checkSelection(tester, '10c');
      expect(apply().hitTestable(), findsOneWidget);
      await tap(tester, apply());
      expect(current, '10c');
      expect(tester.takeException(), isNull);
    });
  });
  setUpAll(() {
    globalState.packageInfo = PackageInfo(
      appName: 'SlClash',
      packageName: 'org.example',
      version: '1.0.0',
      buildNumber: '1',
    );
    globalState.mihomoVersion = '1.2.3';
    globalState.mihomoReleaseDate = '2026-01-01';
    globalState.coreBuildTime = '';
  });
  for (final palette in [
    for (final spec in StaticThemeSpec.values)
      SurgeTheme.fromColors(spec.colors),
    for (final brightness in Brightness.values)
      SurgeTheme.fromColorScheme(
        ColorScheme.fromSeed(seedColor: Colors.teal, brightness: brightness),
      ),
  ]) {
    for (final black in [
      false,
      if (palette.brightness == Brightness.dark) true,
    ]) {
      testWidgets(
        'theme selectors ${palette.family} ${palette.brightness} black=$black',
        (tester) async {
          await _mount(
            tester,
            const ThemeView(renewal: true),
            palette: black
                ? palette.copyWith(background: Colors.black, card: Colors.black)
                : palette,
          );
          expect(find.byType(ToolDetailGroup), findsOneWidget);
          final tracks = find.byKey(const ValueKey('theme-choice-track'));
          expect(tracks, findsNWidgets(2));
          for (var i = 0; i < 2; i++) {
            final track = tracks.at(i);
            final indicator = find.descendant(
              of: track,
              matching: find.byKey(const ValueKey('theme-choice-indicator')),
            );
            final base =
                tester.widget<Container>(track).decoration as ShapeDecoration;
            final slider =
                tester.widget<DecoratedBox>(indicator).decoration
                    as ShapeDecoration;
            expect(base.shape, isA<StadiumBorder>());
            expect(slider.shape, isA<StadiumBorder>());
            expect(
              tester.getSize(track).height - tester.getSize(indicator).height,
              6,
            );
            expect(tester.getCenter(track).dy, tester.getCenter(indicator).dy);
            expect(
              (slider.color!.computeLuminance() + .05) /
                  (base.color!.computeLuminance() + .05),
              greaterThan(1.2),
            );
          }
        },
      );
    }
  }
  for (final dark in [false, true]) {
    testWidgets('glass cancel is distinct and readable, dark=$dark', (
      tester,
    ) async {
      await _mount(
        tester,
        Scaffold(
          body: SurgeDialogActionRow(
            cancelLabel: '取消',
            submitLabel: '打开',
            onCancel: () {},
            onSubmit: () {},
          ),
        ),
        large: dark,
      );
      final button = find.widgetWithText(FilledButton, '取消');
      final surge = SurgeTheme.of(tester.element(button));
      final style = tester.widget<FilledButton>(button).style!;
      final fill = style.backgroundColor!.resolve({})!;
      final ink = style.foregroundColor!.resolve({})!;
      double contrast(Color a, Color b) {
        final ratio =
            (a.computeLuminance() + .05) / (b.computeLuminance() + .05);
        return ratio < 1 ? 1 / ratio : ratio;
      }

      expect(contrast(fill, surge.card), greaterThan(1.2));
      expect(contrast(ink, fill), greaterThanOrEqualTo(5.5));
      expect(style.side!.resolve({}), isNotNull);
    });
  }

  testWidgets('mode, conditional presets and text scale remain live', (
    tester,
  ) async {
    final container = await _mount(tester, const ThemeView(renewal: true));
    final l = AppLocalizations.current;
    expect(
      tester
          .widgetList<ToolSymbolIcon>(find.byType(ToolSymbolIcon))
          .map((w) => w.symbol),
      containsAll([
        ToolSymbol.appearance,
        ToolSymbol.color,
        ToolSymbol.launcher,
        ToolSymbol.text,
      ]),
    );
    ThemeProps state() => container.read(themeSettingProvider);
    await tester.tap(find.text(l.dark));
    await tester.pumpAndSettle();
    expect(state().themeMode, ThemeMode.dark);
    if (state().dynamicColor) {
      await tester.tap(find.text(l.dynamicColor));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(l.darkMonochrome));
    await tester.pumpAndSettle();
    expect(find.text(l.darkMonochromeStyle), findsOneWidget);
    await tester.tap(find.text(l.dynamicColor));
    await tester.pumpAndSettle();
    expect(find.text(l.contentColor), findsOneWidget);
    expect(find.text(l.darkMonochrome), findsNothing);
    if (!state().textScale.enable) {
      await tester.tap(find.text(l.textScale));
      await tester.pumpAndSettle();
    }
    final slider = find.byType(Slider);
    expect(tester.getSize(slider).height, greaterThanOrEqualTo(44));
    final initial = state().textScale.scale;
    await tester.tapAt(tester.getTopLeft(slider) + const Offset(28, 24));
    await tester.pumpAndSettle();
    expect(state().textScale.scale, isNot(initial));
  });
  testWidgets('about preserves version and five tap developer entry', (
    tester,
  ) async {
    final container = await _mount(tester, const AboutView(renewal: true));
    expect(find.textContaining('Mihomo v1.2.3'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);
    final subscription = container.listen(appSettingProvider, (_, _) {});
    addTearDown(subscription.close);
    for (int i = 0; i < 4; i++) {
      await tester.tap(find.text('1.0.0'));
    }
    expect(container.read(appSettingProvider).developerMode, isFalse);
    await tester.tap(find.text('1.0.0'));
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).developerMode, isTrue);
    await tester.pump(const Duration(seconds: 5));
  });
  testWidgets('unbound backup groups local actions and restore options', (
    tester,
  ) async {
    await _mount(tester, const BackupAndRestore(renewal: true));
    expect(find.text('未绑定'), findsOneWidget);
    final l = AppLocalizations.current;
    expect(find.text(l.bind), findsOneWidget);
    expect(find.text(l.remoteBackupDesc), findsNothing);
    expect(find.text(l.localBackupDesc), findsOneWidget);
    expect(find.text(l.restoreFromFileDesc), findsOneWidget);
    expect(find.text(l.restoreStrategy), findsNothing);
    expect(find.text('恢复出厂设置'), findsOneWidget);
    expect(find.byType(ToolDetailGroup), findsNWidgets(3));
    final options = find.byType(ToolDetailGroup).last;
    expect(
      find.descendant(of: options, matching: find.text(l.factoryReset)),
      findsOneWidget,
    );
  });
  testWidgets('legacy backup also chooses the strategy only at restore', (
    tester,
  ) async {
    await _mount(tester, const BackupAndRestore(renewal: false));
    final l = AppLocalizations.current;
    expect(find.text(l.restoreFromFileDesc), findsOneWidget);
    expect(find.text(l.factoryReset), findsOneWidget);
    expect(find.text(l.restoreStrategy), findsNothing);
  });
  testWidgets(
    'bound WebDAV shows the account without exposing credentials or rename',
    (tester) async {
      await _mount(
        tester,
        BackupAndRestore(renewal: true, connectionCheck: () async => true),
        bound: true,
      );
      expect(find.text('private-account'), findsOneWidget);
      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('连接正常'), findsOneWidget);
      expect(
        find.text(AppLocalizations.current.remoteBackupDesc),
        findsOneWidget,
      );
      expect(find.text('SlClash.zip'), findsNothing);
      expect(find.textContaining('private-folder'), findsNothing);
      expect(find.textContaining('sample.invalid'), findsNothing);
      expect(find.textContaining('fixture'), findsNothing);
    },
  );
  testWidgets('connection status belongs to the latest account, not the file', (
    tester,
  ) async {
    final checks = <Completer<bool>>[];
    final container = await _mount(
      tester,
      BackupAndRestore(
        renewal: true,
        connectionCheck: () {
          final pending = Completer<bool>();
          checks.add(pending);
          return pending.future;
        },
      ),
      bound: true,
    );
    final settings = container.read(davSettingProvider.notifier);
    final original = container.read(davSettingProvider)!;
    expect(find.text('检查中'), findsOneWidget);
    checks.single.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('连接正常'), findsOneWidget);
    settings.value = original.copyWith(user: 'second@example.invalid');
    await tester.pumpAndSettle();
    expect(find.text('检查中'), findsOneWidget);
    expect(find.text('second@example.invalid'), findsOneWidget);
    expect(find.text('连接正常'), findsNothing);
    settings.value = original.copyWith(user: 'third');
    await tester.pumpAndSettle();
    checks.last.complete(false);
    await tester.pumpAndSettle();
    checks[1].complete(true);
    await tester.pumpAndSettle();
    expect(find.text('无法连接'), findsOneWidget);
    settings.value = original.copyWith(
      user: 'third',
      fileName: r'C:\private-folder\local.zip',
    );
    await tester.pumpAndSettle();
    expect(find.text('local.zip'), findsNothing);
    expect(find.textContaining('private-folder'), findsNothing);
    expect(checks, hasLength(3));
  });
  testWidgets('developer switch and conditional crash action remain separate', (
    tester,
  ) async {
    final pre = globalState.isPre;
    addTearDown(() => globalState.isPre = pre);
    globalState.isPre = true;
    final container = await _mount(tester, const DeveloperView(renewal: true));
    expect(find.text('崩溃测试'), findsOneWidget);
    expect(find.text('清除数据'), findsOneWidget);
    expect(find.text('修剪缓存'), findsOneWidget);
    globalState.isPre = false;
    await tester.tapAt(tester.getCenter(find.byType(SurgeSwitch)));
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).developerMode, isTrue);
    expect(find.text('崩溃测试'), findsNothing);
  });
  for (final page in const [
    ThemeView(renewal: true),
    DeveloperView(renewal: true),
    BackupAndRestore(renewal: true),
    AboutView(renewal: true),
  ]) {
    testWidgets('narrow English layout at double size on ${page.runtimeType}', (
      tester,
    ) async {
      await _mount(tester, page, large: true);
      await tester.drag(find.byType(ToolDetailList), const Offset(0, -630));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
