import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'proxy_fold.dart';

/// One stable sliver per header or node section. No delegate/index changes on
/// animation ticks, even when an entire group moves through the viewport.
class ProxySection extends SliverFixedExtentList {
  ProxySection({
    super.key,
    required super.itemExtent,
    required int count,
    required IndexedWidgetBuilder builder,
    required int semanticOffset,
    Object? revision,
    this.fold,
    this.group = '',
    this.expanded = true,
  }) : super(
         delegate: _SectionDelegate(
           builder: builder,
           count: count,
           offset: semanticOffset,
           revision: revision,
         ),
       );

  final ProxyFoldMotion? fold;
  final String group;
  final bool expanded;

  @override
  RenderSliverFixedExtentList createRenderObject(BuildContext context) =>
      _RenderProxySection(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtent: itemExtent,
      )..configure(this);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverFixedExtentList renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderProxySection).configure(this);
  }
}

class _SectionDelegate extends SliverChildBuilderDelegate {
  _SectionDelegate({
    required IndexedWidgetBuilder builder,
    required int count,
    required int offset,
    required this.revision,
  }) : super(
         revision == null
             ? builder
             : (_, index) => _SectionRow(
                 revision: revision,
                 index: index,
                 builder: builder,
               ),
         childCount: count,
         semanticIndexOffset: offset,
         addAutomaticKeepAlives: false,
       );

  final Object? revision;

  @override
  bool shouldRebuild(_SectionDelegate oldDelegate) =>
      revision == null ||
      revision != oldDelegate.revision ||
      childCount != oldDelegate.childCount ||
      semanticIndexOffset != oldDelegate.semanticIndexOffset;
}

/// Following sections get new accessibility indices after a fold. Reuse the
/// mounted content below IndexedSemantics when only those indices changed.
class _SectionRow extends StatefulWidget {
  const _SectionRow({
    required this.revision,
    required this.index,
    required this.builder,
  });

  final Object revision;
  final int index;
  final IndexedWidgetBuilder builder;

  @override
  State<_SectionRow> createState() => _SectionRowState();
}

class _SectionRowState extends State<_SectionRow> {
  Widget? _content;

  @override
  void didUpdateWidget(_SectionRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.index != widget.index) {
      _content = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _content = null;
  }

  @override
  Widget build(BuildContext context) =>
      _content ??= widget.builder(context, widget.index);
}

class _RenderProxySection extends RenderSliverFixedExtentList {
  _RenderProxySection({required super.childManager, required super.itemExtent});

  ProxyFoldMotion? _fold;
  String _group = '';
  bool _expanded = true;
  bool _clipped = false;
  double? _cacheLimit;

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) {
    // Keep one warmed row ahead of the reveal instead of mounting or dropping
    // the whole viewport on the first or last animation frame.
    final limit = _cacheLimit;
    return super.getMaxChildIndexForScrollOffset(
      limit != null && limit < scrollOffset ? limit : scrollOffset,
      itemExtent,
    );
  }

  void configure(ProxySection section) {
    if (_fold == section.fold &&
        _group == section.group &&
        _expanded == section.expanded) {
      return;
    }
    if (attached) _fold?.clock.removeListener(markNeedsLayout);
    _fold = section.fold;
    _group = section.group;
    _expanded = section.expanded;
    if (attached) _fold?.clock.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _fold?.clock.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _fold?.clock.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final full = childManager.childCount * itemExtent;
    final reveal = _fold?.height(_group);
    final extent = reveal?.clamp(0.0, full) ?? (_expanded ? full : 0.0);
    if (_clipped != (reveal != null)) {
      _clipped = reveal != null;
      markNeedsSemanticsUpdate();
    }
    _cacheLimit = _clipped ? extent + itemExtent : null;
    // Flutter normally creates the first child of every delegate to estimate
    // total extent. Here it is known even before the first child exists.
    if ((extent == 0 && !_clipped) ||
        constraints.scrollOffset + constraints.cacheOrigin > extent ||
        constraints.remainingCacheExtent <= 0 ||
        constraints.scrollOffset + constraints.cacheOrigin >= full) {
      if (firstChild != null) {
        childManager.didStartLayout();
        collectGarbage(childCount, 0);
        childManager.didFinishLayout();
      }
      geometry = SliverGeometry(scrollExtent: extent, maxPaintExtent: extent);
      return;
    }

    super.performLayout();
    if (!_clipped || geometry!.scrollOffsetCorrection != null) return;
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintExtent: calculatePaintOffset(constraints, from: 0, to: extent),
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: extent),
      maxPaintExtent: extent,
      hasVisualOverflow: true,
      hitTestExtent: 0,
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_clipped) super.visitChildrenForSemantics(visitor);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_clipped) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTWH(0, 0, constraints.crossAxisExtent, geometry!.paintExtent),
      super.paint,
      oldLayer: layer as ClipRectLayer?,
    );
  }
}
