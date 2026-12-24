import 'dart:async';
import 'dart:collection';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/fade_box.dart';
import 'package:fl_clash/widgets/surge/surge_feedback.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class StatusManager extends StatefulWidget {
  final Widget child;

  const StatusManager({super.key, required this.child});

  @override
  State<StatusManager> createState() => StatusManagerState();
}

typedef _Notice = ({CommonMessage message, String? tag, bool compact});

class StatusManagerState extends State<StatusManager> {
  final _current = ValueNotifier<_Notice?>(null);
  final _bufferMessages = Queue<_Notice>();
  Timer? _timer;

  @override
  void dispose() {
    _current.dispose();
    _timer?.cancel();
    _bufferMessages.clear();
    super.dispose();
  }

  void message(
    String text, {
    MessageActionState? actionState,
    String? tag,
    bool compact = false,
    Duration? duration,
  }) {
    final message = CommonMessage(
      id: utils.uuidV4,
      text: text,
      actionState: actionState,
    );
    final notice = (
      message: duration == null
          ? message
          : message.copyWith(duration: duration),
      tag: tag,
      compact: compact,
    );
    commonPrint.log('message: $text');
    if (tag != null) {
      _bufferMessages.removeWhere((item) => item.tag == tag);
    }
    if (_current.value == null || (tag != null && _current.value?.tag == tag)) {
      _show(notice);
    } else {
      _bufferMessages.add(notice);
    }
  }

  void _show(_Notice notice) {
    _timer?.cancel();
    _current.value = notice;
    _timer = Timer(notice.message.duration, () {
      _cancelMessage(notice.message.id);
    });
  }

  void _cancelMessage(String id) {
    if (_current.value?.message.id != id) return;
    if (_bufferMessages.isEmpty) {
      _timer?.cancel();
      _current.value = null;
    } else {
      _show(_bufferMessages.removeFirst());
    }
  }

  Widget _feedback(_Notice notice) {
    final message = notice.message;
    final action = message.actionState;
    Future<void> onAction() async {
      _cancelMessage(message.id);
      action!.action();
    }

    return SurgeFeedback(
      message: message.text,
      compact: notice.compact,
      tone: SurgeFeedbackTone.info,
      maxLines: 3,
      action: action == null
          ? null
          : TextButton(onPressed: onAction, child: Text(action.actionText)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder(
              valueListenable: _current,
              builder: (_, notice, _) {
                final top = MediaQuery.viewPaddingOf(context).top + 8;
                if (notice != null && notice.compact) {
                  return IgnorePointer(
                    ignoring: notice.message.actionState == null,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12, top, 12, 0),
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: 1,
                        child: _feedback(notice),
                      ),
                    ),
                  );
                }
                return Consumer(
                  builder: (_, ref, child) => Padding(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      top + ref.watch(overlayTopOffsetProvider),
                      12,
                      0,
                    ),
                    child: child,
                  ),
                  child: AnimatedSize(
                    duration: animateDuration,
                    child: FadeThroughBox(
                      alignment: Alignment.center,
                      child: notice == null
                          ? const SizedBox()
                          : LayoutBuilder(
                              key: Key(notice.tag ?? notice.message.id),
                              builder: (_, _) => Dismissible(
                                key: ValueKey(notice.message.id),
                                onDismissed: (_) =>
                                    _cancelMessage(notice.message.id),
                                child: _feedback(notice),
                              ),
                            ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}

// class LoadingIndicator extends ConsumerWidget {
//   const LoadingIndicator({super.key});
//
//   @override
//   Widget build(BuildContext context, ref) {
//     final loading = ref.watch(loadingProvider);
//     final isMobileView = ref.watch(isMobileViewProvider);
//     return AnimatedSwitcher(
//       switchInCurve: Curves.easeIn,
//       switchOutCurve: Curves.easeOut,
//       duration: midDuration,
//       transitionBuilder: (Widget child, Animation<double> animation) {
//         return SlideTransition(
//           position: Tween<Offset>(
//             begin: const Offset(1, 0),
//             end: Offset.zero,
//           ).animate(animation),
//           child: child,
//         );
//       },
//       child: loading && isMobileView
//           ? Container(
//               height: 54,
//               margin: EdgeInsets.only(top: 8, left: 14, right: 14),
//               child: Material(
//                 elevation: 3,
//                 color: context.colorScheme.surfaceContainer,
//                 surfaceTintColor: context.colorScheme.surfaceTint,
//                 shape: const RoundedSuperellipseBorder(
//                   borderRadius: BorderRadius.all(Radius.circular(14)),
//                 ),
//                 child: Padding(
//                   padding: EdgeInsets.symmetric(horizontal: 16),
//                   child: Row(
//                     mainAxisSize: MainAxisSize.min,
//                     spacing: 12,
//                     mainAxisAlignment: MainAxisAlignment.spaceBetween,
//                     children: [
//                       Flexible(
//                         child: Text(
//                           context.appLocalizations.loading,
//                           style: context.textTheme.labelLarge?.copyWith(
//                             color: context.colorScheme.onSurfaceVariant,
//                           ),
//                         ),
//                       ),
//                       SizedBox(
//                         height: 32,
//                         width: 32,
//                         child: CommonCircleLoading(),
//                       ),
//                     ],
//                   ),
//                 ),
//               ),
//             )
//           : SizedBox(),
//     );
//   }
// }
