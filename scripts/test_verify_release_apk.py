"""Synthetic package and signing evidence tests. No credentials or SDK needed."""
import io
from pathlib import Path
import struct
import tempfile
import unittest
import warnings
from unittest.mock import patch
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from verify_release_apk import (
    PACKAGED, check_cert, check_core, check_manifest, digest, packaged_digest,
)


HEADER = b"\x7fELF\x02\x01" + bytes(10) + b"\x03\x00\xb7\x00"


def elf(align=16384, address=16384, kind=1):
    header = bytearray(64)
    header[:20] = HEADER
    struct.pack_into("<Q", header, 32, 64)
    struct.pack_into("<HH", header, 54, 56, 2)
    return (bytes(header)
            + struct.pack("<IIQQQQQQ", kind, 5, 0, 0, 0, 176, 176, 16384)
            + struct.pack("<IIQQQQQQ", kind, 6, 0, address, 0, 16, 16, align))


ARM = elf()
WRONG_CPU = ARM[:18] + b"\x3e\x00" + ARM[20:]
CERT = "ab" * 32
OUTPUT = f"Signer #1 certificate SHA-256 digest: {CERT}\n"
BADGING = "package: name='com.slclash.app' versionCode='1200' versionName='1.2.3'\n"
LIBS = {f"lib/arm64-v8a/{name}.so": ARM for name in ("libclash", "libcore", "libflutter", "libapp")}
QUICKJS = "lib/arm64-v8a/libfastdev_quickjs_runtime.so"
LIBS[QUICKJS] = ARM


def package(entries, extra=None):
    data = io.BytesIO()
    with ZipFile(data, "w", compression=ZIP_DEFLATED) as archive:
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
                    entries["lib/arm64-v8a/libapp.so"] = WRONG_CPU
                apk = package(entries, extra if extra != "-" else None)
                try:
                    check_manifest(BADGING.replace("1.2.3", version), version, 1)
                    packaged_digest(apk)
                except SystemExit as error:
                    self.assertEqual(accepted, "no", str(error))
                else:
                    self.assertEqual(accepted, "yes")

    def test_short_header_or_wrong_machine_in_core(self):
        for body in (HEADER[:-1], WRONG_CPU):
            with self.assertRaisesRegex(SystemExit, "Not an arm64"):
                packaged_digest(package({**LIBS, PACKAGED: body}))

    def test_all_load_segments_and_required_runtime(self):
        with self.assertRaisesRegex(SystemExit, "Missing.*libfastdev_quickjs_runtime"):
            packaged_digest(package({k: v for k, v in LIBS.items() if k != QUICKJS}))
        for body in (elf(4096), elf(24576, 24576), elf(address=4096), elf(kind=4), ARM[:-1]):
            with self.subTest(body=body), self.assertRaisesRegex(SystemExit, "libextra.so"):
                packaged_digest(package({**LIBS, "lib/arm64-v8a/libextra.so": body}))
        packaged_digest(package({**LIBS, QUICKJS: elf(65536, 65536)}))

    def test_stored_payload_alignment(self):
        stored = ZipInfo(QUICKJS)
        entries = {stored: ARM, **{k: v for k, v in LIBS.items() if k != QUICKJS}}
        with self.assertRaisesRegex(SystemExit, "libfastdev_quickjs_runtime.so ZIP"):
            packaged_digest(package(entries))
        padding = 16384 - 30 - len(QUICKJS) - 4
        stored.extra = struct.pack("<HH", 0xffff, padding) + bytes(padding)
        packaged_digest(package(entries))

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
