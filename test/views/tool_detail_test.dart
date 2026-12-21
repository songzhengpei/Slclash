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
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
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

    Finder apply() => find.widgetWithText(FilledButton, '更换图标');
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
        expect(tester.getSize(original), const Size.square(54));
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
        find.text('App icon'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.text('App icon'));
      await tester.binding.setSurfaceSize(const Size(320, 500));
      await tester.pumpAndSettle();
      await tap(tester, option('10c'));
      checkSelection(tester, '10c');
      expect(
        find.widgetWithText(FilledButton, 'Change icon').hitTestable(),
        findsOneWidget,
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Change icon'));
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
  testWidgets('mode, conditional presets and text scale remain live', (
    tester,
  ) async {
    final container = await _mount(tester, const ThemeView(renewal: true));
    final l = AppLocalizations.current;
    ThemeProps state() => container.read(themeSettingProvider);
    await tester.tap(find.text(l.dark));
    await tester.pumpAndSettle();
    expect(state().themeMode, ThemeMode.dark);
    if (state().dynamicColor) {
      await tester.tap(find.text(l.dynamicColor));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('灰黑'));
    await tester.pumpAndSettle();
    expect(find.text('使用下方配色'), findsOneWidget);
    await tester.tap(find.text(l.dynamicColor));
    await tester.pumpAndSettle();
    expect(find.text('原色'), findsOneWidget);
    expect(find.text('灰黑'), findsNothing);
    if (!state().textScale.enable) {
      await tester.tap(find.text('文字大小'));
      await tester.pumpAndSettle();
    }
    final slider = find.byType(Slider);
    expect(tester.getSize(slider).height, greaterThanOrEqualTo(44));
    final initial = state().textScale.scale;
    await tester.tapAt(tester.getTopLeft(slider) + const Offset(28, 24));
    await tester.pumpAndSettle();
    expect(state().textScale.scale, isNot(initial));
    final stored = state().textScale.scale;
    await tester.tap(find.text('文字大小'));
    await tester.pumpAndSettle();
    expect(state().textScale.enable, isFalse);
    expect(state().textScale.scale, stored);
    expect(find.text('系统默认'), findsOneWidget);
    expect(find.text('${(stored * 100).round()}%'), findsNothing);
  });
  testWidgets('about preserves version and five tap developer entry', (
    tester,
  ) async {
    final container = await _mount(tester, const AboutView(renewal: true));
    expect(find.textContaining('Mihomo v1.2.3'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);
    expect(find.text('上游项目'), findsOneWidget);
    expect(find.text('应用项目'), findsOneWidget);
    expect(find.text('代理内核'), findsOneWidget);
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
  for (final large in [false, true]) {
    testWidgets(
      'developer actions require distinct consent and support back, large=$large',
      (tester) async {
        final previous = globalState.isPre;
        addTearDown(() => globalState.isPre = previous);
        globalState.isPre = true;
        final container = await _mount(
          tester,
          const DeveloperView(renewal: true),
          large: large,
        );
        final before = container.read(appSettingProvider);
        final labels = AppLocalizations.current;
        final crash = large ? 'Simulate a core crash' : '模拟内核崩溃';
        final actions = {
          crash: large ? 'forcibly stops the proxy core' : '强制停止代理内核',
          large ? 'Clear local data' : '清除本机数据': large
              ? 'WebDAV credentials'
              : 'WebDAV 凭据',
        };
        for (final entry in actions.entries) {
          final trigger = find.text(entry.key);
          await tester.scrollUntilVisible(
            trigger,
            160,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(trigger);
          await tester.pumpAndSettle();
          expect(
            find.textContaining(entry.value, findRichText: true),
            findsWidgets,
          );
          for (final other in actions.values.where(
            (value) => value != entry.value,
          )) {
            expect(
              find.textContaining(other, findRichText: true),
              findsNothing,
            );
          }
          if (entry.key == crash) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.ensureVisible(find.text(labels.cancel));
            await tester.tap(find.text(labels.cancel));
          }
          await tester.pumpAndSettle();
          expect(
            find.textContaining(entry.value, findRichText: true),
            findsNothing,
          );
          expect(find.byType(DeveloperView), findsOneWidget);
          expect(container.read(appSettingProvider), before);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
  for (final large in [false, true]) {
    testWidgets(
      'external project link can be cancelled or dismissed, large=$large',
      (tester) async {
        await _mount(tester, const AboutView(renewal: true), large: large);
        final labels = AppLocalizations.current;
        const url = 'https://github.com/MetaCubeX/mihomo/tree/v1.19.34';
        for (final back in [false, true]) {
          final attempt = globalState.openUrl(url);
          await tester.pumpAndSettle();
          expect(find.text(url), findsOneWidget);
          expect(find.text(labels.externalLink), findsWidgets);
          if (back) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.ensureVisible(find.text(labels.cancel));
            await tester.tap(find.text(labels.cancel));
          }
          await tester.pumpAndSettle();
          await attempt;
          expect(find.text(url), findsNothing);
          expect(find.byType(AboutView), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
  testWidgets('factory reset cancellation preserves local settings', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      const BackupAndRestore(renewal: true),
    );
    final before = container.read(appSettingProvider);
    await tester.ensureVisible(find.text('清除本机数据'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除本机数据'));
    await tester.pumpAndSettle();
    expect(find.textContaining('WebDAV 凭据', findRichText: true), findsWidgets);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider), before);
    expect(find.byType(BackupAndRestore), findsOneWidget);
  });
  testWidgets('unbound backup groups local actions and restore options', (
    tester,
  ) async {
    await _mount(tester, const BackupAndRestore(renewal: true));
    expect(find.text('尚未设置'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.textContaining('备份到 WebDAV'), findsNothing);
    expect(find.text('保存订阅和节点，不含应用设置和本机修改'), findsOneWidget);
    expect(find.text('从文件恢复'), findsOneWidget);
    expect(find.text('备份到文件'), findsOneWidget);
    expect(find.text('恢复出厂设置'), findsNothing);
    expect(find.text('恢复方式'), findsOneWidget);
    expect(find.text('清除本机数据'), findsOneWidget);
    expect(find.byType(ToolDetailGroup), findsNWidgets(3));
    final options = find.byType(ToolDetailGroup).last;
    expect(
      find.descendant(of: options, matching: find.text('清除本机数据')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: options, matching: find.text('恢复方式')),
      findsOneWidget,
    );
  });
  testWidgets('bound WebDAV masks identity and shows only the basename', (
    tester,
  ) async {
    await _mount(
      tester,
      BackupAndRestore(renewal: true, connectionCheck: () async => true),
      bound: true,
    );
    expect(find.text('pr•••nt'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('连接正常'), findsOneWidget);
    expect(find.text('上传订阅和节点，不含应用设置和本机修改'), findsOneWidget);
    expect(find.text('SlClash.zip'), findsOneWidget);
    expect(find.textContaining('private-'), findsNothing);
    expect(find.textContaining('sample.invalid'), findsNothing);
    expect(find.textContaining('fixture'), findsNothing);
  });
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
    expect(find.text('se•••nd'), findsOneWidget);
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
    expect(find.text('local.zip'), findsOneWidget);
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
    expect(find.text('模拟内核崩溃'), findsOneWidget);
    expect(find.text('清除本机数据'), findsOneWidget);
    expect(find.text('清理订阅和脚本残留文件'), findsOneWidget);
    globalState.isPre = false;
    await tester.tapAt(tester.getCenter(find.byType(SurgeSwitch)));
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).developerMode, isTrue);
    expect(find.text('模拟内核崩溃'), findsNothing);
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
