import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/config/yaml_studio_page.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import 'config_page_harness.dart';

const _scope = '9:owner';
const _source = '# original\nipv6: false\nrules: []\n';
const _profile = Profile(id: 9, label: '日常线路', autoUpdateDuration: Duration.zero);

class StudioDocuments implements YamlDocuments {
  StudioDocuments({this.original = _source});
  final String original;
  String? owner = _scope;
  String? validated;
  bool reject = false;
  int compositions = 0;

  @override
  Future<String?> scopeFor(int id) async => owner;

  @override
  Future<String> createScope(int id) async => owner = _scope;

  @override
  Future<String> source(int id, String? scope) async => original;

  @override
  Future<EffectiveConfig> compose(int id, ConfigOverrides overrides) async {
    compositions++;
    return synthesizeEffectiveConfig(
      source: parseMihomoSourceConfig(original),
      overrides: overrides,
      scopeKey: owner,
    );
  }

  @override
  Future<bool> validate(String yaml) async {
    validated = yaml;
    if (reject) throw const FormatException('token=private');
    return true;
  }
}

Future<ProviderContainer> mountStudio(
  WidgetTester tester, {
  double width = 384,
  double scale = 1,
  ConfigOverrides edits = const ConfigOverrides.empty(),
  StudioDocuments? documents,
  bool dark = false,
}) async {
  final docs = documents ?? StudioDocuments();
  return mountConfigPage(
    tester,
    YamlStudioPage(profile: _profile, scope: docs.owner),
    width: width,
    scale: scale,
    edits: edits,
    documents: docs,
    dark: dark,
  );
}

Future<void> pressStudio(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  if (target.hitTestable().evaluate().isEmpty) await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(find.byType(SnackBar), findsNothing);
}

Future<void> saveStudio(WidgetTester tester, String draft) async {
  tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text = draft;
  await tester.pumpAndSettle();
  await pressStudio(tester, '保存');
}
