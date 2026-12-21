import 'dart:async';

import 'package:flutter/services.dart';

import 'profile_url.dart';

// No platform event, URL, raw exception or stack goes into diagnostics.
// The confirm callback only ever sees the origin. Only a positive response
// from the same subscription can pass the original URL to the importer.
class LinkManager {
  static const _channel = EventChannel('slclash/profile-links');
  StreamSubscription<dynamic>? _subscription;
  int _generation = 0;

  void initAppLinksListen({
    required Future<bool?> Function(String origin, bool replaced) confirm,
    required Future<void> Function(String url) install,
    required void Function() failed,
    Stream<dynamic>? events,
  }) {
    destroy();
    final generation = _generation;
    String? active;
    String? pending;
    void fail() {
      if (generation == _generation) failed();
    }

    Future<void> receive(dynamic event) async {
      if (generation != _generation || event is! String) return;
      try {
        final link = Uri.tryParse(event);
        if (link == null ||
            !const {'clash', 'clashmeta', 'flclash'}.contains(link.scheme) ||
            link.authority != 'install-config') {
          return;
        }
        final values = link.queryParametersAll['url'];
        if (values == null ||
            values.length != 1 ||
            !validProfileUrl(values.single)) {
          fail();
          return;
        }
        final url = values.single;
        if (url == active && pending == null) return;
        pending = url;
      } catch (_) {
        fail();
        return;
      }

      // A different incoming link supersedes the open confirmation. Bound
      // the queue to one and ask again even when both origins look identical.
      if (active != null) return;
      var replaced = false;
      while (generation == _generation && pending != null) {
        final url = active = pending!;
        pending = null;
        try {
          final approved = await confirm(Uri.parse(url).origin, replaced);
          if (approved == true &&
              generation == _generation &&
              pending == null) {
            await install(url);
          }
        } catch (_) {
          fail();
        } finally {
          active = null;
        }
        replaced = true;
      }
    }

    _subscription = (events ?? _channel.receiveBroadcastStream()).listen(
      receive,
      onError: (Object _) => fail(),
    );
  }

  void destroy() {
    _generation++;
    unawaited(_subscription?.cancel());
    _subscription = null;
  }
}

final linkManager = LinkManager();
