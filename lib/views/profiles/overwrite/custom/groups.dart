import 'dart:async';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart' hide FileInfo;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/proxy_providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'glass.dart';
import '../renewal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

import 'icon.dart';
import 'proxies.dart';
import 'widgets.dart';

part 'group_editor.dart';

class CustomProxyGroupsView extends ConsumerStatefulWidget {
  final int profileId;

  const CustomProxyGroupsView(this.profileId, {super.key});

  @override
  ConsumerState createState() => _CustomProxyGroupsViewState();
}

class _CustomProxyGroupsViewState extends ConsumerState<CustomProxyGroupsView> {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final nextIndex = oldIndex < newIndex ? newIndex + 1 : newIndex;
    ref
        .read(proxyGroupsProvider(widget.profileId).notifier)
        .order(oldIndex, nextIndex);
  }

  void _handleEditProxyGroup(
    BuildContext context,
    ProxyGroup proxyGroup,
    int index,
  ) {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: true,
        backgroundColor: Colors.transparent,
        maxWidth: double.maxFinite,
      ),
      builder: (context) {
        return ProfileIdProvider(
          profileId: widget.profileId,
          child: ProviderScope(
            overrides: [
              proxyGroupProvider.overrideWithBuild((_, _) => proxyGroup),
            ],
            child: const AddOrEditProxyGroupNestedSheet(),
          ),
        );
      },
    );
  }

  void _handleAdd() {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: true,
        backgroundColor: Colors.transparent,
        maxWidth: double.maxFinite,
      ),
      builder: (context) {
        return ProfileIdProvider(
          profileId: widget.profileId,
          child: ProviderScope(
            overrides: [
              proxyGroupProvider.overrideWithBuild(
                (_, _) => const ProxyGroup(
                  id: -1,
                  name: '',
                  type: GroupType.Selector,
                ),
              ),
            ],
            child: const AddOrEditProxyGroupNestedSheet(),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final proxyGroups = ref
        .watch(
          customOverwriteDateProvider(
            widget.profileId,
          ).select((state) => VM(state.proxyGroups)),
        )
        .a;
    return CommonScaffold(
      backgroundColor: SurgeTheme.of(context).background,
      title: appLocalizations.proxyGroup,
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.add,
          tooltip: appLocalizations.add,
          onPressed: _handleAdd,
        ),
      ],
      body: proxyGroups.isEmpty
          ? overwriteEmpty(
              appLocalizations.proxyGroupEmpty,
              icon: SurgeIcons.proxyGroup,
            )
          : proxyGroups.isEmpty
          ? NullStatus(
              emptyIcon: SurgeIcons.proxyGroup,
              label: appLocalizations.proxyGroupEmpty,
            )
          : CommonScrollBar(
              controller: _scrollController,
              child: ReorderableListView.builder(
                scrollController: _scrollController,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                ).copyWith(bottom: 24),
                itemBuilder: (context, index) {
                  final proxyGroup = proxyGroups[index];
                  return _ProxyGroupItem(
                    key: ValueKey(proxyGroup.id),
                    profileId: widget.profileId,
                    proxyGroup: proxyGroup,
                    total: proxyGroups.length,

                    index: index,
                    onPressed: () {
                      _handleEditProxyGroup(context, proxyGroup, index);
                    },
                  );
                },
                proxyDecorator: (child, index, animation) {
                  final proxyGroup = proxyGroups[index];
                  return commonProxyDecorator(
                    _ProxyGroupItem(
                      key: ValueKey(proxyGroup.id),
                      profileId: widget.profileId,
                      proxyGroup: proxyGroup,
                      total: proxyGroups.length,

                      index: index,
                      onPressed: () {
                        _handleEditProxyGroup(context, proxyGroup, index);
                      },
                    ),
                    index,
                    animation,
                  );
                },
                itemCount: proxyGroups.length,
                itemExtent: null,
                onReorderItem: (oldIndex, newIndex) {
                  _handleReorder(oldIndex, newIndex);
                },
              ),
            ),
    );
  }
}

class _ProxyGroupItem extends ConsumerWidget {
  final int profileId;
  final ProxyGroup proxyGroup;
  final int index;
  final int total;
  final VoidCallback onPressed;

