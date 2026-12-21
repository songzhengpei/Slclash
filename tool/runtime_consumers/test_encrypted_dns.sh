#!/usr/bin/env bash
# Overlay a host-only test on the patched module without modifying the pin.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "${CORE_DIR:-core}/Clash.Meta"
test -f dns/profile_roots_test.go || { echo "Apply project patches first" >&2; exit 1; }
export CGO_ENABLED=0 GOPROXY=off
python3 - "$here/testdata/encrypted_dns_test.go" "${1:-1}" <<'PY'
from pathlib import Path
import json
import subprocess
import sys
import tempfile

source = Path(sys.argv[1]).resolve(strict=True)
target = Path.cwd() / 'dns' / 'slclash_encrypted_dns_test.go'
if target.exists():
    sys.exit("Overlay target already exists")
with tempfile.TemporaryDirectory() as tmp:
    overlay = Path(tmp) / 'tests.json'
    overlay.write_text(json.dumps({'Replace': {str(target): str(source)}}))
    count = int(sys.argv[2])
    if count < 1:
        sys.exit("Positive repetition count required")
    result = subprocess.run(['go','test','-buildvcs=false','-mod=readonly','-overlay='+str(overlay),
                    '-count='+str(count),'-timeout=2m','-v','-run',
                    '^TestSlClashQUICTrust$', './dns'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    print(result.stdout,end='')
    result.check_returncode()
    for subtest in ('doq','h3'):
        if result.stdout.count('--- PASS: TestSlClashQUICTrust/'+subtest+' (') != count:
            sys.exit('Missing successful iteration for '+subtest)
PY
