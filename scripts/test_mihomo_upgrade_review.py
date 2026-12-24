"""Offline upgrade review tests. Never contact a remote or use the developer index."""
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import check_repo_health
import mihomo_upgrade_review as review


class ReviewTest(unittest.TestCase):
    def test_fields_are_scoped_and_aliases_are_distinct(self):
        example = '''
type DNS struct {
    Enabled bool `yaml:"enabled,omitempty" json:"enable"`
    Skip bool `yaml:"-"`
    // Old bool `yaml:"old"`
}
type Node struct {
    Enabled bool `proxy:"enabled"`
}
'''
        self.assertEqual(review.fields(example), {
            ("DNS", "yaml", "enabled"), ("DNS", "json", "enable"),
            ("Node", "proxy", "enabled"),
        })

    def test_historical_non_yaml_namespaces_and_risks(self):
        for kind, key in (
            ('provider', 'age-secret-key'), ('provider', 'path-in-bundle'),
            ('group', 'empty-fallback'), ('group', 'default-selected'),
            ('provider', 'override-expr'), ('group', 'hash-key'),
            ('inbound', 'quic-version-probe'),
        ):
            src = 'type Options struct {\n X string ' + chr(96) + kind + ':"' + key + ',omitempty"' + chr(96) + '\n}'
            self.assertIn(('Options', kind, key), review.fields(src))
        for key in ('age-secret-key', 'primary-key', 'tls-auth', 'tls-crypt-v2',
                    'header-protection-key', 'identity-secret', 'userkey'):
            self.assertRegex(key, review.SECRET)
        self.assertRegex('85c1798f break: restore original Clash /proxies behavior', review.REMOVAL)

    def test_failed_patch_still_identifies_ui_changes_and_sensitive_fields(self):
        def git(*args):
            if args[0] == "show":
                key = "removed" if args[1].startswith("old:") else "userkey"
                return 'type SnellOption struct {\n A string `proxy:"' + key + '"`\n}'
            if args[0] == "log":
                return "1234567 feat: support a new option"
            if args[1] == "--no-renames":
                return "M\tadapter/outbound/snell.go"
            return "-func Old() error {\n+func New() error {"

        with patch.object(review, "git", side_effect=git), \
                patch.object(review, "patch_preflight", return_value=(["bad.patch"], ["bad.patch"])):
            text, _, risk, conflicts = review.review("old", "new", "v1.19.35", "beta", "@test")
        self.assertEqual(conflicts, ["bad.patch"])
        self.assertEqual(risk, "高")
        for name in ["proxy removed", "proxy userkey", "func Old()", "func New()", "bad.patch"]:
            self.assertIn(name, text)
        self.assertIn("userkey", text.split("### 敏感字段")[1].split("###")[0])
        self.assertNotIn("@test", text)

    def test_ordered_preflight_collects_all_conflicts_and_leaves_checkout_alone(self):
        with tempfile.TemporaryDirectory() as temp:
            core = Path(temp) / "repo"
            core.mkdir()
            def git(*args):
                return subprocess.check_output(["git", "-c", "core.autocrlf=false",
                                                *args], cwd=core)

            git("init", "-q")
            path = core / "file"
            path.write_bytes(b"first\n")
            git("add", "file")
            tree = git("write-tree").decode().strip()
            path.write_bytes(b"local edits\n")
            names = {}
            for name, before, after in [
                ("one", "first", "middle"), ("bad", "missing", "unused"),
                ("two", "middle", "last"), ("bad2", "absent", "unused"),
            ]:
                names[name] = None
                (Path(temp) / name).write_bytes(
                    ("diff --git a/file b/file\n--- a/file\n+++ b/file\n@@ -1 +1 @@\n"
                     f"-{before}\n+{after}\n").encode())
            with patch.object(review, "CORE", core), patch.object(review, "PATCHES", Path(temp)), \
                    patch.object(check_repo_health, "PATCHES", names):
                rows, failed = review.patch_preflight(tree, {"file"})
            self.assertEqual(failed, ["bad", "bad2"])
            self.assertTrue(all("退役" in row for row in rows))
            self.assertEqual(path.read_bytes(), b"local edits\n")
            self.assertEqual(git("write-tree").decode().strip(), tree)


if __name__ == "__main__":
    unittest.main()
