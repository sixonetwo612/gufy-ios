import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import match_stalls  # noqa: E402


def job(shard, ts, text):
    return "test (%d)\tRun tests\t2026-12-13T%sZ %s" % (shard, ts, text)


JOB = [
    job(0, "01:00:00.0000000", "Test Case '-[M.C A]' started (Iteration 1 of 2)."),
    job(0, "01:00:30.0000000", "Test Case '-[M.C A]' passed (30.000 seconds)."),
    job(0, "01:00:31.0000000", "Test Case '-[M.C B]' started."),
    job(1, "01:00:32.0000000", "Test Case '-[M.C Z]' started."),
    job(0, "01:01:31.0000000", "Test Case '-[M.C B]' failed (60.000 seconds)."),
]


def hms(t):
    return t.strftime("%H:%M:%S")


class MatchStallsTests(unittest.TestCase):
    def setUp(self):
        self.intervals = match_stalls.parse_job_log(JOB, 0)

    def test_parse_job_log(self):
        iv = self.intervals
        self.assertEqual([i["name"] for i in iv], ["M.C.A", "M.C.B"])
        self.assertEqual((hms(iv[0]["start"]), hms(iv[0]["end"])), ("01:00:00", "01:00:30"))
        self.assertEqual((hms(iv[1]["start"]), hms(iv[1]["end"])), ("01:00:31", "01:01:31"))
        self.assertEqual(iv[0]["iteration"], 1)

    def test_stall_in_b_only(self):
        stalls = match_stalls.parse_stalls(
            ["2026-12-13T01:00:50Z main stall: ended after 10000 ms"], 5000)
        self.assertEqual((hms(stalls[0]["start"]), hms(stalls[0]["end"])), ("01:00:40", "01:00:50"))
        m = match_stalls.match(stalls, self.intervals)
        self.assertEqual([t["name"] for t in m[0]["tests"]], ["M.C.B"])

    def test_stall_across_two_tests(self):
        stalls = match_stalls.parse_stalls(
            ["2026-12-13T01:00:35Z main stall: ended after 8000 ms"], 5000)
        self.assertEqual((hms(stalls[0]["start"]), hms(stalls[0]["end"])), ("01:00:27", "01:00:35"))
        m = match_stalls.match(stalls, self.intervals)
        self.assertEqual([t["name"] for t in m[0]["tests"]], ["M.C.A", "M.C.B"])

    def test_short_stall_dropped(self):
        self.assertEqual(match_stalls.parse_stalls(
            ["2026-12-13T01:00:50Z main stall: ended after 1361 ms"], 5000), [])

    def test_tail_kept(self):
        stalls = match_stalls.parse_stalls(
            ["2026-12-13T01:00:50Z main stall: ended after 7000 ms, layouts 40 (3.4/s)"], 5000)
        self.assertEqual(stalls[0]["rest"], ", layouts 40 (3.4/s)")

    def test_other_lines_ignored(self):
        self.assertEqual(match_stalls.parse_stalls(
            ["2026-12-13T01:00:50Z main stall: busy 5 s", "    0 frame foo"], 0), [])


if __name__ == "__main__":
    unittest.main()
