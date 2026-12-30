"""Negative controls in an isolated directory. No writes to the checkout."""
import shutil
from pathlib import Path
import tempfile
import unittest

import check_repo_health as health


class RepositoryChecks(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()

    def write(self, name, value):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value, encoding="utf-8")
        return path

    def test_patch_replacement_and_order(self):
        folder = self.root / health.PATCH_DIR
        shutil.copytree(health.ROOT / health.PATCH_DIR, folder)
        original = (health.ROOT / health.LOADER).read_text("utf-8")
        loader = self.write(health.LOADER, original)
        self.assertEqual(health.check_patches(self.root), [])
        first, second = list(health.PATCHES)[:2]
        loader.write_text(original.replace(first, second), encoding="utf-8")
        self.assertTrue(health.check_patches(self.root))
        loader.write_text(original, encoding="utf-8")
        path = folder / first
        path.write_bytes((folder / second).read_bytes())
        self.assertEqual(len(list(folder.glob("*.patch"))), len(health.PATCHES))
        self.assertIn(f"Changed patch: {first}", health.check_patches(self.root))
        path.rename(folder / "replacement.patch")
        self.assertTrue(health.check_patches(self.root))

    def test_broken_map_and_escape(self):
        self.write("lib/page.dart", "")
        self.write(health.MAP, "[page](../lib/page.dart)")
        self.assertEqual(health.check_map(self.root), [])
        self.write(health.MAP, "[page](../lib/missing.dart) [outside](../../)")
        self.assertEqual(len(health.check_map(self.root)), 2)

    def test_doc_links_ignore_external_and_anchors_and_catch_broken(self):
        self.write("lib/page.dart", "")
        self.write("docs/guide.md", (
            "[code](../lib/page.dart#L1) "
            "[web](https://example.com) "
            "[http](http://example.com) "
            "[mail](mailto:test@example.com) "
            "[sec](#section)\n"
        ))
        self.write("README.md", "[guide](docs/guide.md) [site](https://example.com)\n")
        self.write("README_EN.md", "[guide](docs/guide.md#sec)\n")
        self.write("docs/_scratch/wip.md", "[ignored](../lib/missing.dart)\n")
        self.assertEqual(health.check_doc_links(self.root), [])
        self.write("docs/guide.md", "[missing](../lib/missing.dart) [escape](../../)\n")
        self.write("README.md", "[missing](docs/missing.md)\n")
        self.write("README_EN.md", "[empty]()\n")
        errors = health.check_doc_links(self.root)
        self.assertEqual(len(errors), 4)
        self.assertTrue(any("docs/guide.md: ../lib/missing.dart" in e for e in errors))
        self.assertTrue(any("docs/guide.md: ../../" in e for e in errors))
        self.assertTrue(any("README.md: docs/missing.md" in e for e in errors))
        self.assertTrue(any("README_EN.md: " in e for e in errors))

    def test_native_index_missing_or_over_limit(self):
        path = "core/README.md"
        self.assertTrue(health.check_map(self.root, path, 40))
        index = self.write(path, "[core](./)\n" * 40)
        self.assertEqual(health.check_map(self.root, path, 40), [])
        index.write_text("[core](./)\n" * 41, encoding="utf-8")
        self.assertTrue(health.check_map(self.root, path, 40))

    def test_sizes_are_advisory(self):
        files = ["lib/page.dart", "lib/generated/code.dart", "lib/l10n/generated.dart"]
        for path in files:
            self.write(path, "x\n" * 500 + "x")
        errors, large = health.inspect_sources(self.root, files, True)
        self.assertEqual(errors, [])
        self.assertEqual(large, [(501, "lib/page.dart")])

    def test_ui_toggle_retirement(self):
        path = "lib/page.dart"
        self.write(path, "const x = bool.fromEnvironment('SLCLASH_R99');")
        self.write("tool/ui_profile.json", "{}")
        self.assertFalse(health.inspect_sources(self.root, [path], False)[0])
        self.assertEqual(len(health.inspect_sources(self.root, [path], True)[0]), 2)
        workflow = ".github/workflows/check.yml"
        self.write(workflow, "run: flutter test --dart-define-from-file=tool/ui_profile.json")
        self.assertTrue(any(workflow in e for e in health.inspect_sources(self.root, [workflow], True)[0]))

    def test_legacy_files_and_visible_terms(self):
        self.write(health.FORBIDDEN[0], "")
        path = "lib/views/tools.dart"
        self.write(path, "// '基线'\nText('基线')")
        errors, _ = health.inspect_sources(self.root, [path], True)
        self.assertEqual(len(errors), 2)
        self.assertTrue(any(f"{path}:2" in e for e in errors))

    def test_agents_md_links_and_tracked_secrets(self):
        self.write("docs/guide.md", "")
        self.write("AGENTS.md", "[ok](docs/guide.md) [broken](docs/missing.md)\n")
        doc_errors = health.check_doc_links(self.root)
        self.assertEqual(len(doc_errors), 1)
        self.assertIn("AGENTS.md: docs/missing.md", doc_errors[0])

        secret_errors = health.check_tracked_secrets([
            ".env.example",
            "lib/main.dart",
            ".env",
            "android/key.properties",
            "android/app/release.jks",
            "build/app-release.apk",
        ])
        self.assertEqual(len(secret_errors), 4)
        self.assertTrue(any(".env" in e for e in secret_errors))
        self.assertTrue(any("key.properties" in e for e in secret_errors))
        self.assertTrue(any("release.jks" in e for e in secret_errors))
        self.assertTrue(any("app-release.apk" in e for e in secret_errors))


if __name__ == "__main__":
    unittest.main()
