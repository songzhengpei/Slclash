"""Check specific route assertions against a local Flutter JSON event stream.

Run in the source checkout that produced the stream. Test stdout, names, stack
traces and absolute paths are never copied into the public report.
"""
import argparse
import csv
import json
from pathlib import Path

BASE = Path("docs/runtime-audit/after-7350")
REQUIRED = {f"{prefix}{i:02d}" for prefix, n in
            [("H", 12), ("P", 4), ("S", 9), ("T", 18), ("R", 9)]
            for i in range(1, n + 1)}


def read_events(lines, root, expected):
    suites, started, finished = {}, {}, {}
    begun = done = False
    count = None
    for line in lines:
        if done:
            raise ValueError("unexpected data after the run")
        record = json.loads(line)
        kind = record["type"]
        if kind == "start":
            if begun:
                raise ValueError("multiple runs in the same file")
            begun = True
        elif not begun:
            raise ValueError("missing start of run")
        elif kind == "allSuites":
            if count is not None:
                raise ValueError("duplicate suite count")
            count = record["count"]
        elif kind == "suite":
            suite = record["suite"]
            path = Path(suite["path"]).resolve()
            if not path.is_relative_to(root) or suite["id"] in suites:
                raise ValueError("unknown checkout or duplicate suite")
            suites[suite["id"]] = path.relative_to(root).as_posix()
        elif kind == "testStart":
            test = record["test"]
            if test["id"] in started:
                raise ValueError("duplicate test")
            started[test["id"]] = (suites[test["suiteID"]], test["name"])
        elif kind == "testDone":
            key = record["testID"]
            if key not in started or key in finished or record["result"] != "success":
                raise ValueError("failed or unmatched test result")
            finished[key] = record["hidden"], record["skipped"]
        elif kind == "done":
            if record["success"] is not True:
                raise ValueError("test run failed")
            done = True
    if not done or not started or started.keys() != finished.keys():
        raise ValueError("test run incomplete")
    if count != len(expected) or len(suites) != count or set(suites.values()) != expected:
        raise ValueError("expected one full run of all repository test files")
    return [(started[k], skipped) for k, (hidden, skipped) in finished.items()
            if not hidden]


def report(rows, events):
    if {row["id"] for row in rows} != REQUIRED:
        raise ValueError("route list changed or incomplete")
    results = []
    used = set()
    for row in rows:
        route, file, term = row["id"], row["file"], row["case_contains"]
        if not term.strip() or not row["action"].strip() or not row["remaining"].strip():
            raise ValueError(f"{route}: missing assertion or verification limit")
        selected = {i for i, ((suite, name), _) in enumerate(events)
                    if file == suite and term in name}
        if not selected or any(events[i][1] for i in selected):
            raise ValueError(f"{route}: required case missing or skipped in {file}")
        if used & selected:
            raise ValueError(f"{route}: overlapping assertions, use a narrower case name")
        used.update(selected)
        results.append((route, row["action"], len(selected), file, row["remaining"]))
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("events", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with args.events.open(encoding="utf-8") as stream:
        expected = {p.as_posix() for p in Path("test").rglob("*_test.dart")}
        events = read_events(stream, Path.cwd().resolve(), expected)
    with (BASE / "route-cases.tsv").open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    results = report(rows, events)
    text = "编号\t已核对动作\t通过用例数\t测试文件\t尚待核对\n"
    text += "".join("\t".join(map(str, row)) + "\n" for row in results)
    out = BASE / "route-results.tsv"
    if args.check:
        if text != out.read_text(encoding="utf-8"):
            raise SystemExit("route evidence changed, inspect before regenerating")
    else:
        out.write_text(text, encoding="utf-8")
    print(f"{len(REQUIRED)} routes, {len(results)} assertions, "
          f"{sum(r[2] for r in results)} matching cases")


if __name__ == "__main__":
    main()
