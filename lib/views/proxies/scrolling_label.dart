import 'dart:async';

import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

typedef ProxyLabelPlayback = Future<void> Function();

class _QueuedPlayback {
  _QueuedPlayback({
    required this.owner,
    required this.playback,
    required this.stop,
    required this.order,
    required this.ownerKey,
    required this.initial,
  });

  final Object owner;
  final ProxyLabelPlayback playback;
  final VoidCallback stop;
  final int order;
  final String? ownerKey;
  final bool initial;
}

/// Keeps proxy-name motion sparse: one label per page, one finite playback.
class ProxyLabelPlaybackCoordinator {
  Object? _activeOwner;
  VoidCallback? _activeStop;
  var _generation = 0;
  var _initialPlaybackClaimed = false;
  var _pageActive = false;
  var _visit = 0;
  String? _pendingReplayOwnerKey;
  var _flushScheduled = false;
  final _queued = <_QueuedPlayback>[];
  final _selected = <_QueuedPlayback>[];
  _QueuedPlayback? _playingNode;
  bool _scrolling = false;
  final _visitListeners = ObserverList<VoidCallback>();
  final _replayListeners = ObserverList<void Function(String ownerKey)>();

  @visibleForTesting
  bool get hasActivePlayback => _activeOwner != null;

  @visibleForTesting
  int get pageVisit => _visit;

  void addVisitListener(VoidCallback listener) {
    _visitListeners.add(listener);
  }

  void removeVisitListener(VoidCallback listener) {
    _visitListeners.remove(listener);
  }

  void addReplayListener(void Function(String ownerKey) listener) {
    _replayListeners.add(listener);
  }

  void removeReplayListener(void Function(String ownerKey) listener) {
    _replayListeners.remove(listener);
  }

  void setPageActive(bool active) {
    if (_pageActive == active) return;
    _pageActive = active;
    _queued.clear();
    _scrolling = false;
    _flushScheduled = false;
    if (active) {
      _initialPlaybackClaimed = false;
      _pendingReplayOwnerKey = null;
      _visit++;
      for (final listener in List<VoidCallback>.of(_visitListeners)) {
        listener();
      }
    } else {
      _pendingReplayOwnerKey = null;
      cancelActive();
    }
  }

  void setListScrolling(bool scrolling) {
    if (_scrolling == scrolling) return;
    _scrolling = scrolling;
    if (scrolling) {
      final node = _playingNode;
      if (node != null) _selected.add(node);
      _stopActive();
    } else {
      _scheduleFlush();
    }
  }

  /// Lets a specific header replay after expand/collapse, even if it remounts.
  void requestReplayFor(String ownerKey) {
    _pendingReplayOwnerKey = ownerKey;
    for (final listener in List<void Function(String)>.of(_replayListeners)) {
      listener(ownerKey);
    }
  }

  void play({
    required Object owner,
    required ProxyLabelPlayback playback,
    required VoidCallback stop,
    bool initial = false,
    bool selectedNode = false,
    String? ownerKey,
    int order = 0,
  }) {
    if (!_pageActive) return;
    final queued = _QueuedPlayback(
      owner: owner,
      playback: playback,
      stop: stop,
      order: order,
      ownerKey: ownerKey,
      initial: initial,
    );
    if (selectedNode) {
      _selected.removeWhere((entry) => entry.owner == owner);
      _selected.add(queued);
      _scheduleFlush();
      return;
    }
    if (initial ||
        (_pendingReplayOwnerKey != null &&
            ownerKey == _pendingReplayOwnerKey)) {
      _queued.add(queued);
      _scheduleFlush();
      return;
    }
    if (initial && _initialPlaybackClaimed) {
      return;
    }
    _start(queued);
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      _flush();
    });
  }

  void _flush() {
    if (!_pageActive || _scrolling) return;
    if (_selected.isNotEmpty) {
      _queued.clear();
      _initialPlaybackClaimed = true;
      if (_playingNode == null) {
        _selected.sort((a, b) => a.order.compareTo(b.order));
        _start(_selected.removeAt(0), selectedNode: true);
      }
      return;
    }
    if (_queued.isEmpty) return;
    _queued.sort((a, b) => a.order.compareTo(b.order));
    final remaining = List<_QueuedPlayback>.of(_queued);
    _queued.clear();

    _QueuedPlayback? chosen;
    if (_pendingReplayOwnerKey != null) {
      for (final request in remaining) {
        if (request.ownerKey == _pendingReplayOwnerKey) {
          chosen = request;
          _pendingReplayOwnerKey = null;
          break;
        }
      }
    }
    if (chosen == null) {
      if (_initialPlaybackClaimed) return;
      for (final request in remaining) {
        if (request.initial) {
          chosen = request;
          _initialPlaybackClaimed = true;
          break;
        }
      }
    }
    if (chosen == null) return;
    _start(chosen);
  }

  void _start(_QueuedPlayback request, {bool selectedNode = false}) {
    _stopActive();
    _playingNode = selectedNode ? request : null;
    final generation = ++_generation;
    _activeOwner = request.owner;
    _activeStop = request.stop;
    unawaited(
      request.playback().whenComplete(() {
        if (generation != _generation || _activeOwner != request.owner) {
          return;
        }
        _activeOwner = null;
        _activeStop = null;
        _playingNode = null;
        if (_selected.isNotEmpty) _scheduleFlush();
      }),
    );
  }

  void release(Object owner) {
    _selected.removeWhere((entry) => entry.owner == owner);
    _queued.removeWhere((entry) => entry.owner == owner);
    if (_activeOwner != owner) return;
    _stopActive();
    if (_selected.isNotEmpty) _scheduleFlush();
  }

  void cancelActive() {
    _selected.clear();
    _stopActive();
  }

  void _stopActive() {
    _generation++;
    _playingNode = null;
    final stop = _activeStop;
    _activeOwner = null;
    _activeStop = null;
    stop?.call();
  }

  void dispose() {
    _pageActive = false;
    _queued.clear();
    _visitListeners.clear();
    _replayListeners.clear();
    cancelActive();
  }
}

