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
  test/plugins/service_terminal_semantics_test.dart test/views/profiles/media_check_test.dart \
  test/common/http_trust_test.dart test/common/http_log_test.dart \
  test/common/network_diagnostics_test.dart test/providers/app_test.dart \
  test/common/update_test.dart test/common/media_check_store_test.dart
race=()
if [[ "$(go env GOHOSTOS)" == linux && "$(go env CGO_ENABLED)" == 1 ]]; then
  race=(-race)
fi
(cd core && go test -count=1 "${race[@]}" ./providerbridge)
(cd core && go test -count=1 ./configfixture)
(cd core && CGO_ENABLED=0 go test -count=1 .)
(cd core/Clash.Meta && go test -count=1 ./component/resource)
python3 -B scripts/test_mihomo_patch_contracts.py
python3 -B scripts/check_mihomo_patch_contracts.py
