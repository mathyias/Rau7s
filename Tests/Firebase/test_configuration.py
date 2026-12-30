"""Regression tests for the raw, multiline GitHub secret. No real credentials."""
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "tools/configure_firebase.py"


class ConfigurationTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        (self.root / "Trendy").mkdir()
        self.target = self.root / "Trendy" / "GoogleService-Info.plist"
        self.fields = dict(BUNDLE_ID="pl.rauls", PROJECT_ID="demo-unit",
                           GOOGLE_APP_ID="1:123:ios:demo", GCM_SENDER_ID="123",
                           API_KEY="test-marker-$&'\\", STORAGE_BUCKET="demo.invalid")

    def install(self, value):
        result = subprocess.run(
            [sys.executable, str(SCRIPT)], cwd=self.root, capture_output=True, text=True,
            env={**os.environ, "GOOGLE_SERVICE_INFO_PLIST": value,
                 "GITHUB_STEP_SUMMARY": str(self.root / "summary")})
        self.assertNotIn("test-marker", result.stdout + result.stderr)
        return result.returncode

    def test_exact_xml_and_no_overwrite(self):
        xml = plistlib.dumps(self.fields)
        self.assertEqual(self.install(xml.decode()), 0)
        self.assertEqual(self.target.read_bytes(), xml)
        self.assertEqual(self.target.stat().st_mode & 0o077, 0)
        self.assertNotEqual(self.install(xml.decode()), 0)

    def test_fail_closed(self):
        for value in ["", "invalid-test-marker", "PHBsaXN0Pg==",
                      plistlib.dumps(dict(self.fields, BUNDLE_ID="other")).decode(),
                      plistlib.dumps(dict(self.fields, STORAGE_BUCKET="")).decode()]:
            self.assertNotEqual(self.install(value), 0)
            self.assertFalse(self.target.exists())


if __name__ == "__main__":
    unittest.main()
