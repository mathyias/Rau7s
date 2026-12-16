#!/usr/bin/env bash
# Prefer the newest installed stable Xcode 27, including Duo-capable SDKs.
set -euo pipefail
ls -d /Applications/Xcode*.app
DEVELOPER_DIR="$(python3 - <<'PY'
from pathlib import Path
import re
choices = {}
for path in Path('/Applications').glob('Xcode_27*.app'):
    match = re.fullmatch(r'Xcode_(27(?:[.]\d+){0,2})[.]app', path.name)
    if match:
        choices[tuple(map(int, match[1].split('.')))] = path / 'Contents/Developer'
print(choices[max(choices)])
PY
)"
export DEVELOPER_DIR
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
echo "Selected $DEVELOPER_DIR"
xcrun simctl list devicetypes | grep -i 'Duo' || echo 'No Duo device type in the selected Xcode'
xcrun simctl list devices available | grep -i 'Duo' || echo 'No installed Duo simulator'
