#!/usr/bin/env bash
# Run from the repository root after pub get and the patched arm64 core build.
# The Dart suite materializes the YAML files consumed by configfixture.
set -euo pipefail
flutter test --no-pub
bash scripts/mihomo_regression.sh
