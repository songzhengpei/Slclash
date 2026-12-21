#!/usr/bin/env bash
# Linux CI and local host tests. Use the same native engine as flutter_js,
# resolving the locked dependency from this checkout rather than a global path.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ -z "${LIBQUICKJSC_TEST_PATH:-}" ]]; then
  LIBQUICKJSC_TEST_PATH=$(python3 - <<'PY'
import json
from pathlib import Path
from urllib.parse import unquote, urljoin, urlsplit

config = Path(".dart_tool/package_config.json").resolve()
packages = json.loads(config.read_text())["packages"]
uri = next(p["rootUri"] for p in packages if p["name"] == "flutter_js")
url = urlsplit(urljoin(config.as_uri(), uri))
if url.scheme != "file" or url.netloc:
    raise SystemExit("Expected a local flutter_js dependency")
library = Path(unquote(url.path)) / "linux/shared/libquickjs_c_bridge_plugin.so"
if not library.is_file():
    raise SystemExit("Missing host bridge in the resolved flutter_js dependency")
print(library)
PY
)
fi
export LIBQUICKJSC_TEST_PATH
exec flutter test --no-pub "$@"
