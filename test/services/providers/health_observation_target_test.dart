import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/services/providers/health_observation_target.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Core extends Fake implements CoreHandlerInterface {
  int calls = 0;

  @override
  Future<String> mediaCheck(
    String proxyName, {
    String? profilePath,
    Duration? timeout,
    bool healthOnly = false,
    String mode = 'full',
    String? batchOp,
    String? batchId,
    String? digest,
    bool Function()? isCurrent,
  }) async {
    calls++;
    return 'reply';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a pending profile path cannot dispatch after identity loss', () async {
    AppPath.useDirectoryForTesting(Directory.systemTemp);
    final original = appPath.dataDir;
    final pending = Completer<Directory>();
    appPath.dataDir = pending;
    addTearDown(() {
      appPath.dataDir = original;
      AppPath.resetForTesting();
    });
    final core = _Core();
    final controller = CoreController.test(core);
    var current = true;
    final response = controller.mediaCheck(
      'node',
      profileId: 1,
      healthOnly: true,
      mode: 'health',
      isCurrent: () => current,
    );
    current = false;
    pending.complete(Directory.systemTemp);
    expect(await response, isEmpty);
    expect(core.calls, 0);
    expect(await controller.mediaCheck('node', profileId: 1), 'reply');
    expect(core.calls, 1);
  });

  group('persisted observation target', () {
    const key = 'media-check-selected-profile-id';
    late ProviderContainer container;
    late Completer<SharedPreferences?> storage;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await preferences.isInit;
    });

    setUp(() {
      final original = preferences.sharedPreferencesCompleter;
      storage = Completer<SharedPreferences?>();
      preferences.sharedPreferencesCompleter = storage;
      addTearDown(() => preferences.sharedPreferencesCompleter = original);
      container = ProviderContainer();
    });

    test(
      'waits for the persisted selection rather than assuming null',
      () async {
        addTearDown(container.dispose);
        SharedPreferences.setMockInitialValues({key: 2});
        final selection = container.read(
          mediaCheckSelectedProfileIdProvider.notifier,
        );
        var ready = false;
        final loaded = selection.ensureLoaded().then((value) => ready = value);
        await Future<void>.delayed(Duration.zero);
        expect(ready, isFalse);
        storage.complete(await SharedPreferences.getInstance());
        expect(await loaded, isTrue);
        expect(container.read(mediaCheckSelectedProfileIdProvider), 2);
      },
    );

    test('a selection made before the initial read takes priority', () async {
      addTearDown(container.dispose);
      SharedPreferences.setMockInitialValues({key: 1});
      final selection = container.read(
        mediaCheckSelectedProfileIdProvider.notifier,
      );
      final loaded = selection.ensureLoaded();
      final writing = selection.select(2);
      expect(await selection.ensureLoaded(), isTrue);
      storage.complete(await SharedPreferences.getInstance());
      await writing;
      expect(await loaded, isTrue);
      expect(container.read(mediaCheckSelectedProfileIdProvider), 2);
      final revision = selection.revision;
      await selection.select(1);
      await selection.select(2);
      expect(selection.revision, greaterThan(revision));
    });

    test('read failure is not an absent selection', () async {
      addTearDown(container.dispose);
      final selection = container.read(
        mediaCheckSelectedProfileIdProvider.notifier,
      );
      storage.complete(null);
      expect(await selection.ensureLoaded(), isFalse);
      await selection.select(1);
      expect(await selection.ensureLoaded(), isTrue);
    });

    test(
      'absent selection permits fallback after the read completes',
      () async {
        addTearDown(container.dispose);
        SharedPreferences.setMockInitialValues({});
        final selection = container.read(
          mediaCheckSelectedProfileIdProvider.notifier,
        );
        storage.complete(await SharedPreferences.getInstance());
        expect(await selection.ensureLoaded(), isTrue);
        expect(container.read(mediaCheckSelectedProfileIdProvider), isNull);
      },
    );

    test(
      'disposing the owner during the read abandons the selection',
      () async {
        SharedPreferences.setMockInitialValues({key: 2});
        final selection = container.read(
          mediaCheckSelectedProfileIdProvider.notifier,
        );
        final loaded = selection.ensureLoaded();
        container.dispose();
        storage.complete(await SharedPreferences.getInstance());
        expect(await loaded, isFalse);
      },
    );
  });

  group('background observation identity', () {
    final config = Object();
    HealthObservationSnapshot snapshot({
      int? selected = 1,
      int active = 1,
      int? applied = 1,
      int revision = 0,
      Object? record,
      int connection = 0,
      int lifecycle = 0,
      String sourceUrl = 'https://a.example',
      DateTime? updatedAt,
    }) => (
      profileId: 1,
      selectedProfileId: selected,
      selectionRevision: revision,
      activeProfileId: active,
      configuredProfileId: applied,
      configuration: record ?? config,
      connectionEpoch: connection,
      lifecycle: lifecycle,
      sourceUrl: sourceUrl,
      updatedAt: updatedAt,
    );

    test('mismatched or unconfirmed targets cannot start', () {
      for (final invalid in [
        null,
        snapshot(selected: 2),
        snapshot(active: 2),
        snapshot(applied: 2),
        snapshot(applied: null),
      ]) {
        expect(captureHealthObservationGuard(() => invalid), isNull);
      }
      expect(
        captureHealthObservationGuard(() => snapshot(selected: null))!(),
        isTrue,
      );
    });

    test(
      'a frozen batch rejects selection changes, reconnection or same-ID reloads',
      () {
        for (final changed in [
          null,
          snapshot(selected: 2),
          snapshot(revision: 2),
          snapshot(active: 2),
          snapshot(record: Object()),
          snapshot(connection: 2),
          snapshot(lifecycle: 1),
          snapshot(sourceUrl: 'https://b.example'),
          snapshot(updatedAt: DateTime.utc(2026)),
        ]) {
          HealthObservationSnapshot? latest = snapshot();
          final current = captureHealthObservationGuard(() => latest)!;
          expect(current(), isTrue);
          latest = changed;
          expect(current(), isFalse);
        }
      },
    );
  });
}