  const _ProxyGroupItem({
    super.key,
    required this.profileId,
    required this.proxyGroup,

    required this.index,
    required this.total,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final isValid = ref.watch(
      customOverwriteGroupIsValidProvider(profileId, proxyGroup),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: OverwriteRow(
        index: index,
        count: total,
        name: proxyGroup.name,
        kind: [
          proxyGroup.type.name,
          if (proxyGroup.hidden == true)
            overwriteCopy(context, '已隐藏', 'Hidden'),
        ].join(' · '),
        icon: SizedBox.square(
          dimension: 26,
          child: IconTheme.merge(
            data: const IconThemeData(size: 26),
            child: CommonTargetIcon(src: proxyGroup.icon ?? ''),
          ),
        ),
        warning: isValid ? null : appLocalizations.proxyGroupDetectedAbnormal,
        onTap: onPressed,
        trailing: ReorderableDelayedDragStartListener(
          index: index,
          child: Container(
            width: 46,
            height: 48,
            color: Colors.transparent,
            alignment: Alignment.center,
            child: SlIcon(
              SurgeIcons.reorderGrip,
              size: 20,
              color: SurgeTheme.of(context).textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

bool _handleSaveProxyGroup(BuildContext context, WidgetRef ref) {
  final appLocalizations = context.appLocalizations;
  final proxyGroup = ref.read(proxyGroupProvider);
  if (proxyGroup.name.isEmpty) {
    globalState.showMessage(
      message: TextSpan(text: appLocalizations.proxyGroupNameEmpty),
      cancelable: false,
    );
    return false;
  }
  final profileId = ProfileIdProvider.of(context)!.profileId;
  final ProxyGroup newProxyGroup;
  if (proxyGroup.id == -1) {
    newProxyGroup = proxyGroup.copyWith(id: snowflake.id);
  } else {
    newProxyGroup = proxyGroup;
  }
  final isRepeat = ref
      .read(proxyGroupsProvider(profileId).notifier)
      .put(newProxyGroup);
  if (isRepeat == false) {
    globalState.showMessage(
      message: TextSpan(text: appLocalizations.proxyGroupNameDuplicate),
      cancelable: false,
    );
    return false;
  } else {
    return true;
  }
}

class AddOrEditProxyGroupNestedSheet extends ConsumerStatefulWidget {
  const AddOrEditProxyGroupNestedSheet({super.key});

  @override
  ConsumerState<AddOrEditProxyGroupNestedSheet> createState() =>
      _AddOrEditProxyGroupNestedSheetState();
}

class _AddOrEditProxyGroupNestedSheetState
    extends ConsumerState<AddOrEditProxyGroupNestedSheet> {
  final GlobalKey<NavigatorState> _nestedNavigatorKey = GlobalKey();
  late final ProxyGroup _originProxyGroup;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _originProxyGroup = ref.read(proxyGroupProvider);
    });
  }

  Future<void> _handleClose() async {
    final state = _nestedNavigatorKey.currentState;
    if (state != null && state.canPop()) {
      final res = await globalState.showMessage(
        message: TextSpan(text: currentAppLocalizations.confirmExitWindow),
      );
      if (res != true) {
        return;
      }
    }
    if (context.mounted) {
      _handleExit();
    }
  }

  Future<void> _handleExit() async {
    final proxyGroup = ref.read(proxyGroupProvider);
    if (_originProxyGroup == proxyGroup) {
      Navigator.of(context).pop();
      return;
    }
    final res = await globalState.showMessage(
      message: TextSpan(text: currentAppLocalizations.dataChangedSave),
    );
    if (!mounted) {
      return;
    }
    if (res != true) {
      Navigator.of(context).pop();
      return;
    }
    if (_handleSaveProxyGroup(context, ref)) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handlePop() async {
    final state = _nestedNavigatorKey.currentState;
    if (state != null && state.canPop()) {
      await state.maybePop();
    } else {
      _handleExit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final nestedNavigator = Navigator(
      key: _nestedNavigatorKey,
      onGenerateInitialRoutes: (navigator, initialRoute) {
        return [
          PagedSheetRoute(
            builder: (context) {
              return const _EditProxyGroupView();
            },
          ),
        ];
      },
    );
    final sheetProvider = SheetProvider.of(context);
    final glass = sheetProvider?.type == SheetType.bottomSheet;
    final fillColor = sheetProvider?.type == SheetType.bottomSheet
        ? SurgeTheme.of(context).elevatedCard
        : SurgeTheme.of(context).card;
    return CommonPopScope(
      onPop: (_) async {
        _handlePop();
        return false;
      },
      child: sheetProvider!.copyWith(
        nestedNavigatorPop: ([data]) {
          Navigator.of(context).pop(data);
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () async {
                  _handleClose();
                },
              ),
            ),
            SizedBox(
              width: sheetProvider.type == SheetType.sideSheet ? 400 : null,
              child: SheetViewport(
                child: PagedSheetRouteTheme(
                  data: const PagedSheetRouteThemeData(
                    transitionsBuilder: fadeAndSlideTransition,
                    transitionDuration: SurgeMotion.container,
                  ),
                  child: PagedSheet(
                    decoration: glass
                        ? overwriteDecoration(fillColor)
                        : MaterialSheetDecoration(
                            size: SheetSize.stretch,
                            color: fillColor,
                            borderRadius:
                                sheetProvider.type == SheetType.bottomSheet
                                ? const BorderRadius.vertical(
                                    top: Radius.circular(28),
                                  )
                                : BorderRadius.zero,
                            clipBehavior: Clip.antiAlias,
                          ),
                    navigator: glass
                        ? OverwriteGlass(
                            close: _handleClose,
                            child: nestedNavigator,
                          )
                        : nestedNavigator,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
