import 'dart:io';

import 'package:build_tool/src/error.dart';
import 'package:build_tool/src/mihomo_patcher.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('overlapping patches can be replayed without accepting drift', () {
    final root = Directory.systemTemp.createTempSync('patch-series-');
    addTearDown(() => root.deleteSync(recursive: true));
    final core = Directory(p.join(root.path, 'core', 'Clash.Meta'))
      ..createSync(recursive: true);
    final patches = Directory(p.join(root.path, 'core', 'patches', 'mihomo'))
      ..createSync(recursive: true);
    final patcher = MihomoPatcher(rootDir: root.path);
    final source =
        Directory(p.normalize(p.absolute('../../../../core/patches/mihomo')));
    for (final path
        in source.listSync().where((file) => file.path.endsWith('.patch'))) {
      final name = p.basename(path.path);
      final (file, from, to) = switch (name) {
        'dns-network-handover.patch' => ('resolver', 'original', 'middle'),
        'atomic-resolver.patch' => ('resolver', 'middle', 'complete'),
        _ => (name, 'original', 'applied'),
      };
      if (from == 'original')
        File(p.join(core.path, file)).writeAsStringSync('original\n');
      File(p.join(patches.path, name)).writeAsStringSync(
          'diff --git a/$file b/$file\n--- a/$file\n+++ b/$file\n@@ -1 +1 @@\n-$from\n+$to\n');
    }
    final resolver = File(p.join(core.path, 'resolver'));
    patcher.apply();
    expect(resolver.readAsStringSync(), 'complete\n');
    patcher.apply();
    expect(resolver.readAsStringSync(), 'complete\n');
    resolver.writeAsStringSync('unrelated\n');
    expect(patcher.apply, throwsA(isA<BuildException>()));
    expect(resolver.readAsStringSync(), 'unrelated\n');
  });
}
