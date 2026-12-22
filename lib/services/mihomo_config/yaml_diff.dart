import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

enum YamlChange { equal, added, removed, folded }

class YamlLine {
  const YamlLine(this.change, this.text, this.before, this.after, {this.hidden = 0});

  final YamlChange change;
  final String text;
  final int? before, after;
  final int hidden;

  String get sign => switch (change) {
    YamlChange.added => '+',
    YamlChange.removed => '-',
    _ => ' ',
  };
}

class YamlDiff {
  YamlDiff._(this.lines)
    : added = lines.where((line) => line.change == YamlChange.added).length,
      removed = lines.where((line) => line.change == YamlChange.removed).length;

  final List<YamlLine> lines;
  final int added, removed;
  late final onlyChanges = _fold().toList(growable: false);

  Iterable<YamlLine> _fold() sync* {
    if (added + removed == 0) return;
    var i = 0;
    while (i < lines.length) {
      if (lines[i].change != YamlChange.equal) {
        yield lines[i++];
        continue;
      }
      final start = i;
      while (i < lines.length && lines[i].change == YamlChange.equal) {
        i++;
      }
      final left = start == 0 ? start : min(start + 3, i);
      final right = i == lines.length ? i : max(left, i - 3);
      yield* lines.getRange(start, left);
      if (right > left) {
        yield YamlLine(YamlChange.folded, '', null, null, hidden: right - left);
      }
      yield* lines.getRange(right, i);
    }
  }
}

YamlDiff diffYaml(String original, String effective) {
  final a = const LineSplitter().convert(original);
  final b = const LineSplitter().convert(effective);
  final lines = <YamlLine>[];
  var i = 0, j = 0, n = a.length, m = b.length;

  void equal() => lines.add(YamlLine(YamlChange.equal, a[i], ++i, ++j));
  void remove() => lines.add(YamlLine(YamlChange.removed, a[i], ++i, null));
  void add() => lines.add(YamlLine(YamlChange.added, b[j], null, ++j));

  while (i < n && j < m && a[i] == b[j]) {
    equal();
  }
  while (i < n && j < m && a[n - 1] == b[m - 1]) {
    n--;
    m--;
  }

  final width = m - j + 1;
  final cells = (n - i + 1) * width;
  if (i < n && j < m && cells <= 1000000) {
    // Bound the LCS table to 4 MB, independent of subscription size.
    final lengths = Uint32List(cells);
    int at(int x, int y) => (n - x) * width + m - y;
    for (var x = n - 1; x >= i; x--) {
      for (var y = m - 1; y >= j; y--) {
        lengths[at(x, y)] = a[x] == b[y]
            ? 1 + lengths[at(x + 1, y + 1)]
            : max(lengths[at(x + 1, y)], lengths[at(x, y + 1)]);
      }
    }
    while (i < n && j < m) {
      if (a[i] == b[j]) {
        equal();
      } else if (lengths[at(i + 1, j)] >= lengths[at(i, j + 1)]) {
        remove();
      } else {
        add();
      }
    }
  } else if (i < n && j < m) {
    // Linear fallback: choose ordered matches, never discard a changed line.
    final positions = <String, Queue<int>>{};
    for (var k = j; k < m; k++) {
      (positions[b[k]] ??= Queue<int>()).add(k);
    }
    while (i < n && j < m) {
      final matches = positions[a[i]];
      while (matches != null && matches.isNotEmpty && matches.first < j) {
        matches.removeFirst();
      }
      if (matches == null || matches.isEmpty) {
        remove();
      } else {
        while (j < matches.first) {
          add();
        }
        equal();
      }
    }
  }
  while (i < n) {
    remove();
  }
  while (j < m) {
    add();
  }
  while (i < a.length) {
    equal();
  }
  return YamlDiff._(lines);
}
