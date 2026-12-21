import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/plugins/phase4_perf.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:fl_clash/widgets/surge/surge_nav_timing.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

typedef OnSelected = void Function(int index);

bool _keepFor(NavigationItem item) {
  if (item.label == PageLabel.dashboard &&
      NavigationTrace.enabled &&
      Phase4PerfCommands.dashboardKeepOverride != null) {
    return Phase4PerfCommands.dashboardKeepOverride!;
  }
  return item.keep;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _homePageViewKey = GlobalKey<_HomePageViewState>();
  final _pageProgress = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _pageProgress.dispose();
    super.dispose();
  }

  void _handleToPage(PageLabel pageLabel) {
    globalState.container
        .read(currentPageLabelProvider.notifier)
        .toPage(pageLabel);
  }

  @override
  Widget build(BuildContext context) {
    return HomeBackScopeContainer(
      child: AppSidebarContainer(
        child: ColoredBox(
          color: SurgeTheme.of(context).background,
          child: Consumer(
            builder: (context, ref, child) {
              final surge = SurgeTheme.of(context);
              final state = ref.watch(navigationStateProvider);
              final isMobile = state.viewMode == ViewMode.mobile;
              final navigationItems = state.navigationItems;
              final currentIndex = state.currentIndex;
              final bottomNavigationBar = SurgeBottomNav(
                currentIndex: currentIndex,
                pageProgress: _pageProgress,
                items: navigationItems.map((item) {
                  final (icon, iconOutlined) = SurgeIcons.bottomNavigationPair(
                    item.label,
                  );
                  return SurgeBottomNavItem(
                    icon: icon,
                    iconOutlined: iconOutlined,
                    label: Intl.message(item.label.name),
                  );
                }).toList(),
                onTap: (index) {
                  final pageLabel = navigationItems[index].label;
                  if (index == currentIndex) {
                    _homePageViewKey.currentState?.scrollPageToTop(pageLabel);
                    return;
                  }
                  _handleToPage(pageLabel);
                },
              );
              if (isMobile) {
                final brightness = ThemeData.estimateBrightnessForColor(
                  surge.background,
                );
                final icons = brightness == Brightness.dark
                    ? Brightness.light
                    : Brightness.dark;
                final mobile = AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle(
                    statusBarColor: surge.background,
                    statusBarIconBrightness: icons,
                    statusBarBrightness: brightness,
                    systemNavigationBarColor: surge.background,
                    systemNavigationBarIconBrightness: icons,
                    systemNavigationBarDividerColor: surge.separator,
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: MediaQuery.removePadding(
                          removeTop: false,
                          removeBottom: true,
                          removeLeft: true,
                          removeRight: true,
                          context: context,
                          child: child!,
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: MediaQuery.removePadding(
                          removeTop: true,
                          removeBottom: false,
                          removeLeft: true,
                          removeRight: true,
                          context: context,
                          child: bottomNavigationBar,
                        ),
                      ),
                    ],
                  ),
                );
                return navShapeEnabled
                    ? NavShapeScope(shape: navShape, child: mobile)
                    : mobile;
              } else {
                return child!;
              }
            },
            child: Consumer(
              builder: (_, ref, _) {
                final navigationItems = ref
                    .watch(currentNavigationItemsStateProvider)
                    .value;
                final isMobile = ref.watch(isMobileViewProvider);
                return _HomePageView(
                  key: _homePageViewKey,
                  pageProgress: _pageProgress,
                  navigationItems: navigationItems,
                  pageBuilder: (_, index) {
                    final navigationItem = navigationItems[index];
                    final navigationView = navigationItem.builder(context);
                    final page = isMobile
                        ? navigationView
                        : Navigator(
                            pages: [MaterialPage(child: navigationView)],
                            onDidRemovePage: (_) {},
                          );
                    final keep = _keepFor(navigationItem);
                    return KeepScope(
                      keep: keep,
                      child: NavigationTrace.enabled
                          ? NavigationMountProbe(
                              page: navigationItem.label.name,
                              keepAlive: keep,
                              child: page,
                            )
                          : page,
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _HomePageView extends ConsumerStatefulWidget {
  final ValueNotifier<double?> pageProgress;
  final IndexedWidgetBuilder pageBuilder;
  final List<NavigationItem> navigationItems;

  const _HomePageView({
    super.key,
    required this.pageProgress,
    required this.pageBuilder,
    required this.navigationItems,
  });

  @override
  ConsumerState createState() => _HomePageViewState();
}

class _HomePageViewState extends ConsumerState<_HomePageView> {
  late PageController _pageController;
  int _pageRequest = 0;
  final _pendingResets = <PageLabel>{};
  bool _base = false;
  bool _reduceMotion = false;
  double? _lastPage;
  Duration _lastFrame = Duration.zero;
  double _velocity = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _pageIndex)
      ..addListener(_trackPage);
    Phase4PerfCommands.onReselect = () {
      scrollPageToTop(ref.read(currentPageLabelProvider));
    };
    Phase4PerfCommands.onScrollBy = scrollCurrentPageBy;
    Phase4PerfCommands.onKeepExperiment = () {
      if (mounted) {
        setState(() {});
      }
    };
    ref.listenManual(currentPageLabelProvider, (prev, next) {
      if (prev != next) {
        NavigationTrace.begin(
          source: prev?.name ?? 'none',
          target: next.name,
          kind: 'tab',
        );
        _toPage(next, previous: prev);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _base = NavShapeScope.of(context) == NavShape.base;
    _reduceMotion = _base && MediaQuery.disableAnimationsOf(context);
    if (!_base || _reduceMotion) _stopTracking();
  }

  void _stopTracking() {
    if (_lastPage == null) return;
    _publishPage(null);
    final request = _pageRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _pageRequest || !_pageController.hasClients) {
        return;
      }
      final index = _pageIndex;
      if (index >= 0) _pageController.jumpToPage(index);
    });
  }

  void _trackPage() {
    if (_lastPage != null) _publishPage(_pageController.page);
  }

  void _publishPage(double? page) {
    if (page == null && _lastPage == null) return;
    final frame = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final elapsed = (frame - _lastFrame).inMicroseconds;
    if (page == null || _lastPage == null) {
      _velocity = 0;
    } else if (elapsed > 0 && page != _lastPage) {
      _velocity =
          (page - _lastPage!) * Duration.microsecondsPerSecond / elapsed;
    }
    _lastFrame = frame;
    _lastPage = page;
    if (widget.pageProgress.value == page) return;
    // A change of shape or item count can interrupt a scroll during layout.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.pageProgress.value = _lastPage;
      });
    } else {
      widget.pageProgress.value = page;
    }
  }

  @override
  void didUpdateWidget(covariant _HomePageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigationItems.length != widget.navigationItems.length) {
      _updatePageController();
    }
  }

  int get _pageIndex {
    final pageLabel = ref.read(currentPageLabelProvider);
    return widget.navigationItems.indexWhere((item) => item.label == pageLabel);
  }

  Future<void> _toPage(
    PageLabel pageLabel, {
    PageLabel? previous,
    bool ignoreAnimateTo = false,
  }) async {
    if (!mounted) {
      return;
    }
    final index = widget.navigationItems.indexWhere(
      (item) => item.label == pageLabel,
    );
    if (index == -1) {
      return;
    }
    final request = ++_pageRequest;
    final isAnimateToPage = ref.read(appSettingProvider).isAnimateToPage;
    final isMobile = ref.read(isMobileViewProvider);
    final base = _base && isMobile;
    final shouldAnimate =
        isAnimateToPage && isMobile && !ignoreAnimateTo && !_reduceMotion;
    final page = base && shouldAnimate && _pageController.hasClients
        ? _pageController.page
        : null;
    final timing = page == null
        ? (duration: SurgeMotion.pageEnter, curve: SurgeMotion.stateCurve)
        : SurgeNavTiming.transition(
            index - page,
            velocity: _lastPage == null ? null : _velocity,
          );
    _publishPage(page);
    if (previous != null) {
      if (base && shouldAnimate) {
        // Keep the outgoing list still until the last tap settles.
        _pendingResets.add(previous);
      } else {
        scrollPageToTop(previous, animate: false);
      }
    }
    NavigationTrace.markAnimateStart(
      mode: shouldAnimate ? 'animate' : 'jump',
      durationMs: shouldAnimate ? timing.duration.inMilliseconds : 0,
    );
    if (shouldAnimate) {
      await _pageController.animateToPage(
        index,
        duration: timing.duration,
        curve: timing.curve,
      );
    } else {
      _pageController.jumpToPage(index);
    }
    // Cancelling a driven scroll completes its Future too.
    if (!mounted || request != _pageRequest) return;
    _publishPage(null);
    NavigationTrace.markAnimationComplete();
    for (final page in _pendingResets) {
      if (page != pageLabel) scrollPageToTop(page, animate: false);
    }
    _pendingResets.clear();
    scrollPageToTop(pageLabel);
    NavigationTrace.scheduleComplete();
  }

  void scrollCurrentPageBy(double dy) {
    final pageLabel = ref.read(currentPageLabelProvider);
    final pageContext = GlobalObjectKey(pageLabel).currentContext;
    if (pageContext is! Element) {
      return;
    }
    final visit = collectVerticalScrollPositions(pageContext);
    for (final position in visit.positions) {
      final target = (position.pixels + dy).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((position.pixels - target).abs() < 0.5) {
        continue;
      }
      position.jumpTo(target);
    }
    NavigationTrace.markScrollBy(page: pageLabel.name, dy: dy, visit: visit);
  }

  void scrollPageToTop(PageLabel pageLabel, {bool animate = true}) {
    final request = _pageRequest;
    final isReselect =
        NavigationTrace.enabled && NavigationTrace.activeSeq == null && animate;
    if (isReselect) {
      NavigationTrace.begin(
        source: pageLabel.name,
        target: pageLabel.name,
        kind: 'reselect',
      );
    }
    final kind = NavigationTrace.activeKind;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (animate && request != _pageRequest)) return;
      final pageContext = GlobalObjectKey(pageLabel).currentContext;
      if (pageContext is! Element) {
        if (NavigationTrace.enabled &&
            NavigationTrace.activeSeq != null &&
            animate) {
          NavigationTrace.markScrollAnimationComplete(skipped: true);
          NavigationTrace.scheduleComplete(reason: 'no_scrollables');
        }
        return;
      }
      final visit = collectVerticalScrollPositions(pageContext);
      NavigationTrace.markScrollToTop(
        page: pageLabel.name,
        animate: animate,
        visit: visit,
      );
      final animations = <Future<void>>[];
      for (final position in visit.positions) {
        final target = scrollToTopTarget(position);
        if ((position.pixels - target).abs() < 0.5) {
          continue;
        }
        if (animate && !_reduceMotion) {
          animations.add(
            position.animateTo(
              target,
              duration: SurgeMotion.container,
              curve: SurgeMotion.stateCurve,
            ),
          );
        } else {
          position.jumpTo(target);
        }
      }
      if (!NavigationTrace.enabled || !animate) {
        return;
      }
      if (animations.isEmpty) {
        NavigationTrace.markScrollAnimationComplete(skipped: true);
        if (kind == 'reselect') {
          NavigationTrace.scheduleComplete(reason: 'scroll_noop');
        }
        return;
      }
      Future.wait(animations).then((_) {
        if (!mounted || request != _pageRequest) return;
        NavigationTrace.markScrollAnimationComplete();
        if (kind == 'reselect') {
          NavigationTrace.scheduleComplete(reason: 'scroll_settled');
        }
      });
      if (kind != 'reselect') {
        NavigationTrace.scheduleComplete();
      }
    });
  }

  void _updatePageController() {
    final pageLabel = ref.read(currentPageLabelProvider);
    _toPage(pageLabel, ignoreAnimateTo: true);
  }

  @override
  void dispose() {
    Phase4PerfCommands.onReselect = null;
    Phase4PerfCommands.onScrollBy = null;
    Phase4PerfCommands.onKeepExperiment = null;
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_base) {
      ref.listen(appSettingProvider.select((state) => state.isAnimateToPage), (
        _,
        enabled,
      ) {
        if (!enabled) _stopTracking();
      });
    }
    final itemCount = ref.watch(
      currentNavigationItemsStateProvider.select((state) => state.value.length),
    );
    return PageView.builder(
      controller: _pageController,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        return widget.pageBuilder(context, index);
      },
    );
  }
}

class HomeBackScopeContainer extends ConsumerWidget {
  final Widget child;

  const HomeBackScopeContainer({super.key, required this.child});

  @override
  Widget build(BuildContext context, ref) {
    return CommonPopScope(
      onPop: (context) async {
        final pageLabel = ref.read(currentPageLabelProvider);
        final realContext =
            GlobalObjectKey(pageLabel).currentContext ?? context;
        final canPop = Navigator.canPop(realContext);
        if (canPop) {
          Navigator.of(realContext).pop();
        } else {
          await globalState.container
              .read(systemActionProvider.notifier)
              .handleBackOrExit();
        }
        return false;
      },
      child: child,
    );
  }
}
