import 'dart:async';

import 'package:fl_clash/providers/app.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CommonPopScope extends StatelessWidget {
  final Widget child;
  final FutureOr<bool> Function(BuildContext context)? onPop;
  final FutureOr<void> Function()? onPopSuccess;

  const CommonPopScope({
    super.key,
    required this.child,
    this.onPop,
    this.onPopSuccess,
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: onPop == null ? true : false,
      onPopInvokedWithResult: onPop == null
          ? null
          : (didPop, _) async {
              if (didPop) {
                return;
              }
              final res = await onPop!(context);
              if (!context.mounted) {
                return;
              }
              if (!res) {
                return;
              }
              Navigator.of(context).pop();
              if (onPopSuccess != null) {
                await onPopSuccess!();
              }
            },
      child: child,
    );
  }
}

class SystemBackBlock extends ConsumerStatefulWidget {
  final Widget child;

  const SystemBackBlock({super.key, required this.child});

  @override
  ConsumerState<SystemBackBlock> createState() => _SystemBackBlockState();
}

class _SystemBackBlockState extends ConsumerState<SystemBackBlock> {
  BackBlock? _backBlock;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _blocked) return;
      try {
        _backBlock = ref.read(backBlockProvider.notifier);
      } on StateError {
        return;
      }
      _blocked = true;
      _backBlock?.backBlock();
    });
  }

  @override
  void dispose() {
    final backBlock = _backBlock;
    final wasBlocked = _blocked;
    _blocked = false;
    _backBlock = null;
    super.dispose();
    if (!wasBlocked || backBlock == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      backBlock.unBackBlock();
    });
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
