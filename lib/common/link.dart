import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:fl_clash/enum/enum.dart';

import 'perf_trace.dart';
import 'print.dart';
import 'subscription_link.dart';

typedef InstallConfigCallBack = void Function(SubscriptionLink link);

class LinkManager {
  static LinkManager? _instance;
  late AppLinks _appLinks;
  StreamSubscription? subscription;

  LinkManager._internal() {
    _appLinks = AppLinks();
  }

  Future<void> initAppLinksListen(
    InstallConfigCallBack installConfigCallBack,
  ) async {
    commonPrint.log('initAppLinksListen');
    destroy();
    subscription = _appLinks.uriLinkStream.listen(
      (uri) {
        if (uri.host != 'install-config') {
          StartupTrace.mark(
            'deep_link_received',
            extras: {
              'scheme': uri.scheme,
              'host': uri.host,
              'valid': false,
            },
          );
          return;
        }
        final link = SubscriptionLink.parse(uri.toString());
        StartupTrace.mark(
          'deep_link_received',
          extras: {
            'scheme': uri.scheme,
            'host': uri.host,
            'valid': link != null,
          },
        );
        if (link != null) installConfigCallBack(link);
      },
      onError: (Object error, StackTrace stackTrace) {
        commonPrint.log(
          'appLinks stream error: $error',
          logLevel: LogLevel.warning,
        );
      },
    );
  }

  void destroy() {
    if (subscription != null) {
      subscription?.cancel();
      subscription = null;
    }
  }

  factory LinkManager() {
    _instance ??= LinkManager._internal();
    return _instance!;
  }
}

final linkManager = LinkManager();
