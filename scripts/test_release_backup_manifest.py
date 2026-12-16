"""Offline fixtures for the optional APK backup report."""
import subprocess
import unittest
from unittest.mock import patch

from release_backup_manifest import ANDROID, FIELDS, backup_summary, declarations

APP = """N: android=http://schemas.android.com/apk/res/android (line=1)
  E: manifest (line=1)
    A: package="com.test.fixture"
      E: application (line=2)
"""
ATTR = f"        A: {ANDROID}"


class BackupReportTest(unittest.TestCase):
    def test_explicit_values_and_resources(self):
        tree = (
            APP
            + ATTR + 'backupAgent(0x0101027f)=".Agent" (Raw: ".Agent")\n'
            + ATTR + "allowBackup(0x01010280)=false\n"
            + ATTR + "fullBackupContent(0x010104eb)=@0x7f010000\n"
            + ATTR + "dataExtractionRules(0x0101063e)=@0x7f010001\n"
        )
        self.assertEqual(declarations(tree), {
            "allowBackup": "false", "backupAgent": '".Agent"',
            "fullBackupContent": "@0x7f010000", "dataExtractionRules": "@0x7f010001",
        })

    def test_backup_content_false_is_explicit(self):
        values = declarations(APP + ATTR + "fullBackupContent(0x010104eb)=false")
        self.assertEqual(values["fullBackupContent"], "false")
        self.assertEqual(values["allowBackup"], "absent")

    def test_only_application_android_attributes(self):
        tree = (APP + "        A: other:allowBackup=false\n"
                "          E: activity (line=3)\n"
                f"            A: {ANDROID}allowBackup(0x01010280)=true\n")
        self.assertEqual(declarations(tree), dict.fromkeys(FIELDS, "absent"))

    def test_unavailable_is_not_absent_or_a_manifest_dump(self):
        for tree in ("", "E: manifest\n", APP + ATTR + "allowBackup=unexpected",
                     APP + "        A: android:allowBackup=true",
                     APP + ATTR + 'backupAgent="invalid agent"',
                     APP + "      E: application (line=3)"):
            with patch("release_backup_manifest.subprocess.check_output", return_value=tree):
                result = backup_summary("aapt2", "fixture.apk")
                self.assertTrue(result.endswith("unavailable"))
                self.assertNotIn("absent", result)
                self.assertNotIn("com.test.fixture", result)

    def test_failed_tool_is_nonblocking_and_quiet(self):
        for error in (FileNotFoundError(), subprocess.TimeoutExpired("aapt2", 30),
                      subprocess.CalledProcessError(1, "aapt2", output="private")):
            with patch("release_backup_manifest.subprocess.check_output", side_effect=error):
                result = backup_summary("aapt2", "fixture.apk")
                self.assertNotIn("private", result)
                self.assertTrue(result.endswith("unavailable"))


if __name__ == "__main__":
    unittest.main()
