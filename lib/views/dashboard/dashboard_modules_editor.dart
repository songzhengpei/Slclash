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
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';
import 'dashboard_surface.dart';

part 'dashboard_module_library.dart';

typedef DashboardBlockBuilder =
    Widget Function(
      DashboardResponsiveLayout layout,
      DashboardModule module, {
      required bool preview,
      required bool sample,
    });

/// The same scrollable and reorder recognizer remain mounted from the initial
/// long press through the drop. Only the app bar and card treatments change.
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

typedef _Draft = ({List<DashboardModule> modules, DashboardModule? selected});

class _DashboardModuleEditorState extends ConsumerState<DashboardModuleEditor> {
  final _list = GlobalKey<SliverReorderableListState>();
  final _scroll = ScrollController();
  final _keys = {for (final m in DashboardModule.values) m: GlobalKey()};
  final _undo = <_Draft>[];
  _Draft? _draft;
  LocalHistoryEntry? _entry;
  ModalRoute<dynamic>? _owner;
  double _previousOffset = 0;
  bool _saving = false;
  bool _dragging = false;
  bool _initialDrag = false;
  bool get _editing => _draft != null;
  bool get _separated => _editing && !_initialDrag;
  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void dispose() {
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

  void _begin(DashboardModule? selected, {bool dragging = false}) {
    if (!_editing) {
      if (!ref.read(dashboardModulesReadyProvider)) return;
      _previousOffset = _scroll.offset;
      _initialDrag = dragging;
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
    setState(() {
      _draft = (
        modules: _draft?.modules ?? ref.read(dashboardModulesProvider),
        selected: selected,
      );
      _dragging = dragging;
    });
    if (!dragging) _reveal();
  }

  void _finish({bool restore = false}) {
    _list.currentState?.cancelReorder();
    final entry = _entry;
    _entry = null;
    entry?.remove();
    _undo.clear();
    setState(() {
      _draft = null;
      _initialDrag = _dragging = _saving = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _editing) return;
      _scroll.jumpTo(
        restore
            ? math.min(_previousOffset, _scroll.position.maxScrollExtent)
            : 0,
      );
    });
  }

  Future<void> _save() async {
    if (_saving || _dragging || !_editing) return;
    setState(() => _saving = true);
    final saved = await ref
        .read(dashboardModulesProvider.notifier)
        .save(_draft!.modules);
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

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editing || _dragging) return;
      final target = _keys[_draft!.selected]?.currentContext;
      if (target == null) return;
      final box = target.findRenderObject() as RenderBox?;
      final view =
          _scroll.position.context.storageContext.findRenderObject()
              as RenderBox?;
      if (box == null || view == null || !box.attached) return;
      final y =
          box.localToGlobal(Offset.zero).dy -
          view.localToGlobal(Offset.zero).dy;
      final available =
          view.size.height -
          SurgeBottomNavLayout.mainPageBottomPadding(context);
      if (y > 40 && y + box.size.height + 56 < available) return;
      final targetOffset =
          _scroll.offset +
          y -
          math.max(40, (available - box.size.height - 52) / 2);
      _scroll.animateTo(
        targetOffset.clamp(0.0, _scroll.position.maxScrollExtent),
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 205,
        ),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _change(List<DashboardModule> next, DashboardModule? selected) {
    if (!_editing || _saving || listEquals(_draft!.modules, next)) return;
    _undo.add(_draft!);
    setState(() => _draft = (modules: next, selected: selected));
    _reveal();
  }

  void _move(int source, int target) {
    if (source == target || _saving) return;
    // Screen readers may invoke the framework's reorder actions directly.
    if (!_editing) _begin(ref.read(dashboardModulesProvider)[source]);
    final next = _draft!.modules.toList();
    final module = next.removeAt(source);
    next.insert(target, module);
    _dragging = _initialDrag = false;
    _change(next, module);
  }

  void _endDrag() {
    if (!_dragging) return;
    // A stationary long press has no drop animation to wait for. Remove the
    // live proxy now so the first tap reaches the selected editor card.
    _list.currentState?.cancelReorder();
    setState(() => _dragging = _initialDrag = false);
    _reveal();
  }

  Future<void> _pick(
    DashboardResponsiveLayout layout,
    int index, {
    bool replace = false,
  }) async {
    if (_saving || _dragging) return;
    if (!_editing) _begin(null);
    final draft = _draft!;
    final chosen = await showSheet<DashboardModule>(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) => _ModuleLibrary(
        current: draft.modules,
        replaced: replace ? draft.modules[index] : null,
        builder: widget.moduleBuilder,
        layout: layout,
      ),
    );
    if (!mounted || chosen == null || _draft != draft) return;
    final next = draft.modules.toList();
    final other = next.indexOf(chosen);
    if (replace) {
      if (other >= 0) next[other] = next[index];
      next[index] = chosen;
    } else {
      next.insert(index, chosen);
    }
    _change(next, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = _zh;
    final ready = ref.watch(dashboardModulesReadyProvider);
    final saved = ref.watch(dashboardModulesProvider);
    final modules =
        _draft?.modules ?? (ready ? saved : const <DashboardModule>[]);
    final title = _editing ? (zh ? '编辑仪表盘' : 'Edit dashboard') : widget.title;
    final busy = _saving || _dragging;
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
            TextButton(
              onPressed: busy ? null : () => _finish(restore: true),
              style: TextButton.styleFrom(foregroundColor: surge.textPrimary),
              child: Text(zh ? '取消' : 'Cancel'),
            ),
            IconButton(
              tooltip: zh ? '撤销' : 'Undo',
              onPressed: busy || _undo.isEmpty
                  ? null
                  : () {
                      setState(() => _draft = _undo.removeLast());
                      _reveal();
                    },
              icon: const SlIcon(SurgeIcons.undo, size: 21),
            ),
            TextButton(
              onPressed: busy ? null : _save,
              style: TextButton.styleFrom(foregroundColor: surge.green),
              child: Text(
                zh ? '完成' : 'Done',
                style: context.typography.controlLabel,
              ),
            ),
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
            final decoration = DashboardSurface.cardDecoration(
              surge: surge,
              brightness: Theme.of(context).brightness,
              borderRadius: BorderRadius.circular(layout.cardRadius),
            );
            final empty = ready && modules.isEmpty;
            return AbsorbPointer(
              absorbing: _saving,
              child: Listener(
                onPointerCancel: (_) => _endDrag(),
                child: CustomScrollView(
                  controller: _scroll,
                  // The deck is bounded by the catalogue. Keep off-screen
                  // previews and their passive snapshots alive while sorting.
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
                            DashboardResponsiveLayout.scrollEndBottomGap,
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.only(bottom: layout.cardGap),
                              child: ExcludeSemantics(
                                excluding: _editing,
                                child: IgnorePointer(
                                  ignoring: _editing,
                                  child: Opacity(
                                    opacity: _editing ? .54 : 1,
                                    child: widget.heroBuilder(layout),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          DecoratedSliver(
                            decoration: _separated
                                ? const BoxDecoration()
                                : decoration,
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                SliverReorderableList(
                                  key: _list,
                                  itemCount: modules.length,
                                  onReorderStart: (i) {
                                    HapticFeedback.selectionClick();
                                    _begin(modules[i], dragging: true);
                                  },
                                  onReorderEnd: (target) {
                                    final source = modules.indexOf(
                                      _draft?.selected ?? modules.first,
                                    );
                                    if (target == source ||
                                        target == source + 1) {
                                      _endDrag();
                                    }
                                  },
                                  onReorderItem: _move,
                                  proxyDecorator: (child, index, animation) =>
                                      IgnorePointer(
                                        child: Material(
                                          type: MaterialType.transparency,
                                          child: _initialDrag
                                              ? DecoratedBox(
                                                  decoration: _highlight(
                                                    decoration,
                                                    surge,
                                                  ),
                                                  child: child,
                                                )
                                              : child,
                                        ),
                                      ),
                                  itemBuilder: (context, i) =>
                                      _item(layout, modules, i, decoration),
                                ),
                                if (empty ||
                                    (_separated &&
                                        modules.length <
                                            DashboardModule.values.length))
                                  SliverToBoxAdapter(
                                    child: _insert(
                                      layout,
                                      modules.length,
                                      end: true,
                                    ),
                                  ),
                                if (_separated)
                                  SliverToBoxAdapter(child: _presets()),
                              ],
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

  BoxDecoration _highlight(BoxDecoration card, SurgeTheme surge) =>
      card.copyWith(
        border: Border.all(color: surge.green, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: surge.shadow.withValues(alpha: .10),
            offset: const Offset(0, 5),
            blurRadius: 14,
          ),
        ],
      );

  Widget _item(
    DashboardResponsiveLayout layout,
    List<DashboardModule> modules,
    int i,
    BoxDecoration card,
  ) {
    final module = modules[i];
    final surge = SurgeTheme.of(context);
    final selected = _draft?.selected == module;
    final zh = _zh;
    final showDivider =
        i > 0 &&
        (modules[i - 1] != DashboardModule.latency ||
            module != DashboardModule.exit);
    final face = KeyedSubtree(
      key: _keys[module],
      child: widget.moduleBuilder(
        layout,
        module,
        preview: _separated,
        sample: false,
      ),
    );
    if (!_separated) {
      return ReorderableDelayedDragStartListener(
        key: ValueKey(module),
        index: i,
        child: Semantics(
          onLongPress: () => _begin(module),
          onLongPressHint: zh ? '编辑仪表盘' : 'Edit dashboard',
          // The delayed drag listener defers hit testing to its child. Make
          // whitespace targetable without competing with station/exit taps.
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showDivider)
                  Divider(
                    color: surge.separator,
                    height: 1,
                    thickness: surge.spacing.hairline,
                    indent: layout.cardHorizontalPadding,
                    endIndent: layout.cardHorizontalPadding,
                  )
                else if (i > 0)
                  SizedBox(height: layout.geometry(6)),
                face,
              ],
            ),
          ),
        ),
      );
    }
    void replace() => _pick(layout, i, replace: true);
    return Column(
      key: ValueKey(module),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (modules.length < DashboardModule.values.length)
          _insert(
            layout,
            i,
            active: i > 0 && _draft?.selected == modules[i - 1],
          )
        else
          const SizedBox(height: 16),
        Semantics(
          container: true,
          selected: selected,
          label: module.label(zh),
          button: true,
          onTapHint: selected
              ? (zh ? '替换' : 'Replace')
              : (zh ? '选中组件' : 'Select widget'),
          child: GestureDetector(
            key: ValueKey('edit-card-${module.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: selected ? replace : () => _begin(module),
            child: DecoratedBox(
              decoration: selected ? _highlight(card, surge) : card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(child: IgnorePointer(child: face)),
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 5,
                      right: 4,
                      bottom: 2,
                    ),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          key: ValueKey('move-${module.name}'),
                          index: i,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _begin(module),
                            child: SizedBox.square(
                              dimension: 44,
                              child: Center(
                                child: SlIcon(
                                  SurgeIcons.reorderGrip,
                                  size: 21,
                                  color: surge.textSecondary,
                                  semanticLabel: zh
                                      ? '拖动排序'
                                      : 'Drag to reorder',
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (selected) ...[
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: surge.textPrimary,
                              backgroundColor: surge.fill,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                              ),
                              minimumSize: const Size(68, 32),
                            ),
                            onPressed: replace,
                            icon: const SlIcon(SurgeIcons.swap, size: 17),
                            label: Text(
                              zh ? '替换' : 'Replace',
                              style: context.typography.controlLabel,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('remove-module'),
                            tooltip: zh ? '移除' : 'Remove',
                            onPressed: () {
                              final next = modules.toList()..removeAt(i);
                              _change(
                                next,
                                next.isEmpty
                                    ? null
                                    : next[math.min(i, next.length - 1)],
                              );
                            },
                            icon: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: surge.red),
                              ),
                              child: SlIcon(
                                SurgeIcons.remove,
                                color: surge.red,
                                size: 16,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _insert(
    DashboardResponsiveLayout layout,
    int i, {
    bool end = false,
    bool active = false,
  }) {
    final surge = SurgeTheme.of(context);
    final add = _zh ? '添加组件' : 'Add widget';
    return Center(
      child: Semantics(
        button: true,
        label: end
            ? null
            : (_zh ? '在第 ${i + 1} 位添加组件' : 'Insert widget at ${i + 1}'),
        child: SurgePressable(
          key: ValueKey('insert-$i'),
          onTap: () => _pick(layout, i),
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            height: end ? 52 : 36,
            width: end ? null : 64,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: end || active ? surge.card : null,
                    border: end || active
                        ? Border.all(color: surge.separator)
                        : null,
                  ),
                  child: SlIcon(
                    SurgeIcons.add,
                    size: 21,
                    color: active || end ? surge.green : surge.textSecondary,
                  ),
                ),
                if (end) ...[
                  const SizedBox(width: 6),
                  Text(
                    add,
                    style: context.typography.controlLabel.copyWith(
                      color: surge.green,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _presets() {
    final surge = SurgeTheme.of(context);
    return Column(
      children: [
        const SizedBox(height: 12),
        Text(
          _zh ? '首页预设' : 'Presets',
          style: context.typography.supporting.copyWith(
            color: surge.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 6,
          alignment: WrapAlignment.center,
          children: [
            for (final preset in DashboardPreset.values)
              Semantics(
                selected: listEquals(preset.modules, _draft!.modules),
                child: TextButton(
                  key: ValueKey(preset),
                  onPressed: () =>
                      _change(preset.modules, preset.modules.first),
                  style: TextButton.styleFrom(
                    foregroundColor: surge.textPrimary,
                    backgroundColor: listEquals(preset.modules, _draft!.modules)
                        ? surge.card
                        : surge.fill,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  child: Text(preset.label(_zh)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
