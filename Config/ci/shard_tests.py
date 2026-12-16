#!/usr/bin/env python3
"""Split the Xcode test classes into CI shards, balanced by past run time."""
import argparse
import json
import os
import re
import sys

CLASS_RE = re.compile(r"^\s*(?:final\s+)?(?:public\s+)?class\s+(\w+Tests)\s*:")
SUITE_RE = re.compile(r"^Test Suite '(\w+)' (passed|failed) at ")
SECONDS_RE = re.compile(r" in ([0-9.]+)")


def discover(root):
    """Return {"Target/Class": target} for every test class found under Tests and UITests."""
    found = {}
    for folder, target in (("Tests", "GufyPlayerTests"), ("UITests", "GufyPlayerUITests")):
        base = os.path.join(root, folder)
        for dirpath, _dirs, files in os.walk(base):
            for name in sorted(files):
                if not name.endswith(".swift"):
                    continue
                with open(os.path.join(dirpath, name), encoding="utf-8", errors="replace") as f:
                    for line in f:
                        m = CLASS_RE.match(line)
                        if m:
                            found.setdefault(m.group(1), target)
    # first target seen wins for a class name (Tests is scanned before UITests)
    return {f"{target}/{cls}": target for cls, target in found.items()}


def times_from_log(text, classes):
    """Read per-class seconds out of an xcodebuild log. Retries add up."""
    by_name = {key.split("/", 1)[1]: key for key in classes}
    totals = {}
    lines = text.splitlines()
    for i, line in enumerate(lines[:-1]):
        m = SUITE_RE.match(line)
        if not m or m.group(1) not in by_name:
            continue
        s = SECONDS_RE.search(lines[i + 1])
        if not s:
            continue
        key = by_name[m.group(1)]
        totals[key] = totals.get(key, 0.0) + float(s.group(1))
    return {k: round(v, 1) for k, v in totals.items()}


def assign(keys, times, shards, default=30.0):
    """Greedy longest-first: each class goes to the lightest shard so far."""
    order = sorted(keys, key=lambda k: (-times.get(k, default), k))
    groups = [[] for _ in range(shards)]
    totals = [0.0] * shards
    for key in order:
        i = min(range(shards), key=lambda n: (totals[n], n))
        groups[i].append(key)
        totals[i] += times.get(key, default)
    return [sorted(g) for g in groups]


TARGETS = {"unit": "GufyPlayerTests", "ui": "GufyPlayerUITests"}


def shard_args(groups, index, target=None):
    """xcodebuild arguments for one shard. The last shard skips everything the others run.

    target "unit" or "ui" keeps only that test bundle (empty list when the shard has none),
    so unit tests and UI tests can run in separate xcodebuild runs."""
    bundle = TARGETS[target] if target else None
    if index < len(groups) - 1:
        if not groups[index]:
            raise ValueError("empty shard")
        keys = [k for k in groups[index] if bundle is None or k.startswith(bundle + "/")]
        return ["-only-testing:" + k for k in keys]
    others = [k for n, g in enumerate(groups) if n != index for k in g]
    if bundle is None:
        return ["-skip-testing:" + k for k in sorted(others)]
    skips = ["-skip-testing:" + k for k in sorted(others) if k.startswith(bundle + "/")]
    return ["-only-testing:" + bundle] + skips


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--root", default=".")
    p.add_argument("--shards", type=int, default=4)
    p.add_argument("--index", type=int)
    p.add_argument("--times")
    p.add_argument("--times-from-log")
    p.add_argument("--target", choices=sorted(TARGETS))
    p.add_argument("--list", action="store_true")
    a = p.parse_args()

    classes = discover(a.root)
    if a.list:
        print("\n".join(sorted(classes)))
        return 0
    if a.times_from_log:
        with open(a.times_from_log, encoding="utf-8", errors="replace") as f:
            text = f.read()
        print(json.dumps(times_from_log(text, classes), indent=1, sort_keys=True))
        return 0
    if a.index is None or not 0 <= a.index < a.shards:
        print("--index must be in 0..shards-1", file=sys.stderr)
        return 2
    times = {}
    if a.times and os.path.exists(a.times):
        with open(a.times, encoding="utf-8") as f:
            times = json.load(f)
    try:
        groups = assign(sorted(classes), times, a.shards)
        print("\n".join(shard_args(groups, a.index, a.target)))
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
