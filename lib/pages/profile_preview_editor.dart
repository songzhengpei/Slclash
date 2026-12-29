part of 'editor.dart';

Map<String, TextStyle> _previewSyntax(BuildContext context) {
  final surge = SurgeTheme.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final palette = dark ? atomOneDarkTheme : atomOneLightTheme;
  return {
    for (final entry in palette.entries)
      entry.key: entry.value.color == null
          ? entry.value
          : entry.value.copyWith(
              color: Color.lerp(
                entry.value.color,
                surge.textPrimary,
                dark ? .12 : .24,
              ),
            ),
    'root': TextStyle(color: surge.textPrimary),
    'comment': palette['comment']!.copyWith(color: surge.textSecondary),
  };
}

class _ProfilePreviewEditor extends StatelessWidget {
  const _ProfilePreviewEditor({
    required this.title,
    required this.content,
    required this.error,
    required this.retry,
    required this.controller,
    required this.wordWrap,
    required this.zoom,
    required this.onToggleWrap,
    required this.onZoomChanged,
    required this.editor,
  });

  final String title;
  final String? content;
  final String? error;
  final VoidCallback? retry;
  final CodeFindController controller;
  final bool wordWrap;
  final double zoom;
  final VoidCallback onToggleWrap;
  final ValueChanged<double> onZoomChanged;
  final Widget editor;

  void _close() {
    controller.findInputFocusNode.unfocus();
    controller.close();
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final material = MaterialLocalizations.of(context);
    final ready = content?.isNotEmpty == true;
    final action = context.appLocalizations.search;
    return ValueListenableBuilder(
      valueListenable: controller,
      child: ready ? editor : _status(context, zh),
      builder: (context, value, child) {
        final searching = value != null;
        return CommonPopScope(
          onPop: searching
              ? (_) {
                  _close();
                  return false;
                }
              : null,
          child: CommonScaffold(
            backgroundColor: surge.card,
            appBar: AppBar(
              backgroundColor: surge.background,
              surfaceTintColor: Colors.transparent,
              centerTitle: false,
              titleSpacing: 4,
              leading: SlAppBarIconButton(
                icon: SurgeIcons.back,
                tooltip: material.backButtonTooltip,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: searching
                  ? TextField(
                      controller: controller.findInputController,
                      focusNode: controller.findInputFocusNode,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) {
                        if (value.result != null) controller.nextMatch();
                        controller.findInputFocusNode.requestFocus();
                      },
                      style: context.typography.rowTitle,
                      decoration: InputDecoration(
                        hintText: action,
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width - 130,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.typography.featuredTitle.copyWith(
                                color: surge.textPrimary,
                              ),
                            ),
                            Text(
                              zh ? 'YAML · 只读' : 'YAML · Read only',
                              style: context.typography.compactDescription
                                  .copyWith(color: surge.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
              actions: [
                if (ready)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: ManagementButton(
                      tooltip: searching ? material.closeButtonTooltip : action,
                      onTap: searching ? _close : controller.findMode,
                      icon: Container(
                        width: 38,
                        height: 38,
                        decoration: managementSurfaceDecoration(context),
                        child: SlIcon(
                          searching ? SurgeIcons.close : SurgeIcons.search,
                          size: 20,
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            body: Column(
              children: [
                if (searching) _options(context, value, zh),
                if (ready)
                  ColoredBox(
                    color: surge.background,
                    child: YamlViewportBar(
                      wordWrap: wordWrap,
                      zoom: zoom,
                      onToggleWrap: onToggleWrap,
                      onZoomOut: zoom <= minYamlZoom + 0.01
                          ? null
                          : () => onZoomChanged(zoom - 0.15),
                      onZoomIn: zoom >= maxYamlZoom - 0.01
                          ? null
                          : () => onZoomChanged(zoom + 0.15),
                      onResetZoom: () => onZoomChanged(1.0),
                    ),
                  ),
                Divider(
                  height: surge.spacing.hairline,
                  thickness: surge.spacing.hairline,
                  color: surge.separator,
                ),
                Expanded(child: child!),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _options(BuildContext context, CodeFindValue value, bool zh) {
    final surge = SurgeTheme.of(context);
    final result = value.result;
    Widget toggle(
      String text,
      String label,
      bool selected,
      VoidCallback onTap,
    ) {
      return Semantics(
        selected: selected,
        child: ManagementButton(
          tooltip: label,
          onTap: onTap,
          icon: Container(
            width: 38,
            height: 32,
            alignment: Alignment.center,
            decoration: selected ? managementSurfaceDecoration(context) : null,
            child: Text(
              text,
              style: context.typography.controlLabel.copyWith(
                color: selected ? surge.textPrimary : surge.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: surge.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            toggle(
              'Aa',
              zh ? '区分大小写' : 'Match case',
              value.option.caseSensitive,
              controller.toggleCaseSensitive,
            ),
            toggle(
              '.*',
              zh ? '正则表达式' : 'Regular expression',
              value.option.regex,
              controller.toggleRegex,
            ),
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    result == null
                        ? '0/0'
                        : '${result.index + 1}/${result.matches.length}',
                    style: context.typography.detailLabel.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: zh ? '上一处' : 'Previous match',
              onPressed: result == null ? null : controller.previousMatch,
              icon: const SlIcon(SurgeIcons.arrowUp, size: 18),
            ),
            IconButton(
              tooltip: zh ? '下一处' : 'Next match',
              onPressed: result == null ? null : controller.nextMatch,
              icon: const SlIcon(SurgeIcons.arrowDown, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(BuildContext context, bool zh) {
    final surge = SurgeTheme.of(context);
    final label = retry == null
        ? (zh ? '正在生成预览' : 'Generating preview')
        : content == null
        ? (zh ? '无法生成预览' : 'Preview unavailable')
        : (zh ? '配置为空' : 'Empty configuration');
    final retryLabel = zh ? '重试' : 'Retry';
    final progress = SizedBox.square(
      dimension: 22,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: surge.textSecondary,
      ),
    );
    return NullStatus(
      label: label,
      description: retry != null && content == null ? error : null,
      symbol: retry == null ? progress : null,
      emptyIcon: content == null
          ? SurgeIcons.errorOutline
          : SurgeIcons.profileFile,
      action: retry == null
          ? null
          : EmptyStatusAction(
              label: retryLabel,
              icon: SurgeIcons.refresh,
              onPressed: retry!,
            ),
    );
  }
}
