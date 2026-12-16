#!/usr/bin/env bash
# Run from the repository root after pub get and the patched arm64 core build.
# The Dart suite materializes the YAML files consumed by configfixture.
set -euo pipefail
flutter test --no-pub \
  test/mihomo \
  test/models test/services/providers \
  test/core/controller_test.dart test/services/profile_source_mutation_test.dart \
  test/settings test/services/backup test/services/unified_backup_export \
  test/providers/action_test.dart test/providers/health_observation_test.dart \
  test/providers/health_observation_batch_test.dart \
  test/plugins/service_terminal_semantics_test.dart test/views/profiles/media_check_test.dart \
  test/common/update_test.dart
(cd core && go test -count=1 ./providerbridge ./configfixture)
python3 -B scripts/test_mihomo_patch_contracts.py
python3 -B scripts/check_mihomo_patch_contracts.py
