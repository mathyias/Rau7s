#!/usr/bin/env bash
# Prefer the newest installed stable Xcode 27, including Duo-capable SDKs.
set -euo pipefail
ls -d /Applications/Xcode*.app
# Xcode 27.3 on the hosted image hangs the UI tests (its simulator runtimes are 27.0 and 27.2),
# so pin the minor line. Override with TRENDY_XCODE=27.3 to try another one.
DEVELOPER_DIR="$(TRENDY_XCODE="${TRENDY_XCODE:-27.2}" python3 - <<'PY'
from pathlib import Path
import os
import re
line = tuple(map(int, os.environ["TRENDY_XCODE"].split(".")))
choices = {}
for path in Path('/Applications').glob('Xcode_27*.app'):
    match = re.fullmatch(r'Xcode_(27(?:[.]\d+){0,2})[.]app', path.name)
    if match:
        version = tuple(map(int, match[1].split('.')))
        if version[:len(line)] == line:
            choices[version] = path / 'Contents/Developer'
if not choices:
    raise SystemExit(f"No stable Xcode {os.environ['TRENDY_XCODE']} installed")
print(choices[max(choices)])
PY
)"
export DEVELOPER_DIR
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
echo "Selected $DEVELOPER_DIR"
xcrun simctl list devicetypes | grep -i 'Duo' || echo 'No Duo device type in the selected Xcode'
xcrun simctl list devices available | grep -i 'Duo' || echo 'No installed Duo simulator'
