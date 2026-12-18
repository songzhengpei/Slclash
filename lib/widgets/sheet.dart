import 'dart:ui';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_bar/sl_app_bar.dart';
import 'app_bar/sl_app_bar_action.dart';
import 'app_bar/sl_app_bar_buttons.dart';
import 'scaffold.dart';
import 'sheet_surface.dart';
import 'side_sheet.dart';
import 'surge/surge_sheet_finish.dart';

@immutable
class SheetProps {
  final double? maxWidth;
  final double? maxHeight;
  final bool isScrollControlled;
  final bool useSafeArea;
  final Color? backgroundColor;
  final bool blur;
  final bool materialPreview;
  final bool nestedPreview;

  const SheetProps({
    this.maxWidth,
    this.maxHeight,
    this.backgroundColor,
    this.useSafeArea = true,
    this.isScrollControlled = false,
    this.blur = true,
    this.materialPreview = false,
    this.nestedPreview = false,
  });
}

@immutable
class ExtendProps {
  final double? maxWidth;
  final bool useSafeArea;
  final bool blur;
  final bool forceFull;

  const ExtendProps({
    this.maxWidth,
    this.useSafeArea = true,
    this.blur = true,
    this.forceFull = false,
  });
}

enum SheetType { page, bottomSheet, sideSheet }

AnimationStyle bottomSheetAnimationStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : const AnimationStyle(
        duration: SurgeMotion.sheetEnter,
        reverseDuration: SurgeMotion.sheetExit,
      );

Color? previewSheetBarrier(BuildContext context, {bool nested = false}) =>
    sheetBarrierColor(currentSheetFinish, Theme.of(context).brightness, nested);

Future<T?> showSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  SheetProps props = const SheetProps(),
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final isMobile = globalState.container.read(isMobileViewProvider);
  final preview =
      isMobile &&
      props.materialPreview &&
      currentSheetFinish != SheetFinish.original;
  final barrier = preview
      ? previewSheetBarrier(context, nested: props.nestedPreview)
      : null;
  final Future<T?> route = switch (isMobile) {
    true => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: props.isScrollControlled,
      builder: (_) {
        return SheetProvider(
          type: SheetType.bottomSheet,
          child: builder(context),
        );
      },
      backgroundColor: preview ? Colors.transparent : props.backgroundColor,
      elevation: preview ? 0 : null,
      barrierColor:
          barrier ??
          Colors.black.withValues(alpha: SurgeMotion.modalBarrierOpacity),
      sheetAnimationStyle: bottomSheetAnimationStyle(context),
      showDragHandle: false,
      useSafeArea: props.useSafeArea,
    ),
    false => showModalSideSheet<T>(
      useSafeArea: props.useSafeArea,
      isScrollControlled: props.isScrollControlled,
      context: context,
      backgroundColor: props.backgroundColor,
      constraints: BoxConstraints(maxWidth: props.maxWidth ?? 360),
      filter: props.blur ? commonFilter : null,
      builder: (_) {
        return SheetProvider(
          type: SheetType.sideSheet,
          child: builder(context),
        );
      },
    ),
  };
  final result = await route;
  FocusManager.instance.primaryFocus?.unfocus();
  return result;
}

Future<T?> showExtend<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  ExtendProps props = const ExtendProps(),
}) {
  final isMobile = globalState.container.read(isMobileViewProvider);
  return switch (isMobile || props.forceFull) {
    true => BaseNavigator.push(
      context,
      SheetProvider(type: SheetType.page, child: builder(context)),
    ),
    false => showModalSideSheet<T>(
      useSafeArea: props.useSafeArea,
      context: context,
      constraints: BoxConstraints(maxWidth: props.maxWidth ?? 360),
      filter: props.blur ? commonFilter : null,
      builder: (context) {
        return SheetProvider(
          type: SheetType.sideSheet,
          child: builder(context),
        );
      },
    ),
  };
}