/// A single-line proxy label that reveals overflow once, then becomes idle.
class ScrollingProxyLabel extends StatefulWidget {
  const ScrollingProxyLabel({
    super.key,
    required this.text,
    required this.style,
    required this.coordinator,
    required this.replayToken,
    this.ownerKey,
    this.order = 0,
    this.leading = '',
    this.enableInternalLongPress = true,
    this.selectedNode = false,
    this.overflowLabel,
  });

  final String text;
  final String? ownerKey;
  final int order;
  final String leading;
  final TextStyle style;
  final ProxyLabelPlaybackCoordinator coordinator;

  /// Changing this token replays the label even when its text is unchanged.
  final Object replayToken;
  final bool enableInternalLongPress;
  final bool selectedNode;
  final Widget? overflowLabel;

  @override
  State<ScrollingProxyLabel> createState() => _ScrollingProxyLabelState();
}

class _ScrollingProxyLabelState extends State<ScrollingProxyLabel> {
  static const _startDelay = Duration(milliseconds: 800);
  static const _endPause = Duration(milliseconds: 600);
  static const _minimumTravel = Duration(milliseconds: 900);
  static const _maximumTravel = Duration(seconds: 4);
  static const _pixelsPerSecond = 30.0;
  static const _edgeFadeWidth = 12.0;

  // Each playback starts at the leading edge, including after interruption.
  final _scrollController = ScrollController(keepScrollOffset: false);
  final _tooltipKey = GlobalKey<TooltipState>();
  var _playbackGeneration = 0;
  var _isPlaying = false;
  var _isOverflowing = false;
  var _needsInitialPlayback = true;
  var _needsPriorityPlayback = false;
  var _disposing = false;
  bool _motionEnabled = false;

  String get _displayText => '${widget.leading}${widget.text}';

  @override
  void initState() {
    super.initState();
    widget.coordinator.addVisitListener(_onPageVisit);
    widget.coordinator.addReplayListener(_onReplayRequested);
  }

  void _onPageVisit() {
    if (!mounted || _disposing) return;
    _stopPlayback();
    _needsInitialPlayback = true;
    _needsPriorityPlayback = false;
    setState(() {});
  }

  void _onReplayRequested(String ownerKey) {
    if (!mounted || _disposing || widget.ownerKey != ownerKey) return;
    _stopPlayback();
    _needsPriorityPlayback = true;
    _needsInitialPlayback = false;
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (_motionEnabled && !enabled) widget.coordinator.release(this);
    _motionEnabled = enabled;
  }

