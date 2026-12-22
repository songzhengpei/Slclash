#!/usr/bin/env python3
"""Guardrail checker for SlClash Tools v2 (refactor/tools-v2).

Enforces quantitative boundaries from docs/tools-v2/CHARTER.md so neither
over-engineering nor Mihomo patch bloat can creep back in.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Baseline tag/commit where refactor/tools-v2 branched from.
BASELINE_REF = "v2.2.8"

# Exact v2.2.8 Mihomo patch allowlist (0 new patches allowed without explicit owner approval).
ALLOWED_MIHOMO_PATCHES = {
    "anytls-network-handover.patch",
    "dial-budget.patch",
    "dns-network-handover.patch",
    "https-redirect-guard.patch",
    "mixed-listener-startup.patch",
    "protocol-network-handover.patch",
    "provider-commit-guard.patch",
    "provider-observation.patch",
    "proxy-only-traffic.patch",
    "vpn-runtime-hooks.patch",
}

# Forbidden legacy 7370 over-engineered files/directories.
FORBIDDEN_PATHS = [
    "lib/services/mihomo_config/runtime_schema.dart",
    "lib/services/mihomo_config/runtime_edits.dart",
    "lib/services/mihomo_config/runtime_draft.dart",
    "lib/views/config/runtime_view.dart",
    "lib/views/config/runtime_fields.dart",
    "lib/views/config/runtime_controls.dart",
    "lib/views/config/runtime_protocol_editor.dart",
    "tool/runtime_consumers",
    "docs/runtime-audit",
]

# Scoped directories subject to the <= 500-line single-file limit for new/modified Dart files.
LINE_LIMIT_PREFIXES = (
    "lib/services/mihomo_config/",
    "lib/views/config/",
    "lib/views/tools",
)
MAX_DART_LINES = 500
MAX_PART_GROUP_LINES = 1000

# Jargon strictly banned from user-facing UI string literals in new/modified views.
UI_JARGON_BLACKLIST = [
    "规范化",
    "回读",
    "基线",
    "重放",
    "试算",
    "固定原值",
    "核对依据",
    "兜底规则",
]

MAX_TOOLS_V2_DOCS = 12
MAX_TOOLS_V2_DOCS_BYTES = 512 * 1024

STRING_LITERAL_RE = re.compile(r"""(?:'([^'\\\n]*(?:\\.[^'\\\n]*)*)'|"([^"\\\n]*(?:\\.[^"\\\n]*)*)")""")
PART_DIRECTIVE_RE = re.compile(r"""^\s*part\s+['"]([^'"]+)['"]\s*;""", re.MULTILINE)


def run_git(args: list[str]) -> str:
    res = subprocess.run(
        ["git", *args],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        return ""
    return res.stdout


def changed_files_since_baseline() -> set[str]:
    files: set[str] = set()
    # Committed changes since BASELINE_REF
    out = run_git(["diff", "--name-only", f"{BASELINE_REF}...HEAD"])
    for line in out.splitlines():
        if line.strip():
            files.add(line.strip())
    # Working tree + staged + untracked files (including inside new directories)
    status = run_git(["status", "--porcelain", "-uall"])
    for line in status.splitlines():
        if not line.strip():
            continue
        path = line[3:].strip()
        if " -> " in path:
            path = path.split(" -> ", 1)[1].strip()
        if path:
            files.add(path)
    return files


def check_mihomo_patches(errors: list[str]) -> None:
    patch_dir = ROOT / "core" / "patches" / "mihomo"
    if not patch_dir.is_dir():
        errors.append("Missing core/patches/mihomo directory.")
        return
    actual = {p.name for p in patch_dir.glob("*.patch")}
    extra = sorted(actual - ALLOWED_MIHOMO_PATCHES)
    missing = sorted(ALLOWED_MIHOMO_PATCHES - actual)
    if extra:
        errors.append(
            f"Forbidden new Mihomo patch(es) detected (budget = 0): {', '.join(extra)}"
        )
    if missing:
        errors.append(
            f"Unexpectedly removed baseline Mihomo patch(es): {', '.join(missing)}"
        )
    # Also verify none of the 10 baseline patches were modified.
    diff = run_git(["diff", "--name-only", BASELINE_REF, "--", "core/patches/mihomo/"])
    modified = [line.strip() for line in diff.splitlines() if line.strip().endswith(".patch")]
    if modified:
        errors.append(
            f"Baseline Mihomo patch(es) modified without approval: {', '.join(modified)}"
        )


def check_forbidden_paths(errors: list[str]) -> None:
    for rel in FORBIDDEN_PATHS:
        if (ROOT / rel).exists():
            errors.append(f"Forbidden 7370 artifact present: {rel}")


def check_dart_size_and_parts(changed: set[str], errors: list[str]) -> None:
    scoped_dart = sorted(
        f
        for f in changed
        if f.endswith(".dart")
        and not f.endswith(".g.dart")
        and not f.endswith(".freezed.dart")
        and f.startswith(LINE_LIMIT_PREFIXES)
        and (ROOT / f).is_file()
    )
    for rel in scoped_dart:
        path = ROOT / rel
        lines = path.read_text(encoding="utf-8", errors="ignore").splitlines()
        if len(lines) > MAX_DART_LINES:
            errors.append(
                f"File exceeds {MAX_DART_LINES}-line budget: {rel} ({len(lines)} lines)"
            )
        # Check part-group aggregate size to prevent mega god-classes.
        text = "\n".join(lines)
        parts = PART_DIRECTIVE_RE.findall(text)
        if parts:
            total = len(lines)
            for part_rel in parts:
                part_path = (path.parent / part_rel).resolve()
                if part_path.is_file() and not part_path.name.endswith((".g.dart", ".freezed.dart")):
                    total += len(part_path.read_text(encoding="utf-8", errors="ignore").splitlines())
            if total > MAX_PART_GROUP_LINES:
                errors.append(
                    f"Library + part files exceed {MAX_PART_GROUP_LINES}-line god-class budget: "
                    f"{rel} ({total} total lines across {len(parts) + 1} files)"
                )


def check_ui_jargon(changed: set[str], errors: list[str]) -> None:
    ui_dart = sorted(
        f
        for f in changed
        if f.endswith(".dart")
        and not f.endswith(".g.dart")
        and not f.endswith(".freezed.dart")
        and (f.startswith("lib/views/config/") or f.startswith("lib/views/tools"))
        and (ROOT / f).is_file()
    )
    for rel in ui_dart:
        text = (ROOT / rel).read_text(encoding="utf-8", errors="ignore")
        for line_no, raw_line in enumerate(text.splitlines(), start=1):
            stripped = raw_line.strip()
            if stripped.startswith("//") or stripped.startswith("///"):
                continue
            for m in STRING_LITERAL_RE.finditer(raw_line):
                literal = m.group(1) if m.group(1) is not None else (m.group(2) or "")
                for banned in UI_JARGON_BLACKLIST:
                    if banned in literal:
                        errors.append(
                            f"Banned UI jargon '{banned}' in {rel}:{line_no} -> {literal!r}"
                        )


def check_docs_budget(errors: list[str]) -> None:
    docs_dir = ROOT / "docs" / "tools-v2"
    if not docs_dir.is_dir():
        errors.append("Missing docs/tools-v2 directory.")
        return
    files = [p for p in docs_dir.rglob("*") if p.is_file()]
    if len(files) > MAX_TOOLS_V2_DOCS:
        errors.append(
            f"docs/tools-v2 exceeds file limit ({len(files)} > {MAX_TOOLS_V2_DOCS})"
        )
    total_bytes = sum(p.stat().st_size for p in files)
    if total_bytes > MAX_TOOLS_V2_DOCS_BYTES:
        errors.append(
            f"docs/tools-v2 exceeds size budget ({total_bytes} > {MAX_TOOLS_V2_DOCS_BYTES} bytes)"
        )
    for p in files:
        if p.suffix.lower() not in {".md", ".txt"}:
            errors.append(
                f"Non-text artifact not allowed in docs/tools-v2: {p.relative_to(ROOT)}"
            )


def main() -> int:
    errors: list[str] = []
    changed = changed_files_since_baseline()

    check_mihomo_patches(errors)
    check_forbidden_paths(errors)
    check_dart_size_and_parts(changed, errors)
    check_ui_jargon(changed, errors)
    check_docs_budget(errors)

    if errors:
        print("FAIL: SlClash Tools v2 guardrails violated:\n", file=sys.stderr)
        for item in errors:
            print(f"  - {item}", file=sys.stderr)
        print(
            "\nSee docs/tools-v2/CHARTER.md for rules and budgets.",
            file=sys.stderr,
        )
        return 1

    print(
        "PASS: SlClash Tools v2 guardrails passed "
        f"(10/10 baseline Mihomo patches, {len(changed)} changed file(s) checked)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
