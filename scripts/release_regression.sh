#!/usr/bin/env bash
# Run from the repository root after pub get and the patched arm64 core build.
# The Dart suite materializes the YAML files consumed by configfixture.
set -euo pipefail
flutter test --no-pub \
  test/mihomo \
  test/models test/services/providers test/services/resources \
  test/core/controller_test.dart test/core/command_outcome_test.dart \
  test/services/profile_source_mutation_test.dart \
  test/settings test/services/backup test/services/unified_backup_export \
  test/providers/action_test.dart test/providers/health_observation_test.dart \
  test/providers/health_observation_batch_test.dart \
  test/manager/tile_manager_test.dart test/plugins/tile_test.dart \
  test/plugins/service_terminal_semantics_test.dart test/views/profiles/media_check_test.dart \
  test/common/http_trust_test.dart test/common/http_log_test.dart \
  test/common/network_diagnostics_test.dart test/providers/app_test.dart \
  test/common/update_test.dart test/common/update_channel_test.dart test/common/update_delivery_test.dart \
  test/common/media_check_store_test.dart \
  test/common/media_check_source_test.dart
bash scripts/mihomo_regression.sh
