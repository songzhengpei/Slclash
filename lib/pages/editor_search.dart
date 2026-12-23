part of 'editor.dart';

class _WriteFind extends StatelessWidget implements PreferredSizeWidget {
  const _WriteFind(this.controller);
  final CodeFindController controller;
  @override
  Size get preferredSize => Size.fromHeight(
    controller.value == null
        ? 0
        : controller.value!.replaceMode
        ? 144
        : 96,
  );

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    if (value == null) return const SizedBox.shrink();
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final result = value.result;
    Widget field(bool replace) => Expanded(
      child: TextField(
        controller: replace
            ? controller.replaceInputController
            : controller.findInputController,
        focusNode: replace
            ? controller.replaceInputFocusNode
            : controller.findInputFocusNode,
        style: context.typography.itemLabel,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: replace
              ? (zh ? '替换为' : 'Replace with')
              : context.appLocalizations.search,
        ),
        onSubmitted: (_) {
          if (result != null) controller.nextMatch();
          controller.findInputFocusNode.requestFocus();
        },
      ),
    );
    Widget button(
      IconData icon,
      String label,
      VoidCallback? action, {
      bool active = false,
    }) => IconButton(
      tooltip: label,
      icon: SlIcon(icon, size: 20),
      onPressed: action,
      style: IconButton.styleFrom(
        backgroundColor: active ? surge.selectedFill : null,
      ),
    );
    return Material(
      color: surge.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  field(false),
                  button(
                    SurgeIcons.textFields,
                    zh ? '区分大小写' : 'Match case',
                    controller.toggleCaseSensitive,
                    active: value.option.caseSensitive,
                  ),
                  button(
                    SurgeIcons.dataObject,
                    zh ? '正则表达式' : 'Regular expression',
                    controller.toggleRegex,
                    active: value.option.regex,
                  ),
                  button(
                    SurgeIcons.close,
                    MaterialLocalizations.of(context).closeButtonTooltip,
                    controller.close,
                  ),
                ],
              ),
            ),
            if (value.replaceMode)
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    field(true),
                    button(
                      SurgeIcons.findReplace,
                      zh ? '替换当前' : 'Replace',
                      result == null ? null : controller.replaceMatch,
                    ),
                    button(
                      SurgeIcons.libraryOutline,
                      zh ? '全部替换' : 'Replace all',
                      result == null ? null : controller.replaceAllMatches,
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  button(
                    value.replaceMode
                        ? SurgeIcons.expandLess
                        : SurgeIcons.expandMore,
                    zh ? '切换替换' : 'Toggle replace',
                    controller.toggleMode,
                  ),
                  Expanded(
                    child: Text(
                      result == null
                          ? context.appLocalizations.none
                          : '${result.index + 1}/${result.matches.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ),
                  button(
                    SurgeIcons.arrowUp,
                    zh ? '上一个' : 'Previous',
                    result == null ? null : controller.previousMatch,
                  ),
                  button(
                    SurgeIcons.arrowDown,
                    zh ? '下一个' : 'Next',
                    result == null ? null : controller.nextMatch,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const double _kDefaultFindPanelHeight = 52;

class FindPanel extends StatelessWidget implements PreferredSizeWidget {
  final CodeFindController controller;
  final bool readOnly;
  final bool isMobileView;
  final double height;

  const FindPanel({
    super.key,
    required this.controller,
    required this.readOnly,
    required this.isMobileView,
  }) : height =
           (isMobileView
               ? _kDefaultFindPanelHeight * 2
               : _kDefaultFindPanelHeight) +
           8;

  @override
  Size get preferredSize =>
      Size(double.infinity, controller.value == null ? 0 : height);

  @override
  Widget build(BuildContext context) {
    if (controller.value == null) {
      return const SizedBox(width: 0, height: 0);
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      margin: const EdgeInsets.only(bottom: 8),
      color: context.colorScheme.surface,
      alignment: Alignment.centerLeft,
      height: height,
      child: _buildFindInputView(context),
    );
  }

  Widget _buildFindInputView(BuildContext context) {
    final CodeFindValue value = controller.value!;
    final String result;
    if (value.result == null) {
      result = context.appLocalizations.none;
    } else {
      result = '${value.result!.index + 1}/${value.result!.matches.length}';
    }
    final bar = CommonMinIconButtonTheme(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!isMobileView) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: _buildFindInput(context, value),
            ),
            const SizedBox(width: 12),
          ],
          Text(result, style: context.textTheme.bodyMedium),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 2,
              children: [
                _buildIconButton(
                  onPressed: value.result == null
                      ? null
                      : () {
                          controller.previousMatch();
                        },
                  icon: SurgeIcons.arrowUp,
                ),
                _buildIconButton(
                  onPressed: value.result == null
                      ? null
                      : () {
                          controller.nextMatch();
                        },
                  icon: SurgeIcons.arrowDown,
                ),
                const SizedBox(width: 2),
                IconButton.filledTonal(
                  onPressed: controller.close,
                  icon: const SlIcon(
                    SurgeIcons.close,
                    size: SurgeIconSize.inline,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (isMobileView) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          bar,
          const SizedBox(height: 12),
          _buildFindInput(context, value),
        ],
      );
    }
    return bar;
  }

  Widget _buildFindInput(BuildContext context, CodeFindValue value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: 8,
      children: [
        Flexible(
          child: _buildTextField(
            context: context,
            onSubmitted: () {
              if (value.result == null) {
                return;
              }
              controller.nextMatch();
              controller.findInputFocusNode.requestFocus();
            },
            controller: controller.findInputController,
            focusNode: controller.findInputFocusNode,
          ),
        ),
        _buildCheckText(
          context: context,
          text: 'Aa',
          isSelected: value.option.caseSensitive,
          onPressed: () {
            controller.toggleCaseSensitive();
          },
        ),
        _buildCheckText(
          context: context,
          text: '.*',
          isSelected: value.option.regex,
          onPressed: () {
            controller.toggleRegex();
          },
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildTextField({
    required BuildContext context,
    required TextEditingController controller,
    required FocusNode focusNode,
    required VoidCallback onSubmitted,
  }) {
    return SizedBox(
      height: globalState.measure.bodyMediumHeight + 8 * 2,
      child: TextField(
        maxLines: 1,
        focusNode: focusNode,
        style: context.textTheme.bodyMedium,
        decoration: surgeInputDecoration(
          context,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onSubmitted: (_) {
          onSubmitted();
        },
        controller: controller,
      ),
    );
  }

  Widget _buildCheckText({
    required BuildContext context,
    required String text,
    required bool isSelected,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: 28,
      height: 28,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: isSelected
            ? IconButton.filledTonal(
                onPressed: onPressed,
                padding: const EdgeInsets.all(2),
                icon: Text(text, style: context.textTheme.bodySmall),
              )
            : IconButton(
                onPressed: onPressed,
                padding: const EdgeInsets.all(2),
                icon: Text(text, style: context.textTheme.bodySmall),
              ),
      ),
    );
  }

  Widget _buildIconButton({required IconData icon, VoidCallback? onPressed}) {
    return IconButton(onPressed: onPressed, icon: SlIcon(icon, size: 16));
  }
}
