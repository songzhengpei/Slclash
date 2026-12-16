"""Synthetic package and signing evidence tests. No credentials or SDK needed."""
import io
from pathlib import Path
import tempfile
import unittest
import warnings
from unittest.mock import patch
from zipfile import ZipFile

from verify_release_apk import (
    PACKAGED, check_cert, check_core, check_manifest, digest, packaged_digest,
)


ARM = b"\x7fELF\x02\x01" + bytes(10) + b"\x03\x00\xb7\x00"
CERT = "ab" * 32
OUTPUT = f"Signer #1 certificate SHA-256 digest: {CERT}\n"
BADGING = "package: name='com.slclash.app' versionCode='1200' versionName='1.2.3'\n"
LIBS = {f"lib/arm64-v8a/{name}.so": ARM for name in ("libclash", "libcore", "libflutter", "libapp")}


def package(entries, extra=None):
    data = io.BytesIO()
    with ZipFile(data, "w") as archive:
        for path, content in entries.items():
            archive.writestr(path, content)
        if extra is not None:
            with warnings.catch_warnings():
                warnings.filterwarnings("ignore", message="Duplicate name:")
                archive.writestr(extra, ARM)
    return data


class VerifyApkTest(unittest.TestCase):
    def test_signer_matches_alias_and_optional_independent_pin(self):
        self.assertEqual(check_cert(OUTPUT, CERT, ""), CERT)
        self.assertEqual(check_cert(OUTPUT, CERT, ":".join(["AB"] * 32)), CERT)
        for output, alias, pin in [("", CERT, ""), (OUTPUT * 2, CERT, ""),
                                   (OUTPUT, "cd" * 32, ""), (OUTPUT, CERT, "cd" * 32)]:
            with self.assertRaises(SystemExit):
                check_cert(output, alias, pin)

    def test_build_tools_v2_signer(self):
        output = f"V2 Signer: certificate SHA-256 digest: {CERT}\n"
        self.assertEqual(check_cert(output, CERT, CERT), CERT)
        with self.assertRaises(SystemExit):
            check_cert(output + OUTPUT, CERT, CERT)

    def test_signer_labels_and_unrelated_digests(self):
        sdk = "Signer (minSdkVersion=33, maxSdkVersion=2147483647)"
        other = (f"Signer #1 public key SHA-256 digest: {CERT}\n"
                 f"Source Stamp Signer certificate SHA-256 digest: {CERT}\n")
        self.assertEqual(check_cert(other + OUTPUT.replace("Signer #1", sdk), CERT, CERT), CERT)
        colon = ":".join(["AB"] * 32)
        self.assertEqual(check_cert(f"  Signer #1 certificate SHA256 digest:  {colon}\r\n",
                                    CERT, ""), CERT)
        for output in (other, OUTPUT + OUTPUT.replace("Signer #1", sdk),
                       OUTPUT + OUTPUT.replace(CERT, "bad"), OUTPUT.replace(CERT, "00:")):
            with self.assertRaises(SystemExit):
                check_cert(output, CERT, "")

    def test_package_and_version(self):
        self.assertEqual(check_manifest(BADGING, "1.2.3", 1), 1200)
        with self.assertRaises(SystemExit):
            check_manifest(BADGING.replace(".app", ".app.dev"), "1.2.3", 1)
        with self.assertRaises(SystemExit):
            check_manifest(BADGING, "1.2.4", 1)
        with self.assertRaises(SystemExit):
            check_manifest(BADGING, "1.2.3", 1200)

    def test_same_packages_as_android_updater(self):
        cases = Path(__file__).parent / "testdata/update_apk_cases.tsv"
        rows = [row for row in cases.read_text(encoding="utf-8").splitlines()
                if row and not row.startswith("#")]
        self.assertTrue(rows)
        for row in rows:
            with self.subTest(row=row):
                accepted, version, omit, extra, wrong_cpu = row.split("\t")
                entries = LIBS.copy()
                if omit != "-":
                    del entries[f"lib/arm64-v8a/{omit}"]
                if wrong_cpu == "yes":
                    entries["lib/arm64-v8a/libapp.so"] = ARM[:-2] + b"\x3e\x00"
                apk = package(entries, extra if extra != "-" else None)
                try:
                    check_manifest(BADGING.replace("1.2.3", version), version, 1)
                    packaged_digest(apk)
                except SystemExit as error:
                    self.assertEqual(accepted, "no", str(error))
                else:
                    self.assertEqual(accepted, "yes")

    def test_short_header_or_wrong_machine_in_core(self):
        for body in (ARM[:-1], ARM[:-2] + b"\x3e\x00"):
            with self.assertRaisesRegex(SystemExit, "Not an arm64"):
                packaged_digest(package({**LIBS, PACKAGED: body}))

    def test_check_raw_and_reproducible_strip_only(self):
        raw = ARM + b"symbols"
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "libclash.so"
            path.write_bytes(raw)
            built = digest(path)
            actual = packaged_digest(package({**LIBS, PACKAGED: raw}))
            self.assertEqual(check_core(path, built, actual, "strip"), "unchanged")

            def strip(args, check):
                self.assertEqual(args[:3], ["strip", "--strip-unneeded", "-o"])
                self.assertEqual(args[-1], path)
                self.assertTrue(check)
                args[3].write_bytes(ARM)

            with patch("verify_release_apk.subprocess.run", side_effect=strip):
                stripped = packaged_digest(package(LIBS))
                self.assertIn("--strip-unneeded", check_core(path, built, stripped, "strip"))
                with self.assertRaises(SystemExit):
                    check_core(path, built, "0" * 64, "strip")
            path.write_bytes(ARM)
            with self.assertRaises(SystemExit):
                check_core(path, built, stripped, "strip")


if __name__ == "__main__":
    unittest.main()
