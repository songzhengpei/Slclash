import 'dart:async';

import 'package:fl_clash/common/link.dart';
import 'package:flutter_test/flutter_test.dart';

const _target =
    'https://fixture:secret@profiles.invalid:8443/private-path?token=private-token%2B&v=1#fragment';

String _link(String scheme, String url) => Uri(
  scheme: scheme,
  host: 'install-config',
  queryParameters: {'url': url},
).toString();

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  late LinkManager manager;
  late StreamController<dynamic> events;
  late List<String> displayed, installed;
  late int failures;

  void start(Future<bool?> Function() respond) {
    manager.initAppLinksListen(
      events: events.stream,
      confirm: (origin, _) async {
        displayed.add(origin);
        return respond();
      },
      install: (url) async {
        installed.add(url);
      },
      failed: () {
        failures++;
      },
    );
  }

  setUp(() {
    manager = LinkManager();
    events = StreamController<dynamic>.broadcast();
    failures = 0;
    displayed = [];
    installed = [];
  });
  tearDown(() async {
    manager.destroy();
    await events.close();
  });

  test('same-origin replacement always needs its own confirmation', () async {
    final responses = [Completer<bool>(), Completer<bool>()];
    final prompts = <bool>[];
    manager.initAppLinksListen(
      events: events.stream,
      failed: () => fail('unexpected error'),
      confirm: (origin, replaced) {
        displayed.add(origin);
        prompts.add(replaced);
        return responses[prompts.length - 1].future;
      },
      install: (url) async {
        installed.add(url);
      },
    );
    final latest = _target.replaceFirst('private-token', 'changed');
    events.add(_link('clash', _target));
    events.add(_link('clash', _target));
    await _tick();
    expect(prompts, [false]);
    events.add(_link('clash', latest));
    await _tick();
    responses.first.complete(true);
    await _tick();
    expect(prompts, [false, true]);
    expect(displayed, [
      'https://profiles.invalid:8443',
      'https://profiles.invalid:8443',
    ]);
    expect(installed, isEmpty);
    responses.last.complete(true);
    await _tick();
    expect(installed, [latest]);
  });
  for (final scheme in ['clash', 'clashmeta', 'flclash']) {
    test(
      '$scheme confirms only origin, preserving the original URI for import',
      () async {
        start(() async => true);
        events.add(_link(scheme, _target));
        await _tick();
        expect(displayed, ['https://profiles.invalid:8443']);
        expect(installed, [_target]);
        expect(failures, 0);
      },
    );
  }

  for (final result in [false, null]) {
    test('cancel or dismiss does not import, result=$result', () async {
      start(() async => result);
      events.add(_link('clash', _target));
      await _tick();
      expect(displayed, ['https://profiles.invalid:8443']);
      expect(installed, isEmpty);
      expect(failures, 0);
    });
  }

  test('no duplicate dialogs or import from a stale confirmation', () async {
    final pending = Completer<bool>();
    start(() => pending.future);
    events.add(_link('clash', _target));
    events.add(_link('flclash', 'https://second.invalid/'));
    await _tick();
    expect(displayed, ['https://profiles.invalid:8443']);
    manager.destroy();
    start(() async => true);
    pending.complete(true);
    await _tick();
    expect(installed, isEmpty);
    events.add(_link('clashmeta', 'https://second.invalid/'));
    await _tick();
    expect(installed, ['https://second.invalid/']);
  });

  test(
    'unsupported, duplicate, malformed or plugin errors never echo input',
    () async {
      start(() async => true);
      events.add(_link('other', _target));
      events.add(
        _link('clash', _target).replaceFirst('install-config', 'other'),
      );
      events.add("${_link('clash', _target)}&url=another");
      for (final target in [
        'file:///private',
        'http://',
        'https://invalid:99999/',
        'http://host/ bad',
      ]) {
        events.add(_link('clash', target));
      }
      events.addError(StateError(_target));
      await _tick();
      expect(installed, isEmpty);
      expect(displayed, isEmpty);
      expect(failures, 6);
    },
  );

  test(
    'guarded import failure cannot forward credential-bearing exceptions',
    () async {
      manager.initAppLinksListen(
        events: events.stream,
        confirm: (_, _) async => true,
        install: (_) => throw StateError(_target),
        failed: () {
          failures++;
        },
      );
      events.add(_link('clash', _target));
      await _tick();
      expect(failures, 1);
    },
  );
}
