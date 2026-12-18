#!/usr/bin/env python3
"""For each main-thread stall in gufy.log, say which UI test was running.

Usage:
  match_stalls.py --job-log JOBLOG --gufy-log GUFYLOG [--shard N] [--min-ms 5000]
"""
import argparse
import re
from datetime import datetime, timedelta, timezone

# Job log line: <job>\t<step>\t<timestamp> <text>
JOB_LINE = re.compile(r"^([^\t]*)\t([^\t]*)\t(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(\.\d+)?Z (.*)$")
STARTED = re.compile(r"Test Case '-\[(\S+) (\S+)\]' started(?: \(Iteration (\d+) of \d+\))?")
FINISHED = re.compile(r"Test Case '-\[(\S+) (\S+)\]' (passed|failed)")
EXCEEDED = re.compile(r"-\[(\S+) (\S+)\].*exceeded")
STALL = re.compile(r"^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)Z main stall: ended after (\d+) ms(.*)$")


def _time(stamp, frac):
    t = datetime.strptime(stamp, "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
    if frac:
        t += timedelta(microseconds=int(float("0" + frac) * 1_000_000))
    return t


def parse_job_log(lines, shard=None):
    """Return a list of dicts: name, iteration, start, end, result."""
    intervals = []
    open_by_name = {}
    for line in lines:
        m = JOB_LINE.match(line.rstrip("\n"))
        if not m:
            continue
        job, _step, stamp, frac, text = m.groups()
        if shard is not None and job != "test (%d)" % shard:
            continue
        when = _time(stamp, frac)
        s = STARTED.search(text)
        if s:
            name = "%s.%s" % (s.group(1), s.group(2))
            # A new test starting closes any test still open without an end.
            for iv in open_by_name.values():
                if iv["end"] is None:
                    iv["end"] = when
            open_by_name = {}
            iv = {"name": name, "iteration": int(s.group(3) or 1),
                  "start": when, "end": None, "result": None}
            intervals.append(iv)
            open_by_name[name] = iv
            continue
        f = FINISHED.search(text)
        if f:
            name = "%s.%s" % (f.group(1), f.group(2))
            iv = open_by_name.get(name)
            if iv and iv["end"] is None:
                iv["end"] = when
                iv["result"] = f.group(3)
            continue
        e = EXCEEDED.search(text)
        if e:
            iv = open_by_name.get("%s.%s" % (e.group(1), e.group(2)))
            if iv and iv["result"] is None:
                iv["result"] = "exceeded"
    # Anything still open ends at the last time seen for it (its own start).
    for iv in intervals:
        if iv["end"] is None:
            iv["end"] = iv["start"]
    return intervals


def parse_stalls(lines, min_ms=5000):
    """Return a list of dicts: start, end, ms, rest, sorted by start."""
    stalls = []
    last = None  # the previous "ended after" stall, for its "top layouts" lines
    for line in lines:
        if line.startswith(("    top layouts: ", "    top changes: ", "      shapes: ")) and last is not None:
            last["top"].append(line.strip())
            continue
        m = STALL.match(line.rstrip("\n"))
        if not m:
            if not line.startswith("    "):
                last = None
            continue
        last = None
        ms = int(m.group(2))
        if ms < min_ms:
            continue
        end = _time(m.group(1), None)
        last = {"start": end - timedelta(milliseconds=ms), "end": end,
                "ms": ms, "rest": m.group(3), "top": []}
        stalls.append(last)
    stalls.sort(key=lambda s: s["start"])
    return stalls


def match(stalls, intervals):
    """Return stalls with a 'tests' list of intervals that overlap each one."""
    out = []
    for s in stalls:
        tests = [iv for iv in intervals
                 if iv["start"] < s["end"] and iv["end"] >= s["start"]]
        out.append(dict(s, tests=tests))
    return out


def _hms(t):
    return t.strftime("%H:%M:%S")


def format_match(m):
    if m["tests"]:
        who = ", ".join("%s (iteration %d)" % (t["name"], t["iteration"]) for t in m["tests"])
    else:
        who = "(no test running)"
    line = "%s-%s %d ms  %s  | %s" % (_hms(m["start"]), _hms(m["end"]), m["ms"], who,
                                      m["rest"].lstrip())
    return "\n".join([line] + ["    " + t for t in m.get("top", [])])


def summary(matched):
    if not matched:
        return "0 stalls"
    time_by_test = {}
    for m in matched:
        for t in m["tests"]:
            time_by_test[t["name"]] = time_by_test.get(t["name"], 0) + m["ms"]
    line = "%d stalls, max %d ms" % (len(matched), max(m["ms"] for m in matched))
    if time_by_test:
        name = max(time_by_test, key=time_by_test.get)
        line += ", most stall time: %s (%d ms)" % (name, time_by_test[name])
    return line


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--job-log", required=True)
    p.add_argument("--gufy-log", required=True)
    p.add_argument("--shard", type=int)
    p.add_argument("--min-ms", type=int, default=5000)
    a = p.parse_args()
    with open(a.job_log, errors="replace") as f:
        intervals = parse_job_log(f, a.shard)
    with open(a.gufy_log, errors="replace") as f:
        stalls = parse_stalls(f, a.min_ms)
    matched = match(stalls, intervals)
    for m in matched:
        print(format_match(m))
    print(summary(matched))


if __name__ == "__main__":
    main()
