"""Ensure Firebase Console snippets match the policies tested by the emulators."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
guide = (root / "FIREBASE_SETUP.md").read_text()
for filename in ("firestore.rules", "storage.rules"):
    rules = (root / filename).read_text().rstrip()
    if f"```javascript\n{rules}\n```" not in guide:
        raise SystemExit(f"Update FIREBASE_SETUP.md to match {filename}")
