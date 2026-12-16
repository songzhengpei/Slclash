import 'dart:async';
import 'dart:ui' show FramePhase, PlatformDispatcher;

import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'common.dart';
import 'header_material.dart';

const bool headerMaterialEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_M02');
const bool headerLabEnabled = kProfileMode && headerMaterialEnabled;

final headerMaterialChoice = ValueNotifier<HeaderMaterial>(
  HeaderMaterial.clear,
);

const _labels = {
  HeaderMaterial.solid: '原实色',
  HeaderMaterial.frost: '00 局部高斯',
  HeaderMaterial.glass: '03 保色磨砂',
  HeaderMaterial.clear: '04 轻透磨砂',
};

// A single cycle of the anonymous comparison scene, in actual list rows.
double headerLabRows(int ms) => switch (ms) {
  < 1000 => 0,
  < 3000 => (ms - 1000) * 3 / 2000,
  < 3650 => 3 + (ms - 3000) * 5 / 650,
  < 4500 => 8 - (ms - 3650) * 2 / 850,
  < 5500 => 6,
  < 6500 => (6500 - ms) * 6 / 1000,
  _ => 0,
};

// Counts are zero for folded groups. Keep both ends on this sticky header.
bool headerLabHasRoom({
  required Iterable<int> counts,
  required double offset,
  required double maxOffset,
  required double headerHeight,
  required double rowHeight,
}) {
  final end = offset + 8 * rowHeight;
  if (end > maxOffset) return false;
  var top = 16.0; // ListView padding
  for (final count in counts) {
    top += headerHeight;
    if (offset < top + 16) return false; // Wait for the reveal to finish.
    top += count * rowHeight;
    if (offset < top) return end + headerHeight <= top;
  }
  return false;
}

class HeaderLab {
  final controller = ValueNotifier<ScrollController?>(null);
  _HeaderRun? _active;

  void cancel() => _active?.stop(true);

  void dispose() {
    cancel();
    controller.dispose();
  }

  Widget target({
    required Widget child,
    required Iterable<int> Function() counts,
  }) {
    return Builder(
      builder: (anchor) => GestureDetector(
        onLongPress: () => _open(anchor, counts),
        child: TooltipVisibility(visible: false, child: child),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    Iterable<int> Function() counts,
  ) async {
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final anchor = button.localToGlobal(
      Offset(0, button.size.height),
      ancestor: overlay,
    );
    final choice = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
        anchor & Size(button.size.width, 0),
        Offset.zero & overlay.size,
      ),
      popUpAnimationStyle: AnimationStyle.noAnimation,
      items: [
        for (final entry in _labels.entries)
          CheckedPopupMenuItem(
            value: entry.key.index,
            checked: entry.key == headerMaterialChoice.value,
            child: Text(entry.value),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: -1, child: Text('同轨滚动 · 7.5 秒')),
      ],
    );
    if (!context.mounted || choice == null) return;
    final scroll = controller.value;
    if (choice >= 0) {
      headerMaterialChoice.value = HeaderMaterial.values[choice];
      final y = scroll != null && scroll.hasClients ? scroll.offset : null;
      debugPrintSynchronously(
        'M02C STATE mode=${headerMaterialChoice.value.name} offset=$y',
      );
      return;
    }
    final height = getProxyTileHeight();
    if (scroll == null ||
        !scroll.hasClients ||
        scroll.position.isScrollingNotifier.value ||
        !headerLabHasRoom(
          counts: counts(),
          offset: scroll.offset,
          maxOffset: scroll.position.maxScrollExtent,
          headerHeight: listHeaderHeight,
          rowHeight: height,
        )) {
      debugPrintSynchronously('M02C SKIP needsStickyAndEightRows');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先展开长组，滚过组标题并留出 8 行滚动空间')));
      return;
    }
    cancel();
    _active = _HeaderRun(scroll, height, View.of(context).display.refreshRate);
  }
}

class _HeaderRun with WidgetsBindingObserver {
  _HeaderRun(this.scroll, this.height, double hz) : start = scroll.offset {
    WidgetsBinding.instance.addObserver(this);
    SchedulerBinding.instance.addTimingsCallback(_record);
    debugPrintSynchronously(
      'M02C START id=$id mode=$mode offset=$start height=$height hz=$hz',
    );
    _ticker.start();
  }

  final ScrollController scroll;
  final double start;
  final double height;
  final mode = headerMaterialChoice.value.name;
  final id = DateTime.now().microsecondsSinceEpoch;
  late final _ticker = Ticker(_tick);
  final _positions = <int, (int, double)>{};
  final _frames = <int, FrameTiming>{};
  bool _done = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stop(true);
  }

  void _tick(Duration elapsed) {
    final ms = elapsed.inMilliseconds;
    final target = start + headerLabRows(ms) * height;
    if (!scroll.hasClients ||
        target > scroll.position.maxScrollExtent ||
        scroll.position.isScrollingNotifier.value) {
      stop(true);
      return;
    }
    if (scroll.offset != target) scroll.jumpTo(target);
    _positions[PlatformDispatcher.instance.frameData.frameNumber] = (
      ms,
      scroll.offset,
    );
    if (ms >= 7500) stop(false);
  }

  void _record(List<FrameTiming> frames) {
    for (final f in frames) {
      if (_positions.containsKey(f.frameNumber)) _frames[f.frameNumber] = f;
    }
  }

  void stop(bool aborted) {
    if (_done) return;
    _done = true;
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    debugPrintSynchronously('M02C STOP id=$id aborted=$aborted mode=$mode');
    // Profile timings arrive in batches. Filter on frame ID, then log off-track.
    Timer(const Duration(milliseconds: 650), () {
      SchedulerBinding.instance.removeTimingsCallback(_record);
      final rows = <String>[];
      for (final entry in _positions.entries) {
        final f = _frames[entry.key];
        if (f == null) continue;
        final (ms, y) = entry.value;
        rows.add(
          '${f.frameNumber},$ms,${y.toStringAsFixed(2)},'
          '${f.buildDuration.inMicroseconds},${f.rasterDuration.inMicroseconds},'
          '${f.totalSpan.inMicroseconds},${f.timestampInMicroseconds(FramePhase.vsyncStart)}',
        );
      }
      debugPrintSynchronously(
        'M02C DATA id=$id frame,elapsedMs,offsetDp,buildUs,rasterUs,totalUs,vsyncUs',
      );
      for (var i = 0; i < rows.length; i += 14) {
        debugPrintSynchronously(
          'M02C F id=$id start=$i ${rows.skip(i).take(14).join(";")}',
        );
      }
      debugPrintSynchronously(
        'M02C END id=$id aborted=$aborted matched=${rows.length} ticks=${_positions.length} mode=$mode',
      );
      _frames.clear();
      _positions.clear();
    });
  }
}
