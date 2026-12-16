"""Behavioral tests for the public logetl API."""

import json
import os
import pathlib
import tempfile
import unittest

from logetl import analyze


def line(ts, service, status, latency, endpoint, **extra):
    payload = {
        "ts": ts,
        "service": service,
        "status": status,
        "latency_ms": latency,
        "endpoint": endpoint,
    }
    payload.update(extra)
    return json.dumps(payload)


class AnalyzeTestCase(unittest.TestCase):
    def setUp(self):
        self._directory = tempfile.TemporaryDirectory()
        self.addCleanup(self._directory.cleanup)
        self._counter = 0

    def write(self, lines):
        self._counter += 1
        path = os.path.join(self._directory.name, "log-%d.jsonl" % self._counter)
        with open(path, "w", encoding="utf-8") as handle:
            for item in lines:
                handle.write(item)
                handle.write("\n")
        return path


class BasicAnalysisTest(AnalyzeTestCase):
    def test_documented_example(self):
        path = self.write(
            [
                line("2026-03-01T00:04:05Z", "api", 200, 10, "/a"),
                line("2026-03-01T00:04:50Z", "api", 500, 30, "/a"),
            ]
        )
        self.assertEqual(
            analyze(path),
            {
                "total": 2,
                "error_count": 1,
                "error_rate_pct": 50,
                "groups": [
                    {
                        "minute": "2026-03-01T00:04",
                        "service": "api",
                        "status_class": "2xx",
                        "count": 1,
                        "p50_ms": 10,
                        "p95_ms": 10,
                    },
                    {
                        "minute": "2026-03-01T00:04",
                        "service": "api",
                        "status_class": "5xx",
                        "count": 1,
                        "p50_ms": 30,
                        "p95_ms": 30,
                    },
                ],
                "top_endpoints": [{"endpoint": "/a", "count": 2}],
            },
        )

    def test_groups_are_sorted_and_aggregated(self):
        path = self.write(
            [
                line("2026-03-01T00:02:10Z", "web", 302, 5, "/x"),
                line("2026-03-01T00:01:10Z", "web", 200, 7, "/x"),
                line("2026-03-01T00:01:50Z", "api", 200, 9, "/y"),
                line("2026-03-01T00:01:20Z", "api", 201, 11, "/y"),
                line("2026-03-01T00:01:30Z", "api", 503, 13, "/y"),
            ]
        )
        summary = analyze(path)
        self.assertEqual(summary["total"], 5)
        self.assertEqual(summary["error_count"], 1)
        self.assertEqual(
            [
                (
                    item["minute"],
                    item["service"],
                    item["status_class"],
                    item["count"],
                )
                for item in summary["groups"]
            ],
            [
                ("2026-03-01T00:01", "api", "2xx", 2),
                ("2026-03-01T00:01", "api", "5xx", 1),
                ("2026-03-01T00:01", "web", "2xx", 1),
                ("2026-03-01T00:02", "web", "3xx", 1),
            ],
        )

    def test_status_classes(self):
        path = self.write(
            [
                line("2026-03-01T00:00:00Z", "s", 100, 1, "/a"),
                line("2026-03-01T00:00:01Z", "s", 204, 1, "/a"),
                line("2026-03-01T00:00:02Z", "s", 399, 1, "/a"),
                line("2026-03-01T00:00:03Z", "s", 418, 1, "/a"),
                line("2026-03-01T00:00:04Z", "s", 599, 1, "/a"),
                line("2026-03-01T00:00:05Z", "s", 99, 1, "/a"),
                line("2026-03-01T00:00:06Z", "s", 600, 1, "/a"),
            ]
        )
        summary = analyze(path)
        self.assertEqual(summary["total"], 5)
        self.assertEqual(summary["error_count"], 1)
        self.assertEqual(
            [item["status_class"] for item in summary["groups"]],
            ["1xx", "2xx", "3xx", "4xx", "5xx"],
        )


class PercentileTest(AnalyzeTestCase):
    def test_even_group_uses_lower_middle_rank(self):
        path = self.write(
            [
                line("2026-03-01T00:00:00Z", "s", 200, 40, "/a"),
                line("2026-03-01T00:00:01Z", "s", 200, 10, "/a"),
                line("2026-03-01T00:00:02Z", "s", 200, 30, "/a"),
                line("2026-03-01T00:00:03Z", "s", 200, 20, "/a"),
            ]
        )
        group = analyze(path)["groups"][0]
        self.assertEqual(group["count"], 4)
        self.assertEqual(group["p50_ms"], 20)
        self.assertEqual(group["p95_ms"], 40)

    def test_odd_group_and_single_value(self):
        path = self.write(
            [
                line("2026-03-01T00:00:00Z", "s", 200, 1, "/a"),
                line("2026-03-01T00:00:01Z", "s", 200, 3, "/a"),
                line("2026-03-01T00:00:02Z", "s", 200, 5, "/a"),
                line("2026-03-01T00:01:00Z", "s", 200, 77, "/a"),
            ]
        )
        groups = analyze(path)["groups"]
        self.assertEqual((groups[0]["p50_ms"], groups[0]["p95_ms"]), (3, 5))
        self.assertEqual((groups[1]["p50_ms"], groups[1]["p95_ms"]), (77, 77))

    def test_p95_rank_for_twenty_values(self):
        lines = [
            line("2026-03-01T00:00:%02dZ" % second, "s", 200, second, "/a")
            for second in range(1, 21)
        ]
        group = analyze(self.write(lines))["groups"][0]
        self.assertEqual(group["p50_ms"], 10)
        self.assertEqual(group["p95_ms"], 19)


