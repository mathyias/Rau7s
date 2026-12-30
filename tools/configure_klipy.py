"""Puts the KLIPY key into the Info.plist of the app on the build machine. Without a key the app has no GIF button."""
import os
import plistlib
import re
from pathlib import Path

key = os.environ.pop("KLIPY_KEY", "").strip()
if not key:
    print("No KLIPY key; the app is built without GIFs.")
elif not re.fullmatch(r"[A-Za-z0-9_-]{8,200}", key):
    print("::warning::KLIPY_KEY does not look like a key; the app is built without GIFs.")
else:
    path = Path("Trendy/Info.plist")
    info = plistlib.loads(path.read_bytes())
    info["KlipyKey"] = key
    path.write_bytes(plistlib.dumps(info))
    print("KLIPY configured.")
