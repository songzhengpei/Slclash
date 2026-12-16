"""Synthetic package and signing evidence tests. No credentials or SDK needed."""
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from verify_release_apk import (
    PACKAGED, check_cert, check_core, check_manifest, digest, packaged_digest,
)


ARM = b"\x7fELF\x02\x01" + bytes(10) + b"\x03\x00\xb7\x00"
CERT = "ab" * 32
OUTPUT = f"Signer #1 certificate SHA-256 digest: {CERT}\n"
BADGING = "package: name='com.slclash.app' versionCode='1200' versionName='1.2.3'\n"


def package(entries):
    data = io.BytesIO()
    with ZipFile(data, "w") as archive:
        for path, content in entries.items():
            archive.writestr(path, content)
    return data


class VerifyApkTest(unittest.TestCase):
    def test_signer_matches_alias_and_optional_independent_pin(self):
        self.assertEqual(check_cert(OUTPUT, CERT, ""), CERT)
        self.assertEqual(check_cert(OUTPUT, CERT, ":".join(["AB"] * 32)), CERT)
        for output, alias, pin in [("", CERT, ""), (OUTPUT * 2, CERT, ""),
                                   (OUTPUT, "cd" * 32, ""), (OUTPUT, CERT, "cd" * 32)]:
            with self.assertRaises(SystemExit):
                check_cert(output, alias, pin)

    def test_package_and_version(self):
        self.assertEqual(check_manifest(BADGING, "1.2.3", 1), 1200)
        with self.assertRaises(SystemExit):
            check_manifest(BADGING.replace(".app", ".app.dev"), "1.2.3", 1)
        with self.assertRaises(SystemExit):
            check_manifest(BADGING, "1.2.4", 1)
        with self.assertRaises(SystemExit):
            check_manifest(BADGING, "1.2.3", 1200)

    def test_reject_missing_core_unexpected_abi_and_wrong_elf_machine(self):
        for entries in ({}, {PACKAGED: ARM, "lib/x86/libfoo.so": ARM},
                        {PACKAGED: ARM[:-2] + b"\x3e\x00"}):
            with self.assertRaises(SystemExit):
                packaged_digest(package(entries))

    def test_check_raw_and_reproducible_strip_only(self):
        raw = ARM + b"symbols"
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "libclash.so"
            path.write_bytes(raw)
            built = digest(path)
            actual = packaged_digest(package({PACKAGED: raw}))
            self.assertEqual(check_core(path, built, actual, "strip"), "unchanged")

            def strip(args, check):
                self.assertEqual(args[:3], ["strip", "--strip-unneeded", "-o"])
                self.assertEqual(args[-1], path)
                self.assertTrue(check)
                args[3].write_bytes(ARM)

            with patch("verify_release_apk.subprocess.run", side_effect=strip):
                stripped = packaged_digest(package({PACKAGED: ARM}))
                self.assertIn("--strip-unneeded", check_core(path, built, stripped, "strip"))
                with self.assertRaises(SystemExit):
                    check_core(path, built, "0" * 64, "strip")
            path.write_bytes(ARM)
            with self.assertRaises(SystemExit):
                check_core(path, built, stripped, "strip")


if __name__ == "__main__":
    unittest.main()
