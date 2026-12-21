import 'dart:async';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/preview.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:fl_clash/widgets/null_status.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

const _yaml = 'items:\n  - name: sample\n  - name: sample2';
const _profile = Profile(
  id: 15,
  label: 'Example profile with a very long title for narrow screens',
  autoUpdateDuration: Duration.zero,
);

Widget _host(Widget child, {bool dark = false}) {
  final text = buildSlclashTextTheme();
  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  return UncontrolledProviderScope(
    container: globalState.container,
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
      home: SheetProvider(type: SheetType.page, child: child),
    ),
  );
}

Widget _preview(
  Future<String> Function(int) generate, {
  bool dark = false,
  Future<bool> Function()? ready,
}) => _host(
  PreviewProfileView(
    profile: _profile,
    previewStyle: true,
    ensureCoreReady: ready ?? () async => true,
    generateYaml: generate,
  ),
  dark: dark,
);

void main() {
  setUp(() {
    globalState.container = ProviderContainer();
    addTearDown(globalState.container.dispose);
  });

  testWidgets(
    'same ID different source drops late YAML and retains unknown fields',
    (tester) async {
      final pending = Completer<String>();
      await tester.pumpWidget(_preview((_) => pending.future));
      await tester.pump();
      const replacement = 'x-unknown:\n  value: true';
      await tester.pumpWidget(
        _host(
          PreviewProfileView(
            profile: _profile.copyWith(url: 'https://example.org/changed'),
            previewStyle: true,
            ensureCoreReady: () async => true,
            generateYaml: (_) async => replacement,
          ),
        ),
      );
      await tester.pumpAndSettle();
      pending.complete('old: true');
      await tester.pumpAndSettle();
      final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
      expect(editor.controller!.text, replacement);
      expect(editor.readOnly, isTrue);
    },
  );

  for (final dark in [true, false]) {
    testWidgets(
      'read-only YAML preserves indentation and search space, dark=$dark',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 560));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_preview((_) async => _yaml, dark: dark));
        await tester.pumpAndSettle();
        final code = find.byType(CodeEditor);
        final editor = tester.widget<CodeEditor>(code);
        expect(editor.readOnly, true);
        expect(editor.controller!.text, _yaml);
        expect(find.text('YAML · Read only'), findsOneWidget);
        expect(find.byType(DefaultCodeLineNumber), findsOneWidget);
        expect(find.byType(DefaultCodeChunkIndicator), findsOneWidget);
        expect(find.byIcon(SurgeIcons.undo), findsNothing);
        expect(find.byIcon(SurgeIcons.redo), findsNothing);
        expect(find.byIcon(SurgeIcons.save), findsNothing);
        final search = find.byIcon(SurgeIcons.search);
        expect(
          tester.getSize(
            find.ancestor(of: search, matching: find.byType(ManagementButton)),
          ),
          const Size.square(48),
        );
        final top = tester.getTopLeft(code).dy;
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(code).dy, greaterThanOrEqualTo(top + 48));
        expect(
          tester.getBottomLeft(find.text('Aa')).dy,
          lessThan(tester.getTopLeft(code).dy),
        );
        await tester.enterText(find.byType(TextField), 'sample');
        // re_editor matches on a worker isolate outside the widget test clock.
        for (
          var i = 0;
          i < 300 && editor.findController!.value!.searching;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.text('1/2'), findsOneWidget);
        await tester.tap(find.byIcon(SurgeIcons.arrowDown));
        await tester.pumpAndSettle();
        expect(find.text('2/2'), findsOneWidget);
        await tester.tap(find.byIcon(SurgeIcons.arrowUp));
        await tester.pumpAndSettle();
        expect(find.text('1/2'), findsOneWidget);
        await tester.tap(find.byIcon(SurgeIcons.close));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(tester.getTopLeft(code).dy, top);
        expect(editor.controller!.text, _yaml);
      },
    );
  }

  testWidgets(
    'renewed preview shows one loading symbol and retries only on tap',
    (tester) async {
      var calls = 0;
      Future<void> show(String? content, {bool loading = false}) async {
        await tester.pumpWidget(
          _host(
            EditorPage(
              title: 'Example',
              profilePreview: true,
              previewStatusRenewal: true,
              content: content,
              onPreviewRetry: loading ? null : () => calls++,
            ),
          ),
        );
      }

      await show(null, loading: true);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(EmptyStatusAction), findsNothing);
      for (final content in <String?>[null, '']) {
        await show(content);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        final state = tester.widget<NullStatus>(find.byType(NullStatus));
        expect(
          state.emptyIcon,
          content == null ? SurgeIcons.errorOutline : SurgeIcons.profileFile,
        );
        expect(find.byType(EmptyStatusAction), findsOneWidget);
        await tester.tap(find.text('Retry'));
      }
      expect(calls, 2);
    },
  );

  testWidgets(
    'classic preview uses the same private generation and retry path',
    (tester) async {
      var requests = 0;
      await tester.pumpWidget(
        _host(
          PreviewProfileView(
            profile: _profile,
            previewStyle: false,
            ensureCoreReady: () async => true,
            generateYaml: (_) async {
              if (++requests == 1) throw StateError('PRIVATE_URL');
              return _yaml;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('PRIVATE_URL'), findsNothing);
      expect(find.text('Preview unavailable'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
      expect(editor.controller!.text, _yaml);
      expect(editor.readOnly, isTrue);
    },
  );

  testWidgets('failure stays private, empty YAML and retry are distinct', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _preview((_) async {
        calls++;
        if (calls == 1) throw StateError('private-data');
        return calls == 2 ? '   ' : _yaml;
      }),
    );
    expect(find.text('Generating preview'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.textContaining('private-data'), findsNothing);
    expect(find.text('Preview unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Empty configuration'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text,
      _yaml,
    );
  });

  testWidgets('retry confirms core readiness before requesting YAML', (
    tester,
  ) async {
    var attempts = 0;
    var reads = 0;
    await tester.pumpWidget(
      _preview((_) async {
        reads++;
        return _yaml;
      }, ready: () async => ++attempts == 2),
    );
    await tester.pumpAndSettle();
    expect(reads, 0);
    expect(find.text('Preview unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(reads, 1);
    expect(find.byType(CodeEditor), findsOneWidget);
  });

  testWidgets('leaving during core connection skips YAML generation', (
    tester,
  ) async {
    final pending = Completer<bool>();
    var reads = 0;
    await tester.pumpWidget(
      _preview((_) async {
        reads++;
        return _yaml;
      }, ready: () => pending.future),
    );
    await tester.pumpWidget(const SizedBox());
    pending.complete(true);
    await tester.pump();
    expect(reads, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discard generation after leaving preview', (tester) async {
    final pending = Completer<String>();
    await tester.pumpWidget(_preview((_) => pending.future));
    await tester.pumpWidget(const SizedBox());
    pending.complete(_yaml);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('editable editor keeps the save and title controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        EditorPage(
          title: 'Edit',
          titleEditable: true,
          content: _yaml,
          onSave: (_, _, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<CodeEditor>(find.byType(CodeEditor)).readOnly, false);
    expect(find.byIcon(SurgeIcons.save), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byIcon(SurgeIcons.search), findsNothing);
  });
}