class ErrorRateTest(AnalyzeTestCase):
    def _rate(self, statuses):
        lines = [
            line("2026-03-01T00:00:%02dZ" % (index % 60), "s", status, 1, "/a")
            for index, status in enumerate(statuses)
        ]
        return analyze(self.write(lines))["error_rate_pct"]

    def test_rounding(self):
        self.assertEqual(self._rate([200, 200, 500]), 33)
        self.assertEqual(self._rate([200, 500, 500]), 67)
        self.assertEqual(self._rate([200] * 7 + [500]), 13)
        self.assertEqual(self._rate([200] * 4), 0)
        self.assertEqual(self._rate([]), 0)

    def test_empty_file(self):
        path = self.write(["", "   "])
        self.assertEqual(
            analyze(path),
            {
                "total": 0,
                "error_count": 0,
                "error_rate_pct": 0,
                "groups": [],
                "top_endpoints": [],
            },
        )


class TopEndpointsTest(AnalyzeTestCase):
    def test_limit_and_tie_break(self):
        lines = []
        counts = {"/b": 3, "/a": 3, "/c": 2, "/d": 2, "/e": 1, "/f": 1, "/g": 1}
        for endpoint, count in counts.items():
            for index in range(count):
                lines.append(
                    line(
                        "2026-03-01T00:00:%02dZ" % index,
                        "s",
                        200,
                        1,
                        endpoint,
                    )
                )
        summary = analyze(self.write(lines))
        self.assertEqual(
            summary["top_endpoints"],
            [
                {"endpoint": "/a", "count": 3},
                {"endpoint": "/b", "count": 3},
                {"endpoint": "/c", "count": 2},
                {"endpoint": "/d", "count": 2},
                {"endpoint": "/e", "count": 1},
            ],
        )
        self.assertEqual(summary["total"], 13)


class ValidationTest(AnalyzeTestCase):
    def test_malformed_lines_are_skipped(self):
        valid = line("2026-03-01T00:00:00Z", "s", 200, 5, "/ok")
        path = self.write(
            [
                valid,
                "not json",
                "[1, 2, 3]",
                "   ",
                json.dumps(
                    {"ts": "2026-03-01T00:00:00Z", "service": "s", "status": 200}
                ),
            ]
        )
        summary = analyze(path)
        self.assertEqual(summary["total"], 1)
        self.assertEqual(summary["top_endpoints"], [{"endpoint": "/ok", "count": 1}])

    def test_invalid_timestamps_are_skipped(self):
        stamps = [
            "2026-13-01T00:00:00Z",
            "2026-00-10T00:00:00Z",
            "2026-02-30T00:00:00Z",
            "2023-02-29T00:00:00Z",
            "2026-01-01T24:00:00Z",
            "2026-01-01T00:60:00Z",
            "2026-01-01T00:00:60Z",
            "2026-1-01T00:00:00Z",
            "2026-01-01 00:00:00Z",
            "2026-01-01T00:00:00+00:00",
            "2026-01-01T00:00:00z",
            "0000-01-01T00:00:00Z",
            "2026-01-01T00:00:00Z ",
        ]
        lines = [line(stamp, "s", 200, 1, "/bad") for stamp in stamps]
        summary = analyze(self.write(lines))
        self.assertEqual(summary["total"], 0)

    def test_valid_leap_day_is_accepted(self):
        path = self.write(
            [line("2024-02-29T12:34:56Z", "s", 200, 1, "/leap")]
        )
        summary = analyze(path)
        self.assertEqual(summary["total"], 1)
        self.assertEqual(summary["groups"][0]["minute"], "2024-02-29T12:34")

    def test_wrong_field_types_are_skipped(self):
        good = line("2026-03-01T00:00:00Z", "s", 200, 1, "/a")
        bad_records = [
            {**json.loads(good), "status": True},
            {**json.loads(good), "latency_ms": True},
            {**json.loads(good), "status": 200.0},
            {**json.loads(good), "latency_ms": 1.5},
            {**json.loads(good), "status": -1},
            {**json.loads(good), "latency_ms": -1},
            {**json.loads(good), "service": ""},
            {**json.loads(good), "service": None},
            {**json.loads(good), "endpoint": ""},
            {**json.loads(good), "endpoint": 7},
            {**json.loads(good), "ts": 12345},
        ]
        path = self.write([json.dumps(item) for item in bad_records])
        self.assertEqual(analyze(path)["total"], 0)

    def test_extra_keys_are_ignored(self):
        path = self.write(
            [
                line(
                    "2026-03-01T00:00:00Z",
                    "s",
                    200,
                    1,
                    "/a",
                    request_id="abc",
                    tags=["x"],
                )
            ]
        )
        self.assertEqual(analyze(path)["total"], 1)

    def test_pathlike_and_missing_file(self):
        path = self.write([line("2026-03-01T00:00:00Z", "s", 200, 1, "/a")])
        self.assertEqual(analyze(pathlib.Path(path))["total"], 1)
        with self.assertRaises(FileNotFoundError):
            analyze(os.path.join(self._directory.name, "absent.jsonl"))


if __name__ == "__main__":
    unittest.main()
