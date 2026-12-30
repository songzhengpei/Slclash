import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/services/home_network_config.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/unified_backup_export/exporter.dart';
import 'package:fl_clash/services/unified_backup_export/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _yaml = 'proxies:\n  - name: node\n    type: direct\nrules:\n  - MATCH,DIRECT\n';

Uint8List _workerArchive(List<Profile> rows) => const UnifiedV1Exporter().build(
  UnifiedExportInput(
    profiles: [
      for (final row in rows)
        UnifiedExportProfile(
          androidId: row.id,
          name: row.label,
          sourceUrl: row.url,
          yaml: Uint8List.fromList(utf8.encode(_yaml)),
          updated: 1700000000,
          autoUpdate: true,
          updateIntervalMinutes: 60,
          localFile: row.url.isEmpty,
        ),
    ],
    currentAndroidId: rows.first.id,
    generatorVersion: '1.0.0',
  ),
);

void main() {
  late Directory root;
  late Directory home;
  late Database db;
  late RestorePaths paths;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('restore-owner-preserve-');
    home = Directory(p.join(root.path, 'files'));
    await home.create(recursive: true);
    db = Database(NativeDatabase.memory());
    paths = RestorePaths(
      profilesDirectory: p.join(home.path, 'profiles'),
      scriptsDirectory: p.join(home.path, 'scripts'),
      workerUnifiedArchivePath: p.join(
        home.path,
        'unified-backup',
        'worker-v1.zip',
      ),
    );
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  test(
    'profilesOnly restore rotates owner while preserving ConfigOverrides and HomeNetworkConfig for same-source profiles',
    () async {
      const matched = Profile(
        id: 71,
        label: 'Primary',
        url: 'https://source.example/sub?token=Case',
        autoUpdateDuration: Duration(hours: 1),
      );
      const other = Profile(
        id: 72,
        label: 'Other',
        url: 'https://other.example/sub',
        autoUpdateDuration: Duration(hours: 1),
      );
      await db.restore([matched, other], const [], const [], const [], const [], isOverride: true);
      for (final id in [71, 72]) {
        final file = File(p.join(paths.profilesDirectory, '$id.yaml'));
        await file.parent.create(recursive: true);
        await file.writeAsString(_yaml);
      }

      final oldOwner71 = await captureProfileOwner(home.path, 71);
      final oldOwner72 = await captureProfileOwner(home.path, 72);
      final oldScope71 = profileScopeKey(71, oldOwner71);
      final oldScope72 = profileScopeKey(72, oldOwner72);

      Config? storedConfig = Config(
        themeProps: defaultThemeProps,
        currentProfileId: 71,
        configOverrides: ConfigOverrides(
          global: const {'mode': 'direct'},
          profiles: {
            oldScope71: ProfileOverrideEntry(
              fields: const {'ipv6': true, 'log-level': 'debug'},
              yamlPatch: 'sniffer:\n  enable: true\n',
            ),
            oldScope72: ProfileOverrideEntry(
              fields: const {'dns.ipv6': true},
            ),
          },
        ),
      );

      final homeFile = homeSettingsFile(home.path);
      await homeFile.parent.create(recursive: true);
      await homeFile.writeAsString(
        jsonEncode({
          ...HomeNetworkConfig(
            enabled: true,
            targets: const ['192.168.1.0/24'],
            scopes: [oldScope71, oldScope72],
            dialerProxies: {oldScope71: 'HK-01', oldScope72: 'JP-01'},
          ).toJson(),
          'revision': 'rev-1',
        }),
      );

      final result = await UnifiedBackupService(
        database: db,
        paths: paths,
        readConfig: () async => storedConfig,
        compareAndSetConfig: (expected, next) async {
          if (expected != storedConfig) return null;
          storedConfig = next;
          return true;
        },
      ).restoreBytes(
        _workerArchive([
          matched.copyWith(id: 901),
          const Profile(
            id: 902,
            label: 'Brand New',
            url: 'https://brand-new.example/sub',
            autoUpdateDuration: Duration(hours: 1),
          ),
        ]),
        override: true,
      );

      expect(result.currentProfileId, 71);
      expect(result.config, isNull);

      final newOwner71 = await readProfileOwner(home.path, 71);
      expect(newOwner71, isNotNull);
      expect(newOwner71, isNot(oldOwner71));
      final newScope71 = profileScopeKey(71, newOwner71!);

      // Matched profile 71 keeps its local fields and yamlPatch under the rotated owner.
      final remappedEntry = storedConfig!.configOverrides.profiles[newScope71];
      expect(remappedEntry, isNotNull);
      expect(remappedEntry!.fields, {'ipv6': true, 'log-level': 'debug'});
      expect(remappedEntry.yamlPatch, 'sniffer:\n  enable: true\n');
      expect(storedConfig!.configOverrides.profiles.containsKey(oldScope71), isFalse);
      expect(storedConfig!.configOverrides.global, {'mode': 'direct'});

      // Tailscale home settings remap matched scope and dialerProxy while keeping revision.
      final updatedHome = await readHomeSettings(home.path);
      expect(updatedHome, isNotNull);
      expect(updatedHome!['revision'], 'rev-1');
      final scopes = List<String>.from(updatedHome['scopes'] as List);
      expect(scopes, contains(newScope71));
      expect(scopes, isNot(contains(oldScope71)));
      // Unmatched profile 72 was not matched to any incoming profile, so its key is untouched.
      expect(scopes, contains(oldScope72));
      final dialers = Map<String, dynamic>.from(
        updatedHome['dialerProxies'] as Map,
      );
      expect(dialers[newScope71], 'HK-01');
      expect(dialers.containsKey(oldScope71), isFalse);
      expect(dialers[oldScope72], 'JP-01');
    },
  );

  test(
    'full backup restore remaps ConfigOverrides.profiles to installed owner and migrates legacy globals and GeoX URLs',
    () async {
      const legacyGeoIp =
          'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat';
      const customGeoSite = 'https://mirror.example/geosite.dat';

      final backupConfig = Config(
        themeProps: defaultThemeProps,
        currentProfileId: 7,
        patchClashConfig: const PatchClashConfig(
          geoXUrl: GeoXUrl(geoip: legacyGeoIp, geosite: customGeoSite),
        ),
        configOverrides: ConfigOverrides(
          global: const {
            'mode': 'global',
            'allow-lan': true,
            'ipv6': true,
            'log-level': 'debug',
            'dns.prefer-h3': true,
          },
          profiles: {
            '7:backupowner000000000000000000000': ProfileOverrideEntry(
              fields: const {'ipv6': false},
              yamlPatch: 'dns:\n  prefer-h3: false\n',
            ),
          },
        ),
      );

      final metadata = {
        'backupType': 'profiles_only_v2',
        'currentProfileId': 7,
        'profiles': [
          {
            'id': 7,
            'label': 'Main',
            'url': 'https://example.test/sub/7',
          },
        ],
        'scripts': <Object>[],
        'rules': <Object>[],
        'links': <Object>[],
        'proxyGroups': <Object>[],
        'config': backupConfig.toJson(),
      };
      final archive = Archive()
        ..addFile(ArchiveFile.string('metadata.json', jsonEncode(metadata)))
        ..addFile(ArchiveFile.string('profiles/7.yaml', _yaml));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));

      Config? storedConfig = const Config(themeProps: defaultThemeProps);
      final result = await UnifiedBackupService(
        database: db,
        paths: paths,
        readConfig: () async => storedConfig,
        compareAndSetConfig: (expected, next) async {
          if (expected != storedConfig) return null;
          storedConfig = next;
          return true;
        },
      ).restoreBytes(bytes, override: true);

      final installedOwner = await readProfileOwner(home.path, 7);
      expect(installedOwner, isNotNull);
      expect(installedOwner, matches(RegExp(r'^[a-f0-9]{32}$')));
      final installedScope = profileScopeKey(7, installedOwner!);

      final restored = result.config!;
      expect(storedConfig, restored);

      // Legacy GitHub GeoX URL migrated to default, custom URL preserved.
      expect(restored.patchClashConfig.geoXUrl.geoip, defaultGeoXUrl.geoip);
      expect(restored.patchClashConfig.geoXUrl.geosite, customGeoSite);

      // Non-whitelist legacy globals migrated into profile scope without overwriting
      // existing profile fields or yamlPatch paths.
      expect(restored.configOverrides.hasLegacyGlobalKeys, isFalse);
      expect(restored.configOverrides.global, {
        'mode': 'global',
        'allow-lan': true,
      });
      expect(restored.configOverrides.profiles.keys, [installedScope]);
      final entry = restored.configOverrides.profiles[installedScope]!;
      expect(entry.fields, {'ipv6': false, 'log-level': 'debug'});
      expect(entry.yamlPatch, 'dns:\n  prefer-h3: false\n');
    },
  );

  test(
    'full backup restore rolls back newly minted owner file when settings persist fails',
    () async {
      final resultFuture = RestoreService(
        database: db,
        paths: paths,
        readConfig: () async => const Config(themeProps: defaultThemeProps),
        writeConfig: (_) async => false,
      ).restore(
        RestoreBundle(
          sourceFormat: BackupSourceFormat.slclashProfilesV2,
          profiles: const [
            Profile(
              id: 5,
              label: 'Rollback',
              url: 'https://example.test/5',
              autoUpdateDuration: Duration(hours: 1),
            ),
          ],
          config: Config(
            themeProps: defaultThemeProps,
            configOverrides: ConfigOverrides(
              profiles: {
                '5:oldbackupowner000000000000000000': ProfileOverrideEntry(
                  fields: const {'log-level': 'info'},
                ),
              },
            ),
          ),
          files: [
            StagedRestoreFile(
              relativePath: 'profiles/5.yaml',
              bytes: Uint8List.fromList(utf8.encode(_yaml)),
            ),
          ],
        ),
      );

      await expectLater(resultFuture, throwsA(isA<RestoreValidationException>()));
      expect(await profileOwnerFile(home.path, 5).exists(), isFalse);
      expect(await db.profilesDao.query().get(), isEmpty);
    },
  );
}
