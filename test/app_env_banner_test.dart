import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Beta hides the corner banner without disabling pre-release features',
    (tester) async {
      const beta = String.fromEnvironment('APP_ENV') == 'beta';
      final previous = globalState.isPre;
      addTearDown(() => globalState.isPre = previous);
      globalState.isPre = true;
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: AppEnvManager(child: Text('SlClash')),
        ),
      );
      expect(find.text('SlClash'), findsOneWidget);
      expect(find.byType(Banner), beta ? findsNothing : findsOneWidget);
      expect(globalState.isPre, isTrue);
    },
  );
}