  @override
  void didUpdateWidget(covariant ScrollingProxyLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coordinator != widget.coordinator) {
      oldWidget.coordinator.removeVisitListener(_onPageVisit);
      oldWidget.coordinator.removeReplayListener(_onReplayRequested);
      oldWidget.coordinator.release(this);
      widget.coordinator.addVisitListener(_onPageVisit);
      widget.coordinator.addReplayListener(_onReplayRequested);
    }
    if (oldWidget.text != widget.text ||
        oldWidget.leading != widget.leading ||
        oldWidget.replayToken != widget.replayToken ||
        oldWidget.style != widget.style) {
      _stopPlayback();
      _needsPriorityPlayback = true;
    }
  }

  Duration _travelDuration(double extent) {
    final milliseconds = (extent / _pixelsPerSecond * 1000).round();
    return Duration(
      milliseconds: milliseconds.clamp(
        _minimumTravel.inMilliseconds,
        _maximumTravel.inMilliseconds,
      ),
    );
  }

  Future<void> _play() async {
    final generation = ++_playbackGeneration;
    await Future<void>.delayed(_startDelay);
    if (!mounted || !_canContinue(generation) || !_isOverflowing) return;
    // Cached group headers can be mounted without contributing any pixels.
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    final label = context.findRenderObject();
    if (viewport is RenderBox && label is RenderBox) {
      final top = label.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top + label.size.height <= 0 || top >= viewport.size.height) return;
    }
    setState(() => _isPlaying = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!_canContinue(generation) || !_scrollController.hasClients) return;
    final extent = _scrollController.position.maxScrollExtent;
    if (extent <= 0) {
      _finishPlayback(generation);
      return;
    }
    final duration = _travelDuration(extent);
    await _scrollController.animateTo(
      extent,
      duration: duration,
      curve: Curves.linear,
    );
    if (!_canContinue(generation)) return;
    await Future<void>.delayed(_endPause);
    if (!_canContinue(generation)) return;
    await _scrollController.animateTo(
      0,
      duration: duration,
      curve: Curves.linear,
    );
    _finishPlayback(generation);
  }

  bool _canContinue(int generation) {
    return mounted && generation == _playbackGeneration && _motionEnabled;
  }

  void _finishPlayback(int generation) {
    if (!mounted || generation != _playbackGeneration) return;
    setState(() => _isPlaying = false);
  }

  void _stopPlayback() {
    _playbackGeneration++;
    if (!_disposing && mounted && _isPlaying) {
      setState(() => _isPlaying = false);
    }
  }

  void _requestPlayback({required bool initial}) {
    if (!_isOverflowing || !_motionEnabled) {
      return;
    }
    widget.coordinator.play(
      owner: this,
      playback: _play,
      stop: _stopPlayback,
      initial: initial,
      selectedNode: widget.selectedNode,
      ownerKey: widget.ownerKey,
      order: widget.order,
    );
  }

  void _handleLongPress() {
    if (!_isOverflowing) return;
    _tooltipKey.currentState?.ensureTooltipVisible();
    _requestPlayback(initial: false);
  }

  void _schedulePlayback({required bool initial}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _requestPlayback(initial: initial);
    });
  }

  bool _measureOverflow(BoxConstraints constraints) {
    if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
      return false;
    }
    final painter = TextPainter(
      text: buildEmojiTextSpan(_displayText, widget.style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: double.infinity);
    final overflowing = painter.width > constraints.maxWidth + 0.5;
    painter.dispose();
    return overflowing;
  }

  Widget _maybeFadeEdges(Widget child) {
    if (!_isPlaying) return child;
    if (widget.selectedNode) {
      // Only the mask follows the scroll position. The laid-out label and
      // both tap targets stay mounted throughout the trip.
      return ListenableBuilder(
        listenable: _scrollController,
        child: child,
        builder: (_, content) => ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final position = _scrollController.position;
            final fade = (_edgeFadeWidth / bounds.width).clamp(0.0, 0.15);
            Color edge(double hidden) => Colors.white.withValues(
              alpha: (1 - hidden / _edgeFadeWidth).clamp(0.0, 1.0),
            );
            return LinearGradient(
              colors: [
                edge(position.extentBefore),
                Colors.white,
                Colors.white,
                edge(position.extentAfter),
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(bounds);
          },
          child: content,
        ),
      );
    }
    return ShaderMask(
      shaderCallback: (bounds) {
        final fade = bounds.width <= 0
            ? 0.0
            : (_edgeFadeWidth / bounds.width).clamp(0.0, 0.15);
        return LinearGradient(
          colors: const [
            Color(0x00FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, fade, 1 - fade, 1],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final canMeasure =
            constraints.hasBoundedWidth && constraints.maxWidth > 0;
        final overflowing = canMeasure && _measureOverflow(constraints);
        _isOverflowing = overflowing;
        if (canMeasure && !overflowing) {
          _needsInitialPlayback = false;
          _needsPriorityPlayback = false;
        } else if (overflowing && _needsPriorityPlayback) {
          _needsPriorityPlayback = false;
          _needsInitialPlayback = false;
          _schedulePlayback(initial: false);
        } else if (overflowing && _needsInitialPlayback) {
          _needsInitialPlayback = false;
          _schedulePlayback(initial: true);
        }

        final label = _isPlaying
            ? SingleChildScrollView(
                key: const ValueKey('scrolling-proxy-label-active'),
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: EmojiText(
                  _displayText,
                  maxLines: 1,
                  style: widget.style,
                ),
              )
            : overflowing && widget.overflowLabel != null
            ? widget.overflowLabel!
            : EmojiText(
                _displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: widget.style,
              );

        final painted = Semantics(
          label: _displayText,
          excludeSemantics: true,
          child: RepaintBoundary(child: _maybeFadeEdges(label)),
        );

        if (!widget.enableInternalLongPress) {
          return painted;
        }

        return Tooltip(
          key: _tooltipKey,
          message: _displayText,
          preferBelow: false,
          triggerMode: TooltipTriggerMode.manual,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPress: overflowing ? _handleLongPress : null,
            child: painted,
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _disposing = true;
    widget.coordinator.removeVisitListener(_onPageVisit);
    widget.coordinator.removeReplayListener(_onReplayRequested);
    widget.coordinator.release(this);
    _playbackGeneration++;
    _scrollController.dispose();
    super.dispose();
  }
}
