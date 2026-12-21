import json
from pathlib import Path
import unittest

from route_evidence import REQUIRED, read_events, report


def read(*records):
    stream = [dict(type="start"), dict(type="allSuites", count=1), *records]
    return read_events(map(json.dumps, stream), Path.cwd(), {"test/example_test.dart"})


suite = dict(type="suite", suite=dict(id=1, path="test/example_test.dart"))
start = dict(type="testStart", test=dict(id=5, suiteID=1, name="private text"))
end = dict(type="testDone", testID=5, result="success", hidden=False, skipped=False)
done = dict(type="done", success=True)


class TestRouteEvidence(unittest.TestCase):
    def test_unfinished_duplicate_and_failed_runs_are_rejected(self):
        for sequence in [
            (suite, start, end),
            (suite, start, done),
            (suite, start, end, end, done),
            (suite, start, end, dict(done, success=False)),
            (suite, start, dict(end, result="error"), done),
            (suite, start, end, done, suite),
        ]:
            with self.assertRaises(ValueError):
                read(*sequence)

    def test_incomplete_suite_list_and_missing_start_are_rejected(self):
        full = [dict(type="start"), dict(type="allSuites", count=1), suite, start, end, done]
        for stream, expected in [
            (full[1:], {"test/example_test.dart"}),
            (full, {"test/example_test.dart", "test/other_test.dart"}),
            (full, {"test/other_test.dart"}),
            (full[:1] + full[2:], {"test/example_test.dart"}),
        ]:
            with self.assertRaises(ValueError):
                read_events(map(json.dumps, stream), Path.cwd(), expected)

    def test_hidden_results_are_excluded(self):
        self.assertEqual(read(suite, start, dict(end, hidden=True), done), [])

    def test_missing_skipped_or_duplicated_assertions_are_rejected(self):
        rows = [dict(id=k, file="test/a.dart", case_contains=k,
                     action="action", remaining="device") for k in sorted(REQUIRED)]
        events = [(("test/a.dart", r["id"] + " private text"), False) for r in rows]
        result = report(rows, events)
        self.assertEqual(len(result), 52)
        self.assertNotIn("private text", repr(result))
        for cases, obs in [(rows[:-1], events), (rows, events[:-1]),
                           (rows, events + [(events[0][0], True)]),
                           (rows + rows[:1], events)]:
            with self.assertRaises(ValueError):
                report(cases, obs)
