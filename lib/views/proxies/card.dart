import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/views/proxies/proxy_pair_row.dart';
import 'package:fl_clash/views/proxies/proxy_polish.dart';
import 'package:fl_clash/views/proxies/proxy_selected_surface.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProxyCard extends StatelessWidget {
  final String groupName;
  final Proxy proxy;
  final GroupType groupType;
  final ProxyCardType type;
  final String? testUrl;
  final bool isExpanded;
  final ProxyListRowPosition rowPosition;
  final bool showDivider;
  final bool compactColumn;
  final bool trailingColumn;
  final bool renewal;
  final ProxyLabelPlaybackCoordinator? coordinator;
  final int playbackOrder;
  final bool refined;

  const ProxyCard({
    super.key,
    required this.groupName,
    required this.testUrl,
    required this.proxy,
    required this.groupType,
    required this.type,
    this.isExpanded = false,
    this.rowPosition = ProxyListRowPosition.single,
    this.showDivider = false,
    this.compactColumn = false,
    this.trailingColumn = false,
    this.renewal = useR53,
    this.coordinator,
    this.playbackOrder = 0,
    this.refined = proxyRefinementEnabled,
  });

  void _handleTestCurrentDelay() {
    proxyDelayTest(proxy, testUrl);
  }

  void _changeProxy(WidgetRef ref) {
    final group =
        ref.read(groupsProvider).getGroup(groupName) ??
        Group(name: groupName, type: groupType);
    applyProxyGroupMemberTap(group: group, tappedName: proxy.name);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (_, ref, _) {
        final selectedProxyName = ref.watch(
          selectedProxyNameProvider(groupName),
        );
        final isSelected = selectedProxyName == proxy.name;
        final selectedSurface =
            (proxyHierarchyEnabled || compactColumn) && isSelected
            ? proxySelectedSurface(SurgeTheme.of(context))
            : null;
        final resolved = ref.watch(realSelectedProxyStateProvider(proxy.name));
        final fullName = proxyFullDisplayName(
          visibleName: proxy.name,
          resolved: resolved,
        );
        final target =
            compactColumn &&
                resolved.group &&
                resolved.proxyName.isNotEmpty &&
                resolved.proxyName != proxy.name &&
                GroupType.values.any((group) => group.name == proxy.type)
            ? resolved.proxyName
            : null;
        ProxyTrace.noteHotspotBuild('proxy_card');
        final mark = groupType.supportsFixedSelection
            ? _ProxyComputedMark(groupName: groupName, proxy: proxy)
            : null;
        final readout = Consumer(
          builder: (context, ref, child) {
            final delay = ref.watch(
              delayProvider(proxyName: proxy.name, testUrl: testUrl),
            );
            if (proxyPolishEnabled || compactColumn) {
              return ProxyDelayPill(
                compact: compactColumn,
                refined: refined,
                delay: delay,
                selected: isSelected,
                selectedSurface: selectedSurface,
                onTap: _handleTestCurrentDelay,
              );
            }
            return SurgeDelayPill(delay: delay, onTap: _handleTestCurrentDelay);
          },
        );
        return LongPressFullText(
          message: target == null ? fullName : '$fullName · ${proxy.type}',
          child: SurgeSelectableRow(
            key: key,
            selected: isSelected,
            presentation: compactColumn && renewal
                ? SurgeSelectionPresentation.subtle
                : SurgeSelectionPresentation.list,
            selectedSurfaceColor: selectedSurface,
            onTap: () => _changeProxy(ref),
            position: compactColumn
                ? SurgeSelectableRowPosition.middle
                : switch (rowPosition) {
                    ProxyListRowPosition.single =>
                      SurgeSelectableRowPosition.single,
                    ProxyListRowPosition.first =>
                      SurgeSelectableRowPosition.first,
                    ProxyListRowPosition.middle =>
                      SurgeSelectableRowPosition.middle,
                    ProxyListRowPosition.last =>
                      SurgeSelectableRowPosition.last,
                  },
            showBorder: !compactColumn,
            showDivider: !compactColumn && showDivider,
            selectedIndicatorLeft: compactColumn ? 6 : 14,
            dividerInsets: const EdgeInsets.only(left: 32, right: 16),
            dividerOpacity: 0.35,
            child: compactColumn
                ? _ProxyTextBlock(
                    proxy: proxy,
                    type: type,
                    emphasized: selectedSurface != null,
                    renewal: renewal,
                    readout: readout,
                    trailingColumn: trailingColumn,
                    mark: mark,
                    target: target,
                    refined: refined,
                    coordinator: isSelected && refined ? coordinator : null,
                    playbackOrder: playbackOrder,
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(32, 7, 12, 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: _ProxyTextBlock(
                            proxy: proxy,
                            type: type,
                            emphasized: selectedSurface != null,
                            renewal: renewal,
                          ),
                        ),
                        if (mark != null) ...[const SizedBox(width: 8), mark],
                        const SizedBox(width: 12),
                        readout,
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _ProxyTextBlock extends ConsumerWidget {
  const _ProxyTextBlock({
    required this.proxy,
    required this.type,
    required this.emphasized,
    this.readout,
    this.trailingColumn = false,
    this.renewal = false,
    this.mark,
    this.target,
    this.refined = false,
    this.coordinator,
    this.playbackOrder = 0,
  });

  final Proxy proxy;
  final ProxyCardType type;
  final bool emphasized;
  final Widget? readout;
  final bool trailingColumn;
  final bool renewal;
  final Widget? mark;
  final String? target;
  final bool refined;
  final ProxyLabelPlaybackCoordinator? coordinator;
  final int playbackOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final subtitle = readout != null || type == ProxyCardType.min
        ? proxy.type
        : ref.watch(proxyDescProvider(proxy));
    final title = emphasized
        ? context.typography.selectedCompactRowTitle
        : context.typography.compactRowTitle;
    final detailStyle = context.typography.proxyCardSubtitle.copyWith(
      color: surge.textSecondary,
    );
    Widget compactName(String name, TextStyle style, {bool secondary = false}) {
      final inline = renewal && emphasized && !secondary;
      final idle = CompactProxyName(
        inline: inline,
        name: name,
        style: style,
        preferNumber: secondary,
        refined: refined,
      );
      final playback = coordinator;
      if (playback == null) return idle;
      return Align(
        alignment: Alignment.centerLeft,
        widthFactor: inline ? 1 : null,
        child: ScrollingProxyLabel(
          text: name,
          style: style,
          coordinator: playback,
          order: playbackOrder * 2 + (secondary ? 1 : 0),
          replayToken: name,
          enableInternalLongPress: false,
          selectedNode: true,
          overflowLabel: idle,
        ),
      );
    }

    final detail = target != null
        ? Semantics(
            excludeSemantics: true,
            label: '${proxy.type}, $target',
            child: compactName(target!, detailStyle, secondary: true),
          )
        : Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: detailStyle,
          );
    if (readout != null) {
      final name = compactName(
        proxy.name,
        title.copyWith(color: surge.textPrimary),
      );
      return Padding(
        padding: !renewal
            ? EdgeInsets.only(left: refined ? 13 : 15, right: 8)
            : trailingColumn
            ? ProxyPairRow.trailingPadding
            : ProxyPairRow.leadingPadding,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (renewal && emphasized)
              Row(
                children: [
                  Flexible(child: name),
                  const SelectionCheck(),
                ],
              )
            else
              name,
            Row(
              children: [
                Expanded(child: detail),
                ?mark,
                const SizedBox(width: 4),
                readout!,
              ],
            ),
          ],
        ),
      );
    }

    final titleStyle = title.copyWith(color: surge.textPrimary);
    final digits = renewal
        ? CompactProxyName._terminalNumber.firstMatch(proxy.name.trimRight())
        : null;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (digits != null)
          CompactProxyName(
            name: proxy.name,
            style: titleStyle,
            inline: true,
            terminalDigits: digits.group(0),
          )
        else
          EmojiText(
            proxy.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
        const SizedBox(height: 3),
        detail,
      ],
    );
  }
}

