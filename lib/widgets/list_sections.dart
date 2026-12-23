part of 'list.dart';

class ListHeader extends StatelessWidget {
  final String title;
  final String? subTitle;
  final List<Widget> actions;
  final EdgeInsets? padding;
  final double? space;

  const ListHeader({
    super.key,
    required this.title,
    this.subTitle,
    this.padding,
    List<Widget>? actions,
    this.space,
  }) : actions = actions ?? const [];

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final effectivePadding =
        padding ?? const EdgeInsets.fromLTRB(20, 14, 16, 8);
    return Padding(
      padding: effectivePadding,
      child: Row(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  style: context.typography.sectionTitle.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
                if (subTitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subTitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.supporting.copyWith(
                      color: surge.textSecondary.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [...genActions(actions, space: space)],
            ),
          ],
        ],
      ),
    );
  }
}

List<Widget> generateSection({
  String? title,
  required Iterable<Widget> items,
  List<Widget>? actions,
  bool isFirst = false,
  bool separated = true,
}) {
  final genItems = separated
      ? items.separated(const Divider(height: 0))
      : items;
  return [
    if (items.isNotEmpty && title != null)
      ListHeader(
        title: title,
        actions: actions,
        padding: isFirst
            ? listHeaderPadding.copyWith(top: 8)
            : listHeaderPadding,
      ),
    ...genItems,
  ];
}

Widget generateSectionV2({
  String? title,
  required Iterable<Widget> items,
  List<Widget>? actions,
  bool separated = true,
}) {
  final children = items.toList();
  return SurgeSection(
    title: children.isNotEmpty ? title : null,
    actions: actions ?? const [],
    showDividers: separated,
    children: children,
  );
}

Widget generateSectionV3({
  String? title,
  required Iterable<Widget> items,
  List<Widget>? actions,
}) {
  final genItems = items.mapIndexed<Widget>((index, item) {
    final position = ItemPosition.get(index, items.length);
    if (position != ItemPosition.middle) {
      return ItemPositionProvider(position: position, child: item);
    }
    return item;
  });
  return Column(
    children: [
      if (items.isNotEmpty && title != null)
        ListHeader(title: title, actions: actions),
      Column(children: [...genItems]),
    ],
  );
}

List<Widget> generateInfoSection({
  required Info info,
  required Iterable<Widget> items,
  List<Widget>? actions,
  bool separated = true,
}) {
  final genItems = separated
      ? items.separated(const Divider(height: 0))
      : items;
  return [
    if (items.isNotEmpty) InfoHeader(info: info, actions: actions),
    ...genItems,
  ];
}

