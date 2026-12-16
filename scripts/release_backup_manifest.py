"""Report only the explicit application backup attributes in a packaged APK."""
import argparse
import re
import subprocess

FIELDS = ("allowBackup", "fullBackupContent", "dataExtractionRules", "backupAgent")
ANDROID = "http://schemas.android.com/apk/res/android:"
LABEL = "- APK backup declarations (device behavior untested): "


def declarations(tree):
    # aapt2 xmltree emits attributes immediately after the owning element.
    elements = []
    values = {}
    seen_app = False
    in_app = False
    for line in tree.splitlines():
        item = line.lstrip()
        depth = len(line) - len(item)
        if item.startswith("E: "):
            while elements and elements[-1][0] >= depth:
                elements.pop()
            name = item[3:].split(" ", 1)[0]
            if not name or (not elements and name != "manifest"):
                raise ValueError("Unexpected root")
            in_app = name == "application"
            if in_app:
                if seen_app or len(elements) != 1:
                    raise ValueError("Unexpected application")
                seen_app = True
            elements.append((depth, name))
        elif in_app and item:
            if not item.startswith("A: ") or depth != elements[-1][0] + 2:
                raise ValueError("Unexpected attribute format")
            key, separator, value = item[3:].partition("=")
            if not separator:
                raise ValueError("Incomplete attribute")
            key = re.sub(r"\(0x[0-9A-Fa-f]+\)$", "", key)
            if not key.startswith(ANDROID):
                if key.startswith("android:"):
                    raise ValueError("Unexpected namespace format")
                continue
            name = key[len(ANDROID):]
            if name not in FIELDS:
                if any(name.startswith(field) for field in FIELDS):
                    raise ValueError("Unexpected attribute encoding")
                continue
            value = value.split(" (Raw:", 1)[0]
            if name in values or not (
                re.fullmatch(r"@0x[0-9A-Fa-f]{8}", value)
                or (name in FIELDS[:2] and value in ("true", "false"))
                or (name == "backupAgent" and re.fullmatch(r'"[\w.$]+"', value))
            ):
                raise ValueError("Unsupported backup declaration")
            values[name] = value
    if not seen_app:
        raise ValueError("No application in manifest")
    return {field: values.get(field, "absent") for field in FIELDS}


def backup_summary(aapt2, apk):
    try:
        tree = subprocess.check_output(
            [aapt2, "dump", "xmltree", "--file", "AndroidManifest.xml", apk],
            encoding="utf-8", stderr=subprocess.PIPE, timeout=30,
        )
        values = declarations(tree)
    except (OSError, subprocess.SubprocessError, ValueError):
        # Unsupported tooling must not block a verified build or print the manifest.
        return LABEL + "unavailable"
    return LABEL + ", ".join(f"{key}={value}" for key, value in values.items())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk")
    parser.add_argument("--aapt2", default="aapt2")
    args = parser.parse_args()
    print(backup_summary(args.aapt2, args.apk))