/// Keep the identifying end of a long node name visible without splitting
/// emoji or changing the font size. Short names retain normal text shaping.
class CompactProxyName extends StatelessWidget {
  const CompactProxyName({
    super.key,
    required this.name,
    required this.style,
    this.preferNumber = false,
    this.inline = false,
    this.refined = false,
    this.terminalDigits,
    this.trailingControl = false,
  });

  final String name;
  final TextStyle style;
  final bool preferNumber;
  final bool inline;
  final bool refined;
  final String? terminalDigits;

  /// A trailing chevron should follow the visible name, including when it
  /// has been shortened. Ordinary proxy rows continue to fill their column.
  final bool trailingControl;

  static final _trailingSeparators = RegExp(r'[\s·•|/–—-]+$');
  static final _number = RegExp(r'[0-9]+');
  static final _terminalNumber = RegExp(r'[0-9]+$');

  String _middle(TextPainter painter, double width) {
    final trimmed = name.trimRight();
    final suffix =
        terminalDigits ??
        (_terminalNumber.firstMatch(trimmed)?.group(0) ??
                trimmed.characters.takeLast(3).toString())
            .characters
            .takeLast(5)
            .toString();
    final end = TextPainter(
      text: buildEmojiTextSpan('…$suffix', style),
      textDirection: painter.textDirection,
      textScaler: painter.textScaler,
      maxLines: 1,
    )..layout();
    final available = width - end.width;
    if (terminalDigits != null && available <= 0) {
      // Only exceptionally long numeric IDs need a shorter suffix.
      var low = 0;
      var high = suffix.length;
      while (low < high) {
        final count = (low + high + 1) ~/ 2;
        end.text = buildEmojiTextSpan(
          '…${suffix.substring(suffix.length - count)}',
          style,
        );
        end.layout();
        if (end.width <= width) {
          low = count;
        } else {
          high = count - 1;
        }
      }
      end.dispose();
      return '…${suffix.substring(suffix.length - low)}';
    }
    end.dispose();
    if (available <= 0) return suffix;
    final glyph = painter.getClosestGlyphForOffset(Offset(available, 0));
    if (glyph == null) return '…$suffix';
    final cut = glyph.graphemeClusterCodeUnitRange.start;
    final lead = name.substring(0, cut);
    final prefix = trailingControl
        ? lead.replaceFirst(_trailingSeparators, '')
        : lead.trimRight();
    return '$prefix…$suffix';
  }

