#!/usr/bin/env python3
"""Read-only repository checks. Run from any directory in a Git checkout."""
from __future__ import annotations

import hashlib
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MAP = "docs/repo-map.md"
PATCH_DIR = "core/patches/mihomo"
LOADER = "plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart"
# SHA-256 of Git contents, in application order. Review changes with the core.
PATCHES = {
    "proxy-only-traffic.patch": "c990484f6689032c4bb49698f64468af0d3b24870a8e7e80dbdeccef1dd58478",
    "vpn-runtime-hooks.patch": "3057012ea9339915ff1b85e49809964e12db7f355636cc292b7f7be89f0100ee",
    "anytls-network-handover.patch": "43103f3db37b392218117aa7af487e0a1cb36eedfc8862cbe962ce968cb580c8",
    "protocol-network-handover.patch": "42fb428549ba273fbe7e9e7e2e47889a3445bd6a7fa6dc443324a3cf919a1789",
    "dial-budget.patch": "e71e587b431774e0f2ae36632960a02604bc11d641e40ad6a13bbd431e9fbbd7",
    "dns-network-handover.patch": "90fbffb4d798060684424c767b0dfd24d86095558e89598186c5a76dee49cd0a",
    "mixed-listener-startup.patch": "7684dec59906da412b1a4f2c5ffb18ce01be62e40516c425cb26873ebfd93e01",
    "provider-commit-guard.patch": "4aa5ed01c83c6f1f7b4d60e87a383068f4c7969ac878b20d20915a9a935ded22",
    "https-redirect-guard.patch": "28a2b43339d31cb8d49be7697fcb0438656b736ecdde1f80e99e9e31533bd428",
    "provider-observation.patch": "29d0b4adcbc225c1ac52aa8ae4b5b1e53a0201e9a41c932e7a2941cd50d3c05c",
    "tailscale-managed-login.patch": "448b12a877ecfd742539efaae4f98e3c9cc6a05e640153d3edf0b728ab8e5ac5",
}
FORBIDDEN = (
    "lib/services/mihomo_config/runtime_schema.dart",
    "lib/services/mihomo_config/runtime_edits.dart",
    "lib/services/mihomo_config/runtime_draft.dart",
    "lib/views/config/runtime_view.dart",
    "lib/views/config/runtime_fields.dart",
    "lib/views/config/runtime_controls.dart",
    "lib/views/config/runtime_protocol_editor.dart",
    "tool/runtime_consumers",
    "docs/runtime-audit",
)
JARGON = re.compile("规范化|回读|基线|重放|试算|固定原值|核对依据|兜底规则")
LITERAL = re.compile(r"""'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*" """, re.X)
UI_RETIRED = True
UI_FILES = ("tool/ui_profile.json", "lib/common/ui_renewal.dart")
UI_REFS = re.compile(
    r"\b(?:SLCLASH_R\d+|SLCLASH_M02|SLCLASH_GLASS_04|SL_DASHBOARD_SURFACE|"
    r"SL_HERO_(?:CONTRAST|IDENTITY|CONTROLS)|SL_NAV_(?:LAB|SHAPE)|SL_SHEET_LAB|"
    r"SL_OVERVIEW_CHART|uiRenewalEnabled|ui_renewal\.dart|ui_profile\.json)\b"
)


def check_patches(root: Path) -> list[str]:
    folder = root / PATCH_DIR
    actual = {p.relative_to(folder).as_posix(): p for p in folder.rglob("*.patch")}
    errors = [f"Unexpected or missing patch: {p}" for p in sorted(actual.keys() ^ PATCHES.keys())]
    for name, path in actual.items():
        if path.is_symlink() or not path.is_file():
            errors.append(f"Expected regular patch file: {name}")
        elif hashlib.sha256(path.read_bytes()).hexdigest() != PATCHES.get(name):
            errors.append(f"Changed patch: {name}")
    order = re.findall(r"""['"]([^'"]+\.patch)['"]""", (root / LOADER).read_text("utf-8"))
    if not PATCHES or order != list(PATCHES):
        errors.append(f"Check the reviewed patch names and loading order in {LOADER}")
    return errors


def check_map(root: Path, name: str = MAP, limit: int = 120) -> list[str]:
    path = root / name
    if not path.is_file():
        return [f"Missing index: {name}"]
    text = path.read_text("utf-8")
    links = re.findall(r"\]\(([^)]*)\)", text)
    errors = []
    if not links or len(text.splitlines()) > limit:
        errors.append(f"{name} requires local links and at most {limit} lines")
    for link in links:
        target = (path.parent / link.split("#")[0]).resolve()
        if not target.is_relative_to(root) or not target.exists():
            errors.append(f"Invalid local link in {name}: {link}")
    return errors


