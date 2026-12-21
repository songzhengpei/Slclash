import 'dart:io';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('summary exports no free-form fields', () {
    final text = logLevelSummary(const [
      Log(dateTime: 'private time', payload: 'https://secret.invalid/'),
      Log(dateTime: 'private time', payload: 'secret user'),
    ]);
    expect(text, 'level,count\ninfo,2');
  });
  test('classification preserves both lists for absent applications', () {
    const initial = AccessControlProps(
      acceptList: ['hidden.allow', 'installed.block'],
      rejectList: ['hidden.block', 'installed.allow'],
    );
    final result = classifyAccessPackages(
      initial,
      {'installed.allow', 'installed.block'},
      {'installed.block'},
    );
    expect(result.acceptList, ['hidden.allow', 'installed.allow']);
    expect(result.rejectList, ['hidden.block', 'installed.block']);
    expect(initial.acceptList, ['hidden.allow', 'installed.block']);
  });

  for (final original in [null, 'old']) {
    test('script metadata failure rolls back an edit to $original', () async {
      final temp = await Directory.systemTemp.createTemp('script-failure-');
      addTearDown(() => temp.delete(recursive: true));
      final target = File('${temp.path}/script.js');
      if (original != null) await target.writeAsString(original);
      await expectLater(
        commitScriptEdit(
          target: target,
          original: original,
          content: 'replacement',
          persist: () async {
            expect(await target.readAsString(), 'replacement');
            throw StateError('fixture failure');
          },
        ),
        throwsStateError,
      );
      expect(await temp.list().length, original == null ? 0 : 1);
      if (original != null) expect(await target.readAsString(), original);
    });
  }

  test('a stale editor cannot replace a newer file', () async {
    final temp = await Directory.systemTemp.createTemp('script-stale-');
    addTearDown(() => temp.delete(recursive: true));
    final target = await File('${temp.path}/script.js').writeAsString('fresh');
    await expectLater(
      commitScriptEdit(
        target: target,
        original: 'old',
        content: 'wrong',
        persist: () async => fail('stale metadata was committed'),
      ),
      throwsStateError,
    );
    expect(await target.readAsString(), 'fresh');
    await commitScriptEdit(
      target: target,
      original: 'fresh',
      content: 'new',
      persist: () async {},
    );
    expect(await target.readAsString(), 'new');
    expect(await temp.list().length, 1);
  });
}
