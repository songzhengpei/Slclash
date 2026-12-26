import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/profile_order.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/rules.dart';
import 'package:fl_clash/views/profiles/profile_form.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ThemeData _testTheme() {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  return ThemeData(
    colorScheme: spec.colorScheme,
    textTheme: text,
    extensions: [
      SurgeTypography.fromTextTheme(text),
      SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
    ],
  );
}

Future<ProviderContainer> _mountApp(
  WidgetTester tester,
  Widget child, {
  List<dynamic> overrides = const [],
  Locale locale = const Locale('zh', 'CN'),
}) async {
  const size = Size(384, 803);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      ...overrides.cast(),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: locale,
        theme: _testTheme(),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) {
            globalState.measure = Measure.of(context, 1);
            return child;
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  group('Batch 1 baseline: subscription links, rules, ordering, auto-refresh', () {
    test('SubscriptionLink.parse handles http(s), install-config and rejects malformed inputs', () {
      const signed = 'https://sub.example.com/api/v1?token=a+b%2Fc&sig=1';
      final direct = SubscriptionLink.parse('  $signed\n');
      expect(direct?.url, signed);
      expect(direct?.name, isNull);

      for (final scheme in ['clash', 'clashmeta', 'flclash']) {
        final wrapped = SubscriptionLink.parse(
          '$scheme://install-config?url=${Uri.encodeComponent(signed)}&name=%20MySub%0A%00',
        );
        expect(wrapped?.url, signed);
        expect(wrapped?.name, 'MySub');
      }

      expect(SubscriptionLink.parse(''), isNull);
      expect(SubscriptionLink.parse('   '), isNull);
      expect(SubscriptionLink.parse('ftp://example.com/config.yaml'), isNull);
      expect(SubscriptionLink.parse('slclash://install-config?url=https%3A%2F%2Fa.test%2Fs'), isNull);
      expect(SubscriptionLink.parse('clash://other?url=https%3A%2F%2Fa.test%2Fs'), isNull);
      expect(SubscriptionLink.parse('clash://install-config?url=https://a.test/1&url=https://a.test/2'), isNull);
      expect(SubscriptionLink.parse('https://example.com:0/sub'), isNull);
      expect(SubscriptionLink.parse('https://example.com/has space'), isNull);
    });

    test('Rule.parse and rawValue round-trip standard, MATCH, RULE-SET, SUB-RULE and RAW rules', () {
      final domain = Rule.parse('DOMAIN-SUFFIX,google.com,Proxy', id: 1);
      expect(domain.ruleAction, RuleAction.DOMAIN_SUFFIX);
      expect(domain.content, 'google.com');
      expect(domain.ruleTarget, 'Proxy');
      expect(domain.rawValue, 'DOMAIN-SUFFIX,google.com,Proxy');

      final cidr = Rule.parse('IP-CIDR,1.1.1.1/32,DIRECT,src,no-resolve', id: 2);
      expect(cidr.src, isTrue);
      expect(cidr.noResolve, isTrue);
      expect(cidr.rawValue, 'IP-CIDR,1.1.1.1/32,DIRECT,src,no-resolve');

      final match = Rule.parse('MATCH,Proxy', id: 3);
      expect(match.ruleAction, RuleAction.MATCH);
      expect(match.content, isNull);
      expect(match.ruleTarget, 'Proxy');
      expect(match.rawValue, 'MATCH,Proxy');

      final ruleSet = Rule.parse('RULE-SET,lan,DIRECT', id: 4);
      expect(ruleSet.ruleProvider, 'lan');
      expect(ruleSet.rawValue, 'RULE-SET,lan,DIRECT');

      final subRule = Rule.parse('SUB-RULE,(NETWORK,tcp),my-sub', id: 5);
      expect(subRule.subRule, 'my-sub');
      expect(subRule.ruleTarget, isNull);
      expect(subRule.rawValue, 'SUB-RULE,(NETWORK,tcp),my-sub');

      final raw = Rule.parse('FUTURE-RULE,a,b,c', id: 6);
      expect(raw.ruleAction, RuleAction.RAW);
      expect(raw.rawValue, 'FUTURE-RULE,a,b,c');
    });

    test('mergeProfileOrder and reorderProfileList preserve concurrent additions and re-index', () {
      const p1 = Profile(id: 1, label: 'A', autoUpdateDuration: defaultUpdateDuration);
      const p2 = Profile(id: 2, label: 'B', autoUpdateDuration: defaultUpdateDuration);
      const p3 = Profile(id: 3, label: 'C', autoUpdateDuration: defaultUpdateDuration);
      final list = <Profile>[p1, p2, p3];
      reorderProfileList(list, 0, 3); // move A to end (legacy index)
      expect(list.map((p) => p.id), [2, 3, 1]);

      const p4 = Profile(id: 4, label: 'New', autoUpdateDuration: defaultUpdateDuration);
      final merged = mergeProfileOrder([p1, p2, p4], [2, 999, 1]);
      expect(merged.map((p) => (p.id, p.order)), [(2, 0), (1, 1), (4, 2)]);
    });

    test('runAutoProfileRefreshLoop skips disabled/file/fresh profiles and isolates errors', () async {
      final now = DateTime.now();
      final refreshed = <int>[];
      final errors = <Object>[];
      final profiles = [
        Profile(
          id: 1,
          url: 'https://a.test/1',
          autoUpdate: false,
          lastUpdateDate: now.subtract(const Duration(days: 5)),
          autoUpdateDuration: const Duration(hours: 1),
        ),
        Profile(
          id: 2,
          url: '',
          autoUpdate: true,
          lastUpdateDate: now.subtract(const Duration(days: 5)),
          autoUpdateDuration: const Duration(hours: 1),
        ),
        Profile(
          id: 3,
          url: 'https://a.test/3',
          autoUpdate: true,
          lastUpdateDate: now.subtract(const Duration(minutes: 10)),
          autoUpdateDuration: const Duration(hours: 1),
        ),
        Profile(
          id: 4,
          url: 'https://a.test/4',
          autoUpdate: true,
          lastUpdateDate: now.subtract(const Duration(hours: 2)),
          autoUpdateDuration: const Duration(hours: 1),
        ),
        Profile(
          id: 5,
          url: 'https://a.test/5',
          autoUpdate: true,
          lastUpdateDate: now.subtract(const Duration(hours: 2)),
          autoUpdateDuration: const Duration(hours: 1),
        ),
      ];

      await runAutoProfileRefreshLoop(
        capturedProfiles: profiles,
        refresh: (profile) async {
          if (profile.id == 4) throw StateError('network fail');
          refreshed.add(profile.id);
        },
        onError: errors.add,
      );

      expect(refreshed, [5]);
      expect(errors, hasLength(1));
    });
  });

  group('Batch 1 discovered issues (reproduction pins — Option A audit only)', () {
    testWidgets('STAB-002a: custom overwrite blocks saving MATCH rule with empty-content error', (tester) async {
      final matchRule = Rule.parse('MATCH,DIRECT', id: 10);
      await _mountApp(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    builder: (_) => const SheetProvider(
                      type: SheetType.bottomSheet,
                      child: ProfileIdProvider(
                        profileId: 7,
                        child: AddOrEditRuleNestedSheet(),
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        overrides: [
          clashConfigProvider(7).overrideWith((_) async => const ClashConfig()),
          proxyGroupsProvider(7).overrideWithBuild((_, _) => Stream.value(const [])),
          ruleProvider.overrideWithBuild((_, _) => matchRule),
        ],
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Confirm icon exists; MATCH hides content field, yet saving fails with contentNotEmpty.
      await tester.tap(find.byWidgetPredicate((w) => w is SlIcon && w.icon == SurgeIcons.confirm));
      await tester.pumpAndSettle();

      expect(find.text('内容不能为空'), findsOneWidget);
      expect(find.byType(AddOrEditRuleNestedSheet), findsOneWidget);
    });

    testWidgets('STAB-002b: custom rule editor throws null-check error when ruleTarget is null', (tester) async {
      const ruleWithoutTarget = Rule(
        id: 11,
        ruleAction: RuleAction.DOMAIN,
        content: 'example.com',
        ruleTarget: null,
      );
      await _mountApp(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    builder: (_) => const SheetProvider(
                      type: SheetType.bottomSheet,
                      child: ProfileIdProvider(
                        profileId: 7,
                        child: AddOrEditRuleNestedSheet(),
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        overrides: [
          clashConfigProvider(7).overrideWith((_) async => const ClashConfig()),
          proxyGroupsProvider(7).overrideWithBuild((_, _) => Stream.value(const [])),
          ruleProvider.overrideWithBuild((_, _) => ruleWithoutTarget),
        ],
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final error = tester.takeException();
      expect(error, isA<TypeError>());
    });

    testWidgets('STAB-003: standard overwrite AddedRuleRow flags custom proxy-group target as invalid', (tester) async {
      final proxyGroupRule = Rule.parse('DOMAIN-SUFFIX,google.com,Proxy', id: 20);
      final directRule = Rule.parse('DOMAIN-SUFFIX,lan.local,DIRECT', id: 21);

      await _mountApp(
        tester,
        Scaffold(
          body: Column(
            children: [
              AddedRuleRow(
                rule: proxyGroupRule,
                index: 0,
                count: 2,
                selected: false,
                editing: false,
                onSelect: () {},
                onEdit: () {},
              ),
              AddedRuleRow(
                rule: directRule,
                index: 1,
                count: 2,
                selected: false,
                editing: false,
                onSelect: () {},
                onEdit: () {},
              ),
            ],
          ),
        ),
      );

      // Exactly 1 red info icon appears — on the valid proxy-group rule ('Proxy').
      final infoButtons = find.byWidgetPredicate(
        (w) => w is SlIcon && w.icon == SurgeIcons.info,
      );
      expect(infoButtons, findsOneWidget);
    });

    test('STAB-006a: profileUpdateDuration accepts 0 and negative minutes causing perpetual refresh', () async {
      final zero = profileUpdateDuration(
        enabled: true,
        minutes: '0',
        fallback: defaultUpdateDuration,
      );
      final negative = profileUpdateDuration(
        enabled: true,
        minutes: '-5',
        fallback: defaultUpdateDuration,
      );
      expect(zero, Duration.zero);
      expect(negative, const Duration(minutes: -5));

      final refreshed = <int>[];
      await runAutoProfileRefreshLoop(
        capturedProfiles: [
          Profile(
            id: 30,
            url: 'https://a.test/zero',
            autoUpdate: true,
            lastUpdateDate: DateTime.now().subtract(const Duration(seconds: 1)),
            autoUpdateDuration: zero,
          ),
          Profile(
            id: 31,
            url: 'https://a.test/neg',
            autoUpdate: true,
            lastUpdateDate: DateTime.now(),
            autoUpdateDuration: negative,
          ),
        ],
        refresh: (p) async => refreshed.add(p.id),
        onError: (_) {},
      );
      expect(refreshed, [30, 31]);
    });

    testWidgets('STAB-006b & STAB-009: ProfileFormFields interval<=0, edit untrimmed URL / whitespace name, and clash:// URL rejection', (tester) async {
      final importFormKey = GlobalKey<FormState>();
      final importLabel = TextEditingController();
      final importUrl = TextEditingController(
        text: 'clash://install-config?url=https%3A%2F%2Fexample.com%2Fsub&name=Test',
      );
      final importMinutes = TextEditingController(text: '0');
      addTearDown(() {
        importLabel.dispose();
        importUrl.dispose();
        importMinutes.dispose();
      });

      await _mountApp(
        tester,
        Scaffold(
          body: Form(
            key: importFormKey,
            child: ProfileFormFields(
              label: importLabel,
              url: importUrl,
              minutes: importMinutes,
              autoUpdate: true,
              onUpdateChanged: (_) {},
              onImport: () {},
            ),
          ),
        ),
      );

      // STAB-009: clash:// link works in SubscriptionLink.parse, but fails URL form validation.
      expect(SubscriptionLink.parse(importUrl.text), isNotNull);
      expect(importFormKey.currentState!.validate(), isFalse);

      // With http URL + leading/trailing spaces + interval='-5', import form validates true.
      importUrl.text = '  https://example.com/sub  ';
      importMinutes.text = '-5';
      await tester.pump();
      expect(importFormKey.currentState!.validate(), isTrue);

      // Edit mode (onImport == null): rejects leading-space URL, accepts whitespace-only name and interval <= 0.
      final editFormKey = GlobalKey<FormState>();
      final editLabel = TextEditingController(text: '   ');
      final editUrl = TextEditingController(text: ' https://example.com/sub');
      final editMinutes = TextEditingController(text: '0');
      addTearDown(() {
        editLabel.dispose();
        editUrl.dispose();
        editMinutes.dispose();
      });

      await _mountApp(
        tester,
        Scaffold(
          body: Form(
            key: editFormKey,
            child: ProfileFormFields(
              label: editLabel,
              url: editUrl,
              minutes: editMinutes,
              autoUpdate: true,
              onUpdateChanged: (_) {},
            ),
          ),
        ),
      );

      // Leading space fails in edit mode even though import mode accepts it.
      expect(editFormKey.currentState!.validate(), isFalse);

      // Trailing space passes isUrl (stays untrimmed!) and whitespace-only name '   ' + '0' minutes pass.
      editUrl.text = 'https://example.com/sub ';
      await tester.pump();
      expect(editFormKey.currentState!.validate(), isTrue);
    });
  });
}