  @override
  Widget build(BuildContext context) {
    Widget label(String text) => EmojiText(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: buildEmojiTextSpan(name, style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits = painter.width <= constraints.maxWidth;
        if ((refined || terminalDigits != null) && !fits) {
          final text = _middle(painter, constraints.maxWidth);
          painter.dispose();
          return Semantics(
            excludeSemantics: true,
            label: name,
            child: trailingControl
                ? label(text)
                : Align(alignment: Alignment.centerLeft, child: label(text)),
          );
        }
        painter.dispose();
        if (fits) {
          if (inline) return label(name);
          return Align(alignment: Alignment.centerLeft, child: label(name));
        }

        final number = _number.allMatches(name).lastOrNull;
        final tail = name.characters.takeLast(3).toString();
        final suffix =
            number != null &&
                number.start > 0 &&
                (preferNumber || number.start < name.length - tail.length)
            ? name.substring(number.start)
            : tail;
        return Semantics(
          excludeSemantics: true,
          label: name,
          child: Row(
            children: [
              Flexible(
                child: label(name.substring(0, name.length - suffix.length)),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .48,
                ),
                child: label(suffix),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ProxyComputedMark extends ConsumerWidget {
  final String groupName;
  final Proxy proxy;

  const _ProxyComputedMark({required this.groupName, required this.proxy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final group = ref.watch(
      groupsProvider.select((state) => state.getGroup(groupName)),
    );
    if (!groupShowsFixedMark(
      type: group?.type ?? GroupType.Selector,
      fixed: group?.fixed,
      proxyName: proxy.name,
    )) {
      return const SizedBox();
    }
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: useR49
          ? null
          : BoxDecoration(
              shape: BoxShape.circle,
              color: surge.textSecondary.withValues(alpha: 0.12),
            ),
      child: SlIcon(SurgeIcons.autoAwesome, size: 12, color: surge.textPrimary),
    );
  }
}
