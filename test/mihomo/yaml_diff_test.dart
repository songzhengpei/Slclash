import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LCS retains both source coordinates for duplicates and replacements', () {
    final diff = diffYaml('a\nb\nc\nb\n', 'a\nx\nb\nb\nz');
    expect((diff.added, diff.removed), (2, 1));
    expect(diff.lines.map((r) => (r.sign, r.before, r.after)), [
      (' ', 1, 1),
      ('+', null, 2),
      (' ', 2, 3),
      ('-', 3, null),
      (' ', 4, 4),
      ('+', null, 5),
    ]);
    expect(diffYaml('', 'a').added, 1);
    expect(diffYaml('a', '').removed, 1);
    expect(diffYaml('a', 'b').lines.map((line) => line.sign), ['-', '+']);
  });

  test('context keeps three lines on each side, merges close edits and counts gaps', () {
    final a = List.generate(32, (i) => 'row $i');
    final b = [...a]
      ..[5] = 'first'
      ..[16] = 'second'
      ..[19] = 'third';
    final diff = diffYaml(a.join('\n'), b.join('\n'));
    final rows = diff.onlyChanges;
    expect(rows.where((r) => r.hidden > 0).map((r) => r.hidden), [2, 4, 9]);
    expect(rows[1].before, 3);
    expect(rows[rows.length - 2].after, 23);
    expect(rows.where((r) => r.sign == '+').map((r) => r.text), ['first', 'second', 'third']);
    expect(rows.where((r) => r.before == 18), hasLength(1));
  });

  test('identical lines including CRLF have no changed hunks', () {
    final diff = diffYaml('a\r\nb\r\n', 'a\nb');
    expect(diff.lines, hasLength(2));
    expect(diff.onlyChanges, isEmpty);
    expect(diffYaml('', '').lines, isEmpty);
  });

  test('large fallback is bounded and reconstructs both sides losslessly', () {
    final rows = List.generate(18000, (i) => '  - rule: ${i % 111}');
    final a = ['start', ...rows, 'end'];
    final b = ['new', ...rows, 'final'];
    final diff = diffYaml(a.join('\n'), b.join('\n'));
    expect((diff.added, diff.removed), (2, 2));
    expect(diff.lines.where((l) => l.before != null).map((l) => l.text), a);
    expect(diff.lines.where((l) => l.after != null).map((l) => l.text), b);
    expect(diff.onlyChanges.singleWhere((l) => l.hidden > 0).hidden, 17994);
  });
}
