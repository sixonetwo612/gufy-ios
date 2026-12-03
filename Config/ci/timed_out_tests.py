"""Print an -only-testing argument for each test that hit its time limit.

Prints nothing if any other test failed for good, so a real failure is never retried away.
Usage: python3 timed_out_tests.py build/test.log
"""
import re
import sys

TIMEOUT = re.compile(r"Test Case '-\[(\w+)\.(\w+) (\w+)\]' exceeded execution time allowance")
PASSED = re.compile(r"Test Case '-\[\w+\.(\w+) (\w+)\]' passed")
FAILING = re.compile(r"^\s+(?:-\[)?(\w+)[. ](\w+)(?:\(\))?\]?\s*$")


def retry_args(log):
    timed_out = {}
    for module, cls, test in TIMEOUT.findall(log):
        timed_out[(cls, test)] = f"-only-testing:{module}/{cls}/{test}"
    failing = set()
    if "Failing tests:" in log:
        for line in log.rsplit("Failing tests:", 1)[1].splitlines()[1:]:
            if not line.strip():
                break
            match = FAILING.match(line)
            if not match:
                return []
            failing.add(match.groups())
    failing -= set(PASSED.findall(log))  # passed on Xcode's own retry
    if not failing or not failing <= set(timed_out):
        return []
    return [timed_out[key] for key in sorted(failing)]


if __name__ == "__main__":
    with open(sys.argv[1], errors="replace") as f:
        print("\n".join(retry_args(f.read())))