class AdaptiveSheetScaffold extends StatefulWidget {
  final Widget body;
  final String title;
  final bool sheetTransparentToolBar;
  final bool materialPreview;
  final List<SlAppBarAction> appBarActions;
  final VoidCallback? backAction;
  final VoidCallback? nestedGlassClose;
  final Color? surfaceColor;

  const AdaptiveSheetScaffold({
    super.key,
    required this.body,
    required this.title,
    this.sheetTransparentToolBar = false,
    this.materialPreview = false,
    this.appBarActions = const [],
    this.backAction,
    this.nestedGlassClose,
    this.surfaceColor,
  });

  @override
  State<AdaptiveSheetScaffold> createState() => _AdaptiveSheetScaffoldState();
}

class _AdaptiveSheetScaffoldState extends State<AdaptiveSheetScaffold> {
  final _isScrolledController = ValueNotifier<bool>(false);

  void _validateRuntime() {
    if (widget.appBarActions.length > 1) {
      throw FlutterError(
        'AdaptiveSheetScaffold supports at most one semantic app bar action.',
      );
    }
  }

  IconData get backIconData {
    if (kIsWeb) return SurgeIcons.back;
    switch (Theme.of(context).platform) {
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return SurgeIcons.back;
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return SurgeIcons.back;
    }
  }

  @override
  void didUpdateWidget(covariant AdaptiveSheetScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backAction != widget.backAction) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _isScrolledController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _validateRuntime();
    final sheetProvider = SheetProvider.of(context);
    final nestedNavigatorPop = sheetProvider?.nestedNavigatorPop;
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    final type = sheetProvider?.type ?? SheetType.page;
    final backgroundColor =
        widget.surfaceColor ??
        (type == SheetType.bottomSheet
            ? context.colorScheme.surfaceContainerLow
            : context.colorScheme.surface);
    final useCloseIcon =
        type != SheetType.page &&
        (nestedNavigatorPop != null && route?.impliesAppBarDismissal == false ||
            nestedNavigatorPop == null);

    final AppBar appBar = _buildSemanticAppBar(
      type: type,
      backgroundColor: backgroundColor,
      useCloseIcon: useCloseIcon,
      route: route,
    );

