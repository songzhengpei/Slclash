import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ExitRecorder extends SystemAction {
  int exits = 0;

  @override
  Future<void> handleExit([bool needSave = false]) async {
    exits++;
  }
}

void main() {
  testWidgets('only explicit agreement records disclaimer acceptance', (
    tester,
  ) async {
    const size = Size(384, 760);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final system = _ExitRecorder();
    final container = ProviderContainer(
      overrides: [
        viewSizeProvider.overrideWithBuild((_, _) => size),
        systemActionProvider.overrideWith(() => system),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(appSettingProvider, (_, _) {});
    container.listen(systemActionProvider, (_, _) {});
    bool accepted() => container.read(appSettingProvider).disclaimerAccepted;
    const spec = StaticThemeSpec.grayBlackLight;
    final text = buildSlclashTextTheme();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: globalState.navigatorKey,
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: ThemeData(
            colorScheme: spec.colorScheme,
            textTheme: text,
            extensions: [
              SurgeTypography.fromTextTheme(text),
              SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
            ],
          ),
          home: const Scaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strings = AppLocalizations.current;
    for (final choice in [strings.exit, null, strings.agree]) {
      final handled = globalState.handleDisclaimer();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.text(strings.disclaimer), findsOneWidget);
      expect(
        find.text(strings.disclaimerDesc, findRichText: true),
        findsWidgets,
      );
      expect(accepted(), isFalse);
      if (choice == null) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.text(choice));
      }
      await tester.pumpAndSettle();
      expect(await handled, choice == strings.agree);
      expect(accepted(), choice == strings.agree);
    }
    expect(system.exits, 2);
    expect(await globalState.handleDisclaimer(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text(strings.disclaimer), findsNothing);
    for (final wide in [true, false]) {
      final result = globalState.showCommonDialog<bool>(
        child: MessageDialog(
          wide: wide,
          title: strings.disclaimer,
          message: TextSpan(text: strings.disclaimerDesc),
          cancel: strings.exit,
          confirm: strings.agree,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(SelectableText)).width,
        wide ? 284 : 272,
      );
      final actions = find.byType(FilledButton);
      expect(tester.getSize(actions.first), tester.getSize(actions.last));
      await tester.tap(find.text(strings.agree));
      await tester.pumpAndSettle();
      expect(await result, isTrue);
    }
  });
}
