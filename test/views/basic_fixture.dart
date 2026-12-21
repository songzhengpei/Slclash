import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/basic_review.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// No database, real service or preference writes. Widget tests still exercise
/// RuntimeDraft and its actual proposed store before simulated confirmation.
List<Override> basicFixture({
  bool sourceDns = false,
  bool template = false,
  bool accept = true,
  bool simulateReview = true,
  Document base = const {},
}) => [
  basicPreviewProvider.overrideWith((ref) async {
    final scope = ref.watch(activeScopeProvider);
    if (scope == null) return null;
    final store = ref.watch(runtimeOverridesProvider);
    final doc = RuntimeDocument(
      RuntimeInput(
        null,
        store,
        scope,
        template: useDnsTemplate(store, scope, template),
      ),
      base,
      {},
      {},
      sourceDns,
      !base.containsKey('mixed-port'),
    );
    return RuntimeDocument(
      doc.input,
      base,
      doc.resolve(store),
      {},
      sourceDns,
      doc.automaticPort,
    );
  }),
  if (simulateReview)
    reviewBasicProvider.overrideWithValue((ref, draft) async {
      if (accept) {
        ref.read(runtimeOverridesProvider.notifier).value = draft.proposed;
      }
      return accept;
    }),
];