Widget generateListView(List<Widget> items) {
  return Builder(
    builder: (context) {
      final surge = SurgeTheme.of(context);
      return ColoredBox(
        color: surge.background,
        child: ListView(
          padding: EdgeInsets.only(
            top: 12,
            bottom: 32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [SurgeSection(showDividers: true, children: items)],
        ),
      );
    },
  );
}

class DecorationListItem extends StatelessWidget {
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool? isSelected;
  final double? horizontalTitleGap;
  final EdgeInsetsGeometry? contentPadding;
  final VoidCallback? onPressed;
  final double? minVerticalPadding;
  final bool invalid;

  const DecorationListItem({
    super.key,
    this.contentPadding,
    required this.title,
    this.leading,
    this.trailing,
    this.subtitle,
    this.isSelected,
    this.onPressed,
    this.horizontalTitleGap,
    this.minVerticalPadding,
    this.invalid = false,
  });

  @override
  Widget build(BuildContext context) {
    final proxyDecorator =
        ProxyDecoratorProvider.of(context)?.isProxyDecorator ?? false;
    final position = ItemPositionProvider.of(context)?.position;
    final isStart = [
      ItemPosition.start,
      ItemPosition.startAndEnd,
    ].contains(position);
    final isEnd = [
      ItemPosition.end,
      ItemPosition.startAndEnd,
    ].contains(position);
    final borderRadius = BorderRadius.vertical(
      top: isStart ? const Radius.circular(24) : Radius.zero,
      bottom: isEnd ? const Radius.circular(24) : Radius.zero,
    );
    return _SurgeSelectableListTile(
      title: title,
      subtitle: subtitle,
      leading: leading,
      trailing: trailing,
      isSelected: isSelected,
      invalid: invalid,
      horizontalTitleGap: horizontalTitleGap,
      contentPadding:
          contentPadding ?? const EdgeInsets.only(right: 16, left: 16),
      minVerticalPadding: minVerticalPadding ?? 6,
      minTileHeight: 54,
      borderRadius: borderRadius,
      showDivider: !invalid && proxyDecorator != true && !isEnd,
      onPressed: proxyDecorator ? null : onPressed,
    );
  }
}

class _SurgeSelectableListTile extends StatelessWidget {
  const _SurgeSelectableListTile({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.isSelected,
    this.invalid = false,
    this.horizontalTitleGap,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 16),
    this.minVerticalPadding = 6,
    this.minTileHeight = 54,
    this.borderRadius = BorderRadius.zero,
    this.showDivider = false,
    this.onPressed,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool? isSelected;
  final bool invalid;
  final double? horizontalTitleGap;
  final EdgeInsetsGeometry contentPadding;
  final double minVerticalPadding;
  final double minTileHeight;
  final BorderRadius borderRadius;
  final bool showDivider;
  final VoidCallback? onPressed;

  Color _backgroundColor(SurgeTheme surge) {
    if (invalid) {
      return surge.red.withValues(alpha: 0.12);
    }
    if (isSelected == true) {
      return surge.selectedFill;
    }
    return surge.card;
  }

  BorderSide _borderSide(SurgeTheme surge) {
    if (invalid) {
      return BorderSide(color: surge.red.withValues(alpha: 0.65), width: 0.7);
    }
    if (isSelected == true) {
      return BorderSide(
        color: surge.primary.withValues(alpha: 0.42),
        width: 0.7,
      );
    }
    return BorderSide.none;
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgePressable(
      onTap: onPressed,
      borderRadius: borderRadius,
      scaleFeedback: false,
      overlayInsets: EdgeInsets.symmetric(vertical: surge.spacing.hairline),
      overlayBaseColor: _backgroundColor(surge),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        borderRadius: borderRadius,
        child: Ink(
          decoration: BoxDecoration(
            color: _backgroundColor(surge),
            borderRadius: borderRadius,
            border: _borderSide(surge) == BorderSide.none
                ? null
                : Border.fromBorderSide(_borderSide(surge)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SurgeListItemRow(
                title: title,
                subtitle: subtitle,
                leading: leading,
                trailing: trailing,
                horizontalTitleGap: horizontalTitleGap,
                contentPadding: contentPadding.resolve(
                  Directionality.of(context),
                ),
                minVerticalPadding: minVerticalPadding,
                minTileHeight: minTileHeight,
                titleAlignment: ListTileTitleAlignment.center,
              ),
              if (showDivider)
                Divider(
                  height: 0,
                  indent: 14,
                  endIndent: 14,
                  color: surge.separator,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SelectedDecorationListItem extends StatelessWidget {
  final bool isSelected;
  final bool isEditing;
  final Widget title;
  final Widget? subtitle;
  final VoidCallback onSelected;
  final VoidCallback onPressed;
  final double? horizontalTitleGap;
  final Widget? leading;
  final bool invalid;
  final double? minVerticalPadding;

  const SelectedDecorationListItem({
    super.key,
    required this.isSelected,
    required this.onSelected,
    this.horizontalTitleGap,
    this.isEditing = false,
    this.invalid = false,
    required this.title,
    required this.onPressed,
    this.minVerticalPadding,
    this.subtitle,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return DecorationListItem(
      title: title,
      minVerticalPadding: minVerticalPadding,
      contentPadding: const EdgeInsets.only(left: 16, right: 0),
      isSelected: isSelected,
      invalid: invalid,
      leading: leading,
      horizontalTitleGap: horizontalTitleGap,
      onPressed: () {
        if (isEditing) {
          onSelected();
          return;
        }
        onPressed();
      },
      subtitle: subtitle,
      trailing: CommonCheckBox(
        value: isSelected,
        isCircle: true,
        onChanged: (_) {
          onSelected();
        },
      ),
    );
  }
}
