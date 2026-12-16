/// Indexes only group boundaries; nodes are materialized by the viewport.
class ProxyListLayout {
  ProxyListLayout({
    required List<int> nodeCounts,
    required this.headerHeight,
    required this.nodeHeight,
    Map<int, double> revealedHeights = const {},
  }) {
    var offset = 0.0;
    for (final count in nodeCounts) {
      final group = _starts.length;
      _starts.add(rowCount);
      headerOffsets.add(offset);
      final reveal = revealedHeights[group];
      final height =
          reveal?.clamp(0.0, count * nodeHeight) ?? count * nodeHeight;
      final rows = reveal == null ? count : (height / nodeHeight).ceil();
      rowCount += 1 + rows;
      if (reveal != null && rows > 0) {
        _partialRows[rowCount - 1] = height - (rows - 1) * nodeHeight;
      }
      offset += headerHeight + height;
    }
  }

  final _starts = <int>[];
  final double headerHeight;
  final double nodeHeight;
  final _partialRows = <int, double>{};
  final headerOffsets = <double>[];
  int rowCount = 0;

  double extentAt(int index) =>
      _partialRows[index] ??
      (rowAt(index).proxyIndex < 0 ? headerHeight : nodeHeight);

  ({int groupIndex, int proxyIndex}) rowAt(int index) {
    RangeError.checkValidIndex(index, this, 'index', rowCount);
    var low = 0;
    var high = _starts.length;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      if (_starts[mid] <= index) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return (groupIndex: low, proxyIndex: index - _starts[low] - 1);
  }
}

int proxyRowCount(int count, int columns) => (count + columns - 1) ~/ columns;

/// The pinned title covers one header's height, so the readable row starts at
/// pixels minus the list's top padding and the current group's header offset.
double proxyPinnedColumnOffset({
  required double pixels,
  required List<double> before,
  required List<double> after,
  required List<int> nodeCounts,
  required int oldColumns,
  required int columns,
  required double nodeHeight,
  double topPadding = 16,
}) {
  final y = pixels - topPadding;
  final group = before.lastIndexWhere((start) => start <= y);
  if (group < 0 || before.length != after.length) return pixels;
  final local = y - before[group];
  final count = nodeCounts[group];
  final oldRows = proxyRowCount(count, oldColumns);
  final start = topPadding + after[group];
  if (local >= oldRows * nodeHeight) {
    // During push-off the following header, not a node, anchors the viewport.
    return start +
        local +
        (proxyRowCount(count, columns) - oldRows) * nodeHeight;
  }
  final row = (local / nodeHeight).round().clamp(0, oldRows - 1);
  final targetRow = row * oldColumns ~/ columns;
  return start + local + (targetRow - row) * nodeHeight;
}

/// Anchor the same group and first visible node when the column count changes.
double proxyColumnOffset({
  required double pixels,
  required List<double> before,
  required List<double> after,
  required int oldColumns,
  required int columns,
  required double headerHeight,
  required double nodeHeight,
}) {
  if (before.isEmpty || before.length != after.length) return pixels;
  final group = before.lastIndexWhere((start) => start <= pixels);
  if (group < 0) return 0;
  final local = pixels - before[group];
  if (local <= headerHeight) return after[group] + local;
  final nodes = local - headerHeight;
  final first = (nodes ~/ nodeHeight) * oldColumns;
  return after[group] +
      headerHeight +
      (first ~/ columns) * nodeHeight +
      nodes % nodeHeight;
}
