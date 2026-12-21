import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/groups.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tools_settings_test.dart' show mountTools;

const _original = ProxyGroup(
  profileId: 7,
  id: 11,
  type: GroupType.Selector,
  name: '原组名',
  proxies: ['DIRECT'],
);

class _Groups extends ProxyGroups {
  final writes = <Completer<bool>>[];
  final originals = <ProxyGroup?>[];
  final drafts = <ProxyGroup>[];

  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value([_original]);

  @override
  Future<bool> del(ProxyGroup original) {
    originals.add(original);
    writes.add(Completer<bool>());
    return writes.last.future;
  }

  @override
  Future<bool> put(ProxyGroup draft, {required ProxyGroup? original}) {
    originals.add(original);
    drafts.add(draft);
    writes.add(Completer<bool>());
    return writes.last.future;
  }
}

void main() {
  for (final deleting in [false, true]) {
    final operation = deleting ? 'delete' : 'save';
    testWidgets(
      'group $operation waits for commit, keeps failed draft and retries',
      (tester) async {
        final groups = _Groups();
        final local = ProviderContainer(
          overrides: [
            proxyGroupsProvider(7).overrideWith(() => groups),
            profileCustomRulesProvider(
              7,
            ).overrideWithBuild((_, _) => Stream.value([])),
            proxyGroupProvider.overrideWithBuild((_, _) => _original),
            clashConfigProvider(
              7,
            ).overrideWith((_) async => const ClashConfig()),
          ],
        );
        addTearDown(local.dispose);
        late String confirm;
        await mountTools(
          tester,
          page: Builder(
            builder: (context) {
              globalState.measure = Measure.of(context, 1);
              confirm = context.appLocalizations.confirm;
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => UncontrolledProviderScope(
                        container: local,
                        child: Consumer(
                          builder: (context, ref, _) {
                            ref.watch(proxyGroupsProvider(7));
                            ref.watch(profileCustomRulesProvider(7));
                            ref.watch(clashConfigProvider(7));
                            ref.watch(customOverwriteDateProvider(7));
                            return const SheetProvider(
                              type: SheetType.bottomSheet,
                              child: ProfileIdProvider(
                                profileId: 7,
                                child: AddOrEditProxyGroupNestedSheet(
                                  renewal: true,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              );
            },
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final editor = find.byType(AddOrEditProxyGroupNestedSheet);
        final name = find.byType(EditableText).first;
        await tester.enterText(name, '新的组名');
        await tester.pumpAndSettle();
        final save = find.byTooltip(confirm);
        Future<void> submit() async {
          if (deleting) {
            final delete = find.text('删除');
            await tester.scrollUntilVisible(
              delete,
              250,
              scrollable: find
                  .descendant(of: editor, matching: find.byType(Scrollable))
                  .first,
            );
            await tester.tap(delete);
            await tester.pumpAndSettle();
            await tester.tap(
              find.text(confirm).evaluate().isNotEmpty
                  ? find.text(confirm).last
                  : delete.last,
            );
          } else {
            await tester.tap(save);
            await tester.tap(save);
          }
          await tester.pumpAndSettle();
        }

        await submit();
        expect(groups.writes, hasLength(1));
        expect(groups.originals.single, _original);
        if (!deleting) expect(groups.drafts.single.name, '新的组名');
        expect(editor, findsOneWidget);
        groups.writes.single.completeError(StateError('PRIVATE_FAILURE'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('PRIVATE_FAILURE', findRichText: true),
          findsNothing,
        );
        expect(
          find.textContaining(deleting ? '删除失败' : '保存失败', findRichText: true),
          findsWidgets,
        );
        await tester.tap(find.text(confirm).last);
        await tester.pumpAndSettle();
        expect(editor, findsOneWidget);
        expect(local.read(proxyGroupProvider).name, '新的组名');
        await submit();
        expect(groups.writes, hasLength(2));
        groups.writes.last.complete(true);
        await tester.pumpAndSettle();
        expect(editor, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