def check_doc_links(root: Path) -> list[str]:
    resolved_root = root.resolve()
    docs = sorted((resolved_root / "docs").glob("*.md")) + [
        resolved_root / "AGENTS.md",
        resolved_root / "README.md",
        resolved_root / "README_EN.md",
    ]
    errors = []
    for path in docs:
        if not path.is_file():
            continue
        rel = path.relative_to(resolved_root).as_posix()
        text = path.read_text("utf-8")
        for link in re.findall(r"\]\(([^)]*)\)", text):
            raw = link.strip()
            if raw.startswith(("http://", "https://", "mailto:", "#")):
                continue
            target_part = raw.split("#", 1)[0].strip()
            if not target_part:
                errors.append(f"Invalid local link in {rel}: {link}")
                continue
            target = (path.parent / target_part).resolve()
            if not target.is_relative_to(resolved_root) or not target.exists():
                errors.append(f"Invalid local link in {rel}: {link}")
    return errors


def inspect_sources(root: Path, files: list[str], retired: bool) -> tuple[list[str], list[tuple[int, str]]]:
    errors = []
    large = []
    for name in FORBIDDEN + (UI_FILES if retired else ()):
        if (root / name).exists():
            errors.append(f"Retired path: {name}")
    if not retired and not (root / UI_FILES[0]).is_file():
        errors.append("UI manifest removed: enable UI_RETIRED and verify all consumers")
    for name in files:
        path = root / name
        if not path.is_file() or path.is_symlink():
            continue
        generated = "/generated/" in name or name.startswith(("lib/l10n/", "docs/_scratch/"))
        manual = not generated and name.endswith((".dart", ".go", ".kt"))
        build_input = name.startswith(("lib/", "test/", ".github/", "tool/", "scripts/", "tools/"))
        if not manual and not (retired and build_input and name.endswith((".yaml", ".yml", ".json", ".sh", ".py"))):
            continue
        text = path.read_text("utf-8")
        count = text.count("\n") + int(bool(text) and not text.endswith("\n"))
        if manual and count > 500:
            large.append((count, name))
        if retired and build_input and name not in ("scripts/check_repo_health.py", "scripts/test_repo_health.py"):
            match = UI_REFS.search(text)
            if match:
                errors.append(f"Retired UI reference {match[0]} in {name}")
        if name.startswith(("lib/views/tools", "lib/views/config/")) and name.endswith(".dart"):
            for i, line in enumerate(text.splitlines(), 1):
                if not line.lstrip().startswith("//") and any(JARGON.search(s) for s in LITERAL.findall(line)):
                    errors.append(f"Review UI wording at {name}:{i}")
    return errors, sorted(large, reverse=True)


FORBIDDEN_TRACKED = re.compile(
    r"(?:^|/)\.env(?:\..+)?$|"
    r"\.(?:jks|keystore|p12|pem|key|apk)$|"
    r"(?:^|/)(?:key\.properties|local\.properties|google-services\.json)$",
    re.IGNORECASE,
)


def check_tracked_secrets(files: list[str]) -> list[str]:
    errors = []
    for name in files:
        norm = name.strip()
        if not norm or norm.endswith(".env.example"):
            continue
        if FORBIDDEN_TRACKED.search(norm):
            errors.append(f"Forbidden tracked secret or build artifact: {norm}")
    return errors


def main() -> int:
    paths = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT,
    ).decode("utf-8").split("\0")
    tracked = subprocess.check_output(
        ["git", "ls-files", "-z"],
        cwd=ROOT,
    ).decode("utf-8").split("\0")
    errors, large = inspect_sources(ROOT, paths, UI_RETIRED)
    errors += check_tracked_secrets(tracked)
    errors += check_patches(ROOT) + check_map(ROOT)
    errors += check_map(ROOT, "core/README.md", 40)
    errors += check_map(ROOT, "android/service/README.md", 80)
    errors += check_doc_links(ROOT)
    errors = list(dict.fromkeys(errors))
    print(f"Review only: {len(large)} handwritten files above 500 lines.")
    for count, name in large:
        print(f"{count:6d}  {name}")
    if errors:
        for message in errors:
            print(message, file=sys.stderr)
        return 1
    print(f"PASS: {len(PATCHES)} patches, repository links and source checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