    if (type == SheetType.bottomSheet) {
      final finish = widget.materialPreview && !widget.sheetTransparentToolBar
          ? currentSheetFinish
          : SheetFinish.original;
      final handle = context.colorScheme.onSurfaceVariant;
      const handleSize = Size(28, 4);
      final sheetAppBar = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              alignment: Alignment.center,
              height: handleSize.height,
              width: handleSize.width,
              decoration: ShapeDecoration(
                color: finish == SheetFinish.original
                    ? handle
                    : handle.withValues(alpha: 0.72),
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(handleSize.height / 2),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: appBar,
          ),
          const SizedBox(height: 6),
        ],
      );
      if (widget.nestedGlassClose != null) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              sheetAppBar,
              Flexible(child: widget.body),
            ],
          ),
        );
      }
      if (finish != SheetFinish.original) {
        return SheetSurface(
          finish: finish,
          color: backgroundColor,
          header: sheetAppBar,
          body: widget.body,
        );
      }
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: ColoredBox(
          color: backgroundColor,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!widget.sheetTransparentToolBar) ...[
                sheetAppBar,
                Flexible(child: widget.body),
              ] else ...[
                Flexible(
                  child: Stack(
                    children: [
                      NotificationListener<ScrollNotification>(
                        child: widget.body,
                        onNotification: (notification) {
                          if (notification is ScrollUpdateNotification) {
                            final pixels = notification.metrics.pixels;
                            _isScrolledController.value = pixels > 6;
                          }
                          return false;
                        },
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: ValueListenableBuilder(
                          valueListenable: _isScrolledController,
                          builder: (_, isScrolled, child) {
                            return ClipRRect(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(28),
                              ),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(
                                  sigmaX: 12.0,
                                  sigmaY: 12.0,
                                ),
                                child: ColoredBox(
                                  color: isScrolled
                                      ? backgroundColor.opacity60
                                      : backgroundColor,
                                  child: child!,
                                ),
                              ),
                            );
                          },
                          child: sheetAppBar,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(
                height:
                    MediaQuery.viewInsetsOf(context).bottom +
                    MediaQuery.paddingOf(context).bottom,
              ),
            ],
          ),
        ),
      );
    }
    return CommonScaffold(appBar: appBar, body: widget.body);
  }

  AppBar _buildSemanticAppBar({
    required SheetType type,
    required Color backgroundColor,
    required bool useCloseIcon,
    required ModalRoute<dynamic>? route,
  }) {
    final materialLocalizations = MaterialLocalizations.of(context);

    Widget? leading;
    VoidCallback? leadingOnPressed;
    if (type != SheetType.page) {
      if (useCloseIcon) {
        leadingOnPressed = widget.nestedGlassClose ?? context.safeNestedPop;
        leading = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: type == SheetType.bottomSheet
              ? SoftOsSheetActionTemplate(
                  surfaceColor: backgroundColor,
                  child: SoftOsActionButton(
                    icon: SurgeIcons.close,
                    tooltip: materialLocalizations.closeButtonTooltip,
                    onPressed: leadingOnPressed,
                    compact: true,
                  ),
                )
              : SlAppBarIconButton(
                  icon: SurgeIcons.close,
                  tooltip: materialLocalizations.closeButtonTooltip,
                  onPressed: leadingOnPressed,
                ),
        );
      } else {
        leadingOnPressed =
            widget.backAction ??
            () {
              Navigator.of(context).pop();
            };
        leading = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: widget.nestedGlassClose == null
              ? SlAppBarIconButton(
                  icon: backIconData,
                  tooltip: materialLocalizations.backButtonTooltip,
                  onPressed: leadingOnPressed,
                )
              : SoftOsSheetActionTemplate(
                  surfaceColor: backgroundColor,
                  child: SoftOsActionButton(
                    icon: backIconData,
                    tooltip: materialLocalizations.backButtonTooltip,
                    onPressed: leadingOnPressed,
                    compact: true,
                  ),
                ),
        );
      }
    } else if (route?.impliesAppBarDismissal == true) {
      leadingOnPressed =
          widget.backAction ??
          () {
            Navigator.of(context).maybePop();
          };
      leading = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SlAppBarIconButton(
          icon: backIconData,
          tooltip: materialLocalizations.backButtonTooltip,
          onPressed: leadingOnPressed,
        ),
      );
    }

    final rawTrailing = widget.appBarActions.isNotEmpty
        ? SlAppBarActionsRenderer(
            actions: widget.appBarActions,
            softOs: type == SheetType.bottomSheet,
          )
        : null;
    final trailing = rawTrailing != null && type == SheetType.bottomSheet
        ? SoftOsSheetActionTemplate(
            surfaceColor: backgroundColor,
            child: rawTrailing,
          )
        : rawTrailing;

    final reserveSlots = leading != null || trailing != null;
    const slotWidth = 72.0;
    final effectiveSlotWidth = reserveSlots ? slotWidth : 0.0;

    return AppBar(
      backgroundColor: backgroundColor,
      forceMaterialTransparency: type == SheetType.bottomSheet,
      automaticallyImplyLeading: false,
      centerTitle: true,
      toolbarHeight: type == SheetType.bottomSheet ? 48 : null,
      titleTextStyle: context.typography.sheetTitle.copyWith(
        color: SurgeTheme.of(context).textPrimary,
      ),
      title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      leading: reserveSlots
          ? Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(
                  left: type == SheetType.bottomSheet ? 6 : 0,
                ),
                child: leading ?? const SizedBox.shrink(),
              ),
            )
          : null,
      leadingWidth: effectiveSlotWidth,
      actions: [
        if (reserveSlots)
          SizedBox(
            width: effectiveSlotWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(
                  right: type == SheetType.bottomSheet ? 6 : 0,
                ),
                child: trailing ?? const SizedBox.shrink(),
              ),
            ),
          ),
      ],
    );
  }
}
