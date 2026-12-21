import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'runtime_view_test.dart' show exampleRuntime;
import 'tools_settings_test.dart' show mountTools;

void main() {
  for (final (id, response, key, count, explanation)
      in <(String, Map<String, dynamic>, String, int, String?)>[
        (
          'R5 live value without submission',
          {
            'live': {'tcp-concurrent': true},
          },
          'tcp-concurrent',
          1,
          '缺少可比基准',
        ),
        (
          'R6 rule count is evidence about quantity only',
          {
            'live': {'mode': 'rule'},
            'parsedCounts': {'rules': 2},
          },
          'rules',
          1,
          '配置 1 条 · 解析 2 条',
        ),
        (
          'R7 mixed port mismatch',
          {
            'live': {'mixed-port': 7999},
          },
          'mixed-port',
          1,
          null,
        ),
        (
          'R8 matching mixed port',
          {
            'live': {'mixed-port': 7892},
          },
          'mixed-port',
          0,
          null,
        ),
      ]) {
    testWidgets(id, (tester) async {
      await mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(
            exampleRuntime().draft,
            readback: response,
            status: InspectionStatus.received,
          ),
          initialQuery: key,
          initialFilter: RuntimeFilter.differences,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('运行差异 · $count'), findsOneWidget);
      if (explanation != null) {
        expect(find.textContaining(explanation), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
