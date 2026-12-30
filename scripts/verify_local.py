#!/usr/bin/env python3
"""Layered local verification entrypoint for SlClash (Windows & Linux).

Default mode runs fast repo-health, Python, and contract checks (~2s).
Pass --analyze and/or --test <paths...> to include Flutter checks as needed.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def _resolve_tool(name: str) -> str:
    if os.name == "nt":
        for candidate in (f"{name}.bat", f"{name}.cmd", f"{name}.exe", name):
            found = shutil.which(candidate)
            if found:
                return found
    found = shutil.which(name)
    if found:
        return found
    raise SystemExit(f"Required tool not found on PATH: {name}")


def _run(label: str, cmd: list[str]) -> None:
    t0 = time.monotonic()
    print(f"\n==> {label}", flush=True)
    proc = subprocess.run(cmd, cwd=str(ROOT), check=False)
    elapsed = time.monotonic() - t0
    if proc.returncode != 0:
        raise SystemExit(proc.returncode)
    print(f"    OK ({elapsed:.2f}s)", flush=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run SlClash local verification checks.")
    parser.add_argument(
        "--analyze",
        action="store_true",
        help="Also run `flutter analyze --no-pub --no-fatal-infos`.",
    )
    parser.add_argument(
        "--test",
        nargs="+",
        metavar="TARGET",
        default=[],
        help="Also run targeted `flutter test --no-pub <TARGET...>`.",
    )
    parser.add_argument(
        "--dart-all",
        action="store_true",
        help="Run full `flutter analyze` and full `flutter test --no-pub`.",
    )
    args = parser.parse_args(argv)

    py = sys.executable
    bash = _resolve_tool("bash")
    start = time.monotonic()

    _run("1/5 Repo health", [py, "-B", "scripts/check_repo_health.py"])
    _run("2/5 Script unit tests", [py, "-B", "-m", "unittest", "discover", "-s", "scripts", "-p", "test_*.py"])
    _run("3/5 ADB MCP tests", [py, "-B", "-m", "unittest", "discover", "-s", "tool", "-p", "test_slclash_adb_mcp.py"])
    _run("4/5 Perf harness tests", [py, "-B", "-m", "unittest", "tools/perf/tests/test_harness.py"])
    _run("5/5 Mihomo core relationship contract", [bash, "scripts/test_mihomo_core_relationship_contract.sh"])

    need_flutter = args.analyze or bool(args.test) or args.dart_all
    if need_flutter:
        flutter = _resolve_tool("flutter")
        if args.analyze or args.dart_all:
            _run("Flutter analyze", [flutter, "analyze", "--no-pub", "--no-fatal-infos"])
        if args.dart_all:
            _run("Flutter test (all)", [flutter, "test", "--no-pub"])
        elif args.test:
            _run("Flutter test (targeted)", [flutter, "test", "--no-pub", *args.test])

    print(f"\nALL SELECTED CHECKS PASSED in {time.monotonic() - start:.2f}s.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
