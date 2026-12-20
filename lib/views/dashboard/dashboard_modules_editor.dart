import 'dart:math' as math;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';
import 'dashboard_modules_rows.dart';
import 'dashboard_surface.dart';
import 'widgets/dashboard_bento_grid.dart';

part 'dashboard_module_library.dart';

typedef DashboardBlockBuilder =
    Widget Function(
      DashboardResponsiveLayout layout,
      DashboardModule module, {
      required bool preview,
      required bool sample,
    });

/// Native in-place Bento dashboard editor.
///
/// Keeps the exact 2-column Bento grid mounted across browse mode, edit mode,
/// and live drag-and-drop reordering so cards never collapse to a single column
/// and passive readouts never flicker.
class DashboardModuleEditor extends ConsumerStatefulWidget {
  const DashboardModuleEditor({
    super.key,
    required this.title,
    required this.heroBuilder,
    required this.moduleBuilder,
  });

  final String title;
  final Widget Function(DashboardResponsiveLayout layout) heroBuilder;
  final DashboardBlockBuilder moduleBuilder;

  @override
  ConsumerState<DashboardModuleEditor> createState() =>
      _DashboardModuleEditorState();
}

class _DashboardModuleEditorState extends ConsumerState<DashboardModuleEditor>
    with SingleTickerProviderStateMixin {
  static const _edge = 76.0;
  final _viewport = GlobalKey();
  late final Ticker _autoScroll;
  Duration _lastFrame = Duration.zero;
  double _velocity = 0;

  final _scroll = ScrollController();
  final _readouts = {
    for (final m in DashboardModule.values) m: DashboardReadout(),
  };
  final _keys = {for (final m in DashboardModule.values) m: GlobalKey()};
  final _undo = <List<DashboardModule>>[];

  List<DashboardModule>? _draft;
  List<DashboardModule>? _dragUndoSnapshot;
  LocalHistoryEntry? _entry;
  ModalRoute<dynamic>? _owner;
  double _previousOffset = 0;
  bool _saving = false;
  DashboardModule? _dragged;
  bool get _dragging => _dragged != null;

  bool get _editing => _draft != null;
  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void initState() {
    super.initState();
    _autoScroll = createTicker(_stepAutoScroll);
  }

  @override
  void dispose() {
    _autoScroll.dispose();
    final entry = _entry;
    _entry = null;
    if (entry != null) {
      final route = _owner;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route?.isActive == true) entry.remove();
      });
    }
    _scroll.dispose();
    super.dispose();
  }

  void _begin() {
    if (!_editing) {
      if (!ref.read(dashboardModulesReadyProvider)) return;
      _previousOffset = _scroll.hasClients ? _scroll.offset : 0;
      // Home's back handler pops the current route's local history first.
      final route = _owner = ModalRoute.of(context);
      if (route != null) {
        _entry = LocalHistoryEntry(
          impliesAppBarDismissal: false,
          onRemove: () {
            if (_entry == null || !mounted) return;
            _entry = null;
            if (!_saving) _finish(restore: true);
          },
        );
        route.addLocalHistoryEntry(_entry!);
      }
    }
    final current =
        _draft ??
        List<DashboardModule>.unmodifiable(ref.read(dashboardModulesProvider));
    setState(() {
      _draft = current;
      _dragged = null;
    });
  }

  void _finish({bool restore = false}) {
    _stopAutoScroll();
    _dragUndoSnapshot = null;
    final entry = _entry;
    _entry = null;
    entry?.remove();
    final offset = restore
        ? _previousOffset
        : (_scroll.hasClients ? _scroll.offset : 0.0);
    _undo.clear();
    setState(() {
      _draft = null;
      _dragged = null;
      _saving = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _editing) return;
      _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  Future<void> _save() async {
    if (_saving || _dragging || !_editing) return;
    setState(() => _saving = true);
    final saved = await ref
        .read(dashboardModulesProvider.notifier)
        .save(_draft!);
    if (!mounted) return;
    if (saved) {
      _finish();
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_zh ? '保存失败，请重试' : 'Could not save. Try again.'),
        ),
      );
    }
  }

  void _change(List<DashboardModule> next) {
    if (_dragging || _saving || _draft == null || listEquals(_draft, next)) {
      return;
    }
    _undo.add(_draft!);
    setState(() => _draft = List<DashboardModule>.unmodifiable(next));
  }

  void _onDragStarted(DashboardModule module) {
    if (!_editing || _saving || _dragging) return;
    HapticFeedback.selectionClick();
    _dragUndoSnapshot = _draft;
    setState(() => _dragged = module);
  }

  void _onReorderLive(DashboardModule dragged, DashboardModule target) {
    if (!_editing || !_dragging || _saving || _draft == null) return;
    final from = _draft!.indexOf(dragged);
    final to = _draft!.indexOf(target);
    if (from < 0 || to < 0 || from == to) return;
    HapticFeedback.selectionClick();
    final next = _draft!.toList();
    final item = next.removeAt(from);
    next.insert(to, item);
    setState(() => _draft = List<DashboardModule>.unmodifiable(next));
  }

  void _placeBeside(DashboardModule dragged, DashboardModule neighbour) {
    final draft = _draft;
    if (draft == null ||
        !_dragging ||
        _saving ||
        dragged == neighbour ||
        dragged.span != BentoSpan.half ||
        neighbour.span != BentoSpan.half) {
      return;
    }
    final next = draft.toList()..remove(dragged);
    final index = next.indexOf(neighbour);
    if (index < 0 || !draft.contains(dragged)) return;
    next.insert(index + 1, dragged);
    if (listEquals(next, draft)) return;
    HapticFeedback.selectionClick();
    setState(() => _draft = List.unmodifiable(next));
  }

  void _endDrag({bool cancelled = false}) {
    _stopAutoScroll();
    final snapshot = _dragUndoSnapshot;
    _dragUndoSnapshot = null;
    if (snapshot != null && _draft != null && !listEquals(snapshot, _draft)) {
      if (cancelled) {
        _draft = snapshot;
      } else {
        _undo.add(snapshot);
      }
    }
    if (_dragging && mounted) {
      setState(() {
        _dragged = null;
      });
    }
  }

  RenderBox? get _bounds =>
      _viewport.currentContext?.findRenderObject() as RenderBox?;

  // Keep both edge scrolling and selection reveals clear of the floating bar.
  double _visibleHeight(RenderBox box) =>
      box.size.height - SurgeBottomNavLayout.mainPageBottomPadding(context);

  void _onPointerMove(PointerMoveEvent event) {
    if (!_dragging) return;
    final box = _bounds;
    if (box == null) return;
    final y = box.globalToLocal(event.position).dy;
    final remaining = _visibleHeight(box) - y;
    final depth = (1 - math.min(y, remaining) / _edge).clamp(0.0, 1.0);
    if (depth == 0) {
      _stopAutoScroll();
      return;
    }
    _velocity = (y < remaining ? -1 : 1) * (72 + 590 * depth * depth);
    if (!_autoScroll.isActive) {
      _lastFrame = Duration.zero;
      _autoScroll.start();
    }
  }

  void _stepAutoScroll(Duration elapsed) {
    if (!_dragging || !_scroll.hasClients) {
      _stopAutoScroll();
      return;
    }
    final seconds = (elapsed - _lastFrame).inMicroseconds.clamp(0, 50000) / 1e6;
    _lastFrame = elapsed;
    if (seconds == 0) return;
    final next = (_scroll.offset + _velocity * seconds).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (next == _scroll.offset) {
      _stopAutoScroll();
    } else {
      _scroll.jumpTo(next);
    }
  }

  void _stopAutoScroll() {
    if (_autoScroll.isActive) _autoScroll.stop();
  }

  void _reveal(DashboardModule module) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editing || _dragging || !_scroll.hasClients) return;
      final box = _bounds;
      final tile =
          _keys[module]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || tile == null || !tile.attached) return;
      final top = tile.localToGlobal(Offset.zero, ancestor: box).dy;
      final hidden = top + tile.size.height - _visibleHeight(box);
      final delta = top < 0 ? top - 8 : math.max(0.0, hidden);
      if (delta.abs() < 1) return;
      final next = (_scroll.offset + delta).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(next);
      } else {
        _scroll.animateTo(
          next,
          duration: const Duration(milliseconds: 210),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _undoChange() {
    if (_undo.isEmpty || _saving || _dragging || _draft == null) return;
    final current = _draft!;
    final previous = _undo.removeLast();
    HapticFeedback.selectionClick();
    setState(() => _draft = previous);
    for (final module in previous) {
      if (!current.contains(module)) {
        _reveal(module);
        break;
      }
    }
  }

  void _removeModule(DashboardModule module) {
    if (_dragging || _saving || _draft == null) return;
    HapticFeedback.selectionClick();
    _change(_draft!.where((m) => m != module).toList());
  }

  void _moveModuleByDelta(DashboardModule module, int delta) {
    if (_dragging || _saving || _draft == null) return;
    final from = _draft!.indexOf(module);
    final to = (from + delta).clamp(0, _draft!.length - 1);
    if (from < 0 || from == to) return;
    HapticFeedback.selectionClick();
    final next = _draft!.toList();
    final item = next.removeAt(from);
    next.insert(to, item);
    _change(next);
  }

  Future<void> _pick(
    DashboardResponsiveLayout layout, {
    DashboardModule? replaced,
    DashboardModule? after,
  }) async {
    if (_saving || _dragging) return;
    if (!_editing) _begin();
    final draft = _draft;
    if (draft == null) return;
    final chosen = await showSheet<DashboardModule>(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) => _ModuleLibrary(
        current: draft,
        halfOnly: after != null,
        replaced: replaced,
        builder: widget.moduleBuilder,
        layout: layout,
      ),
    );
    if (!mounted || chosen == null || _draft != draft) return;
    final next = draft.toList();
    if (replaced != null) {
      final index = next.indexOf(replaced);
      if (index < 0) return;
      final other = next.indexOf(chosen);
      if (other >= 0) next[other] = replaced;
      next[index] = chosen;
    } else {
      if (next.contains(chosen)) return;
      if (after == null) {
        next.add(chosen);
      } else {
        final index = next.indexOf(after);
        if (index < 0 || chosen.span != BentoSpan.half) return;
        next.insert(index + 1, chosen);
      }
    }
    HapticFeedback.selectionClick();
    _change(next);
    _reveal(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = _zh;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final ready = ref.watch(dashboardModulesReadyProvider);
    final saved = ref.watch(dashboardModulesProvider);
    final modules = _draft ?? (ready ? saved : const <DashboardModule>[]);
    final title = _editing ? (zh ? '编辑仪表盘' : 'Edit dashboard') : widget.title;
    final busy = _saving || _dragging;
    final compactActionStyle = TextButton.styleFrom(
      minimumSize: const Size(44, 40),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    if (_editing) {
      ref.listen(currentPageLabelProvider, (_, page) {
        if (page != PageLabel.dashboard && !_saving) _finish(restore: true);
      });
    }

    return CommonScaffold(
      title: title,
      backgroundColor: surge.background,
      titleVariant: SlAppBarTitleVariant.root,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: false,
        title: Text(
          title,
          style: context.typography.rootAppBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_editing) ...[
            IconButton(
              tooltip: zh ? '撤销' : 'Undo',
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              onPressed: busy || _undo.isEmpty ? null : _undoChange,
              icon: const SlIcon(SurgeIcons.undo, size: 20),
            ),
            const SizedBox(width: 2),
            TextButton(
              onPressed: busy ? null : () => _finish(restore: true),
              style: compactActionStyle.copyWith(
                foregroundColor: WidgetStatePropertyAll(surge.textPrimary),
              ),
              child: Text(
                zh ? '取消' : 'Cancel',
                style: context.typography.controlLabel,
              ),
            ),
            TextButton(
              onPressed: busy ? null : _save,
              style: compactActionStyle.copyWith(
                foregroundColor: WidgetStatePropertyAll(surge.green),
              ),
              child: Text(
                zh ? '完成' : 'Done',
                style: context.typography.controlLabel,
              ),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      body: DashboardBodySurface(
        surge: surge,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = DashboardResponsiveLayout.fromViewport(
              viewportWidth: constraints.maxWidth,
              viewportHeight: MediaQuery.sizeOf(context).height,
              textScaler: MediaQuery.textScalerOf(context),
            );
            final x = math.max(
              layout.pageHorizontalPadding,
              (constraints.maxWidth - layout.contentMaxWidth) / 2,
            );
            final empty = ready && modules.isEmpty;
            final showHint = _editing && modules.isNotEmpty;
            final hintGap = layout.geometry(12);
            final allAdded = modules.length >= DashboardModule.values.length;

            return AbsorbPointer(
              absorbing: _saving,
              child: Listener(
                key: _viewport,
                onPointerMove: _onPointerMove,
                onPointerCancel: (_) => _endDrag(cancelled: true),
                child: CustomScrollView(
                  controller: _scroll,
                  // The deck is bounded by the catalogue. Keep off-screen
                  // tiles and their passive snapshots alive while dragging.
                  scrollCacheExtent: ScrollCacheExtent.pixels(
                    math.max(
                      3200,
                      modules.length * layout.geometry(320) * layout.textScale,
                    ),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        x,
                        layout.pageTopPadding,
                        x,
                        SurgeBottomNavLayout.mainPageBottomPadding(context) +
                            (_editing
                                ? layout.geometry(8)
                                : DashboardResponsiveLayout.scrollEndBottomGap),
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: showHint ? hintGap : layout.cardGap,
                              ),
                              child: ExcludeSemantics(
                                excluding: _editing,
                                child: IgnorePointer(
                                  ignoring: _editing,
                                  child: AnimatedOpacity(
                                    opacity: _editing ? 0.45 : 1.0,
                                    duration: reduceMotion
                                        ? Duration.zero
                                        : const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    child: widget.heroBuilder(layout),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (showHint)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.only(bottom: hintGap),
                                child: Text(
                                  zh
                                      ? '轻点替换，按住拖动排序'
                                      : 'Tap to replace, hold and drag to reorder',
                                  textAlign: TextAlign.center,
                                  style: context.typography.detailLabel
                                      .copyWith(color: surge.textSecondary),
                                ),
                              ),
                            ),
                          if (modules.isNotEmpty)
                            SliverToBoxAdapter(
                              child: DashboardBentoGrid(
                                layout: layout,
                                modules: modules,
                                editing: _editing,
                                longPressHint: zh ? '编辑仪表盘' : 'Edit dashboard',
                                onLongPressModule: (_) {
                                  HapticFeedback.mediumImpact();
                                  _begin();
                                },
                                onTapEditModule: (module) =>
                                    _pick(layout, replaced: module),
                                onFillSlot:
                                    !busy &&
                                        DashboardModule.values.any(
                                          (m) =>
                                              m.span == BentoSpan.half &&
                                              !modules.contains(m),
                                        )
                                    ? (m) => _pick(layout, after: m)
                                    : null,
                                draggedModule: _dragged,
                                onDropBeside: _placeBeside,
                                onRemoveModule: _removeModule,
                                onDragStarted: busy ? null : _onDragStarted,
                                onDragEnded: _endDrag,
                                onReorderLive: _onReorderLive,
                                onMoveModule: _moveModuleByDelta,
                                tileBuilder: (layout, module) =>
                                    DashboardReadoutScope(
                                      key: _keys[module],
                                      readout: _readouts[module]!,
                                      child: widget.moduleBuilder(
                                        layout,
                                        module,
                                        preview: _editing,
                                        sample: false,
                                      ),
                                    ),
                                feedbackBuilder: (layout, module) =>
                                    DashboardReadoutScope(
                                      readout: _readouts[module]!,
                                      child: widget.moduleBuilder(
                                        layout,
                                        module,
                                        preview: true,
                                        sample: false,
                                      ),
                                    ),
                              ),
                            ),
                          if (_editing || empty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: layout.geometry(
                                    modules.isEmpty ? 8 : 14,
                                  ),
                                ),
                                child: _AddModuleButton(
                                  key: const ValueKey('add-module'),
                                  count: modules.length,
                                  zh: zh,
                                  enabled: !busy && !allAdded,
                                  onTap: () => _pick(layout),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AddModuleButton extends StatelessWidget {
  const _AddModuleButton({
    super.key,
    required this.count,
    required this.zh,
    required this.enabled,
    required this.onTap,
  });
  final int count;
  final bool zh, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final total = DashboardModule.values.length;
    final full = count == total;
    final label = full
        ? (zh ? '已添加全部组件' : 'All widgets added')
        : (zh ? '添加组件' : 'Add widget');
    final radius = BorderRadius.circular(15);
    return SurgePressable(
      enabled: enabled,
      onTap: enabled ? onTap : null,
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: full ? Colors.transparent : surge.fill,
          borderRadius: radius,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              spacing: 8,
              children: [
                if (!full)
                  SlIcon(SurgeIcons.add, size: 18, color: surge.textPrimary),
                Expanded(
                  child: Text(
                    label,
                    style: context.typography.controlLabel.copyWith(
                      color: full ? surge.textSecondary : surge.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '$count / $total',
                  style: context.typography.detailLabel.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
