import 'dart:collection';
import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'surge_nav_shape.dart';
import 'surge_sheet_lab.dart';

const bool navFinishEnabled =
    navShapeEnabled ||
    sheetFinishEnabled ||
    (uiRenewalEnabled && bool.fromEnvironment('SL_NAV_LAB'));
const bool navLabEnabled = kProfileMode && navFinishEnabled;

enum NavFinish { original, fade, frost, gaussian, glass, lens }

const _shapeLabels = {
  NavShape.original: '原版',
  NavShape.floating: '悬浮胶囊',
  NavShape.dock: '贴底横栏',
  NavShape.integrated: '无框融入',
  NavShape.base: '一体底座',
  NavShape.beacon: '一体底座 · 顶标',
};

const _labels = {
  NavFinish.original: '原版',
  NavFinish.fade: '底缘渐隐',
  NavFinish.frost: '无采样磨砂',
  NavFinish.gaussian: '局部高斯',
  NavFinish.glass: '透光毛玻璃',
  NavFinish.lens: '边缘折射',
};

const _sheetLabels = {
  SheetFinish.original: '原版',
  SheetFinish.matte: '细腻磨砂',
  SheetFinish.glass: '局部毛玻璃',
  SheetFinish.balanced: '轻遮罩毛玻璃',
  SheetFinish.full: '整面毛玻璃',
  SheetFinish.layered: '整面＋玻璃控件',
};

// Process-local only. The host mounts this widget exclusively for navLabEnabled.
NavFinish _finish = NavFinish.glass;

class SurgeNavLab extends StatefulWidget {
  const SurgeNavLab({super.key, required this.childBuilder});

  final Widget Function(BuildContext context, NavFinish finish) childBuilder;

  @override
  State<SurgeNavLab> createState() => _SurgeNavLabState();
}

class _SurgeNavLabState extends State<SurgeNavLab> {
  final _frames = ListQueue<FrameTiming>(600);
  int _since = Timeline.now;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addTimingsCallback(_record);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeTimingsCallback(_record);
    super.dispose();
  }

  void _record(List<FrameTiming> timings) {
    if (_open) return;
    for (final frame in timings) {
      // Profile mode may deliver a batch from before the dialog closed.
      if (frame.timestampInMicroseconds(FramePhase.buildStart) < _since) {
        continue;
      }
      if (_frames.length == 600) _frames.removeFirst();
      _frames.addLast(frame);
    }
  }

  void _dump() {
    final prefix = 'R03_FRAMES ${_finish.name} ';
    var line = StringBuffer(prefix);
    for (final frame in _frames) {
      final row =
          '${frame.timestampInMicroseconds(FramePhase.buildStart)},'
          '${frame.buildDuration.inMicroseconds},'
          '${frame.rasterDuration.inMicroseconds},'
          '${frame.totalSpan.inMicroseconds};';
      if (line.length + row.length > 3000) {
        debugPrintSynchronously(line.toString());
        line = StringBuffer(prefix);
      }
      line.write(row);
    }
    debugPrintSynchronously(line.toString());
  }

  Future<void> _choose() async {
    if (_open) return;
    _open = true;
    _dump();
    final route = DialogRoute<Enum>(
      context: context,
      builder: (context) => SurgeFinishDialog(
        selected: _finish,
        shape: navShapeEnabled ? navShape.value : null,
        sheet: sheetLabEnabled ? currentSheetFinish : null,
      ),
    );
    try {
      final choice = await Navigator.of(
        context,
        rootNavigator: true,
      ).push(route);
      if (choice is NavShape) {
        navShape.value = choice;
      } else if (choice is SheetFinish) {
        selectSheetFinish(choice);
      } else if (choice is NavFinish && choice != _finish && mounted) {
        setState(() => _finish = choice);
      }
      await route.completed;
    } finally {
      _frames.clear();
      _since = Timeline.now;
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.deferToChild,
    onLongPress: _choose,
    child: widget.childBuilder(context, _finish),
  );
}

enum _Category {
  shape('底栏形状'),
  nav('底栏材质'),
  sheet('弹层材质');

  const _Category(this.label);
  final String label;
}

class SurgeFinishDialog extends StatefulWidget {
  const SurgeFinishDialog({
    super.key,
    required this.selected,
    this.sheet,
    this.shape,
  });

  final NavFinish selected;
  final SheetFinish? sheet;
  final NavShape? shape;

  @override
  State<SurgeFinishDialog> createState() => _SurgeFinishDialogState();
}

class _SurgeFinishDialogState extends State<SurgeFinishDialog> {
  _Category _category = _Category.shape;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final segmented = widget.shape != null;
    final sheet = widget.sheet;
    return Dialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.all(24),
      constraints: BoxConstraints(maxWidth: segmented ? 320 : 280),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (segmented) ...[
              _segments(theme),
              const SizedBox(height: 8),
            ] else if (sheet != null)
              _heading(theme, '底栏材质'),
            if (segmented && _category == _Category.shape)
              for (final shape in NavShape.values)
                _option(
                  context,
                  shape,
                  _shapeLabels[shape]!,
                  widget.shape == shape,
                ),
            if (!segmented || _category == _Category.nav)
              for (final finish in NavFinish.values)
                _option(
                  context,
                  finish,
                  _labels[finish]!,
                  widget.selected == finish,
                ),
            if (sheet != null &&
                (!segmented || _category == _Category.sheet)) ...[
              if (!segmented) ...[
                const Divider(height: 8, indent: 16, endIndent: 16),
                _heading(theme, '弹层材质'),
              ],
              for (final finish in SheetFinish.values)
                _option(
                  context,
                  finish,
                  _sheetLabels[finish]!,
                  sheet == finish,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _segments(ThemeData theme) {
    final colors = theme.colorScheme;
    final radius = BorderRadius.circular(16);
    return Material(
      color: colors.surfaceContainerHighest,
      borderRadius: radius,
      child: Row(
        children: [
          for (final category in _Category.values)
            if (category != _Category.sheet || widget.sheet != null)
              Expanded(
                child: Semantics(
                  selected: _category == category,
                  button: true,
                  child: InkWell(
                    borderRadius: radius,
                    onTap: () => setState(() => _category = category),
                    child: Ink(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: _category == category ? colors.primary : null,
                        borderRadius: radius,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            category.label,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: _category == category
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _heading(ThemeData theme, String title) => Semantics(
    header: true,
    child: Container(
      height: 36,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        title,
        style: theme.textTheme.labelLarge
            ?.merge(SlclashTypeScale.navigationEmphasis)
            .copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    ),
  );

  Widget _option(BuildContext context, Enum finish, String label, bool active) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      selected: active,
      button: true,
      label: widget.shape == null && widget.sheet != null && label == '原版'
          ? (finish is NavFinish ? '底栏材质' : '弹层材质')
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(context, finish),
        child: Ink(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: active ? colors.primary.withValues(alpha: 0.10) : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: active ? colors.primary : colors.onSurface,
                  ),
                ),
              ),
              if (active)
                SlIcon(SurgeIcons.confirm, color: colors.primary, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
