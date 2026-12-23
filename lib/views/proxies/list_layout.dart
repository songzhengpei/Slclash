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
