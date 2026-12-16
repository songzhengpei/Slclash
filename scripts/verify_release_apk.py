"""Check the final APK against the signing alias and the exact arm64 build."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from zipfile import ZipFile

from release_backup_manifest import backup_summary
from release_source import release_version

CORE = Path("libclash/android/arm64-v8a/libclash.so")
PACKAGED = "lib/arm64-v8a/libclash.so"
REQUIRED_LIBRARIES = {"libclash.so", "libcore.so", "libflutter.so", "libapp.so"}


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def check_cert(output, expected, pin):
    # apksigner labels signers by signature scheme, number or SDK range.
    # Count certificate records before validating the digest, so a malformed
    # second signer cannot silently disappear. Ignore public keys and stamps.
    signers = re.findall(
        r"^[ \t]*(?:V[1234](?:\.1)?[ \t]+)?Signer\b[^\r\n]*?\bcertificate(?:[ \t]+#\d+)?[ \t]+"
        r"SHA-?256[ \t]+digest[ \t]*:[ \t]*([^\r\n]*)",
        output, re.MULTILINE | re.IGNORECASE,
    )
    require(len(signers) == 1, f"Expected one verified APK signer, found {len(signers)}")
    value = signers[0].strip()
    require(re.fullmatch(r"(?:[0-9a-fA-F]{64}|(?:[0-9a-fA-F]{2}:){31}[0-9a-fA-F]{2})", value),
            "Invalid APK signer SHA-256 digest")
    actual = value.replace(":", "").lower()
    require(actual == expected.lower(), "APK signer differs from signing alias")
    if pin:
        require(actual == pin.strip().replace(":", "").lower(), "Signer differs from pinned certificate")
    return actual


def check_manifest(badging, version, baseline):
    require(version == release_version(version), "Expected unprefixed Android version")
    row = next((line for line in badging.splitlines() if line.startswith("package:")), "")
    fields = dict(re.findall(r"(\w+)='([^']*)'", row))
    require(fields.get("name") == "com.slclash.app", "Unexpected release package")
    require(fields.get("versionName") == version, "Version does not match tag")
    code = int(fields["versionCode"])
    require(code > baseline, "Version code did not increase over pubspec")
    return code


def packaged_digest(apk):
    with ZipFile(apk) as archive:
        found = set()
        for entry in archive.infolist():
            if not entry.filename.startswith("lib/") or entry.is_dir():
                continue
            match = re.fullmatch(r"lib/arm64-v8a/([^/]+\.so)", entry.filename)
            require(match and entry.orig_filename == entry.filename,
                    f"Unexpected ABI path: {entry.filename}")
            name = match[1]
            require(name not in found, f"Duplicate native library: {name}")
            found.add(name)
            with archive.open(entry) as source:
                header = source.read(20)
            # ELF64, little endian, ET_DYN, EM_AARCH64.
            require(header[:6] == b"\x7fELF\x02\x01" and header[16:20] == b"\x03\x00\xb7\x00",
                    f"Not an arm64 shared library: {entry.filename}")
        missing = REQUIRED_LIBRARIES - found
        require(not missing, f"Missing required arm64 libraries: {sorted(missing)}")
        with archive.open(PACKAGED) as source:
            return hashlib.file_digest(source, "sha256").hexdigest()


def check_core(core, built, packaged, strip):
    require(digest(core) == built, "Build output changed since core metadata was recorded")
    if packaged == built:
        return "unchanged"
    # Mirror the pinned AGP StripDebugSymbolsRunnable, never strip the original.
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / "libclash.so"
        subprocess.run([strip, "--strip-unneeded", "-o", copy, core], check=True)
        require(digest(copy) == packaged, "Packaged core differs from both raw and stripped build")
    return "llvm-strip --strip-unneeded"


def main():
    env = os.environ
    apk = Path(sys.argv[1])
    tools = Path(env["ANDROID_HOME"]) / "build-tools"
    current = max((p for p in tools.iterdir() if re.fullmatch(r"\d+\.\d+\.\d+", p.name)),
                  key=lambda p: tuple(map(int, p.name.split("."))))
    output = subprocess.check_output(
        [current / "apksigner", "verify", "--print-certs", apk], text=True,
    )
    pin = env.get("PINNED_CERT_SHA256", "")
    cert = check_cert(output, env["SIGNING_CERT_SHA256"], pin)
    badging = subprocess.check_output([current / "aapt2", "dump", "badging", apk], text=True)
    pubspec = Path("pubspec.yaml").read_text(encoding="utf-8")
    baseline = int(re.search(r"^version: .*\+(\d+)\s*$", pubspec, re.MULTILINE)[1])
    code = check_manifest(badging, env["VERSION_NAME"], baseline)
    packaged = packaged_digest(apk)
    strip = Path(env["ANDROID_NDK"]) / "toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"
    mode = check_core(CORE, env["CORE_SHA256"], packaged, strip)
    print("### Verified Android release")
    print(f"- App commit: {env['CANDIDATE']}")
    print(f"- com.slclash.app {env['VERSION_NAME']} ({code}) arm64-v8a")
    print(f"- Signing certificate SHA-256: {cert} (independent pin: {bool(pin)})")
    print(f"- Built core SHA-256: {env['CORE_SHA256']}")
    print(f"- Packaged core SHA-256: {packaged} ({mode})")
    print(f"- APK SHA-256: {digest(apk)}")
    print(backup_summary(current / "aapt2", apk))


if __name__ == "__main__":
    main()
