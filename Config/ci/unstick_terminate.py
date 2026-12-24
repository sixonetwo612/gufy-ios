"""On CI the simulator sometimes ignores the request to stop the app before a new launch,
and XCTest fails the test after 60 s with "Failed to terminate xyz.gufy.player:PID".
Simulator apps are ordinary Mac processes, so this script follows the growing test log
and kills that PID itself after a short wait.
"""
import argparse
import os
import re
import signal
import subprocess
import sys
import time


TERMINATE_RE = re.compile(r"^\s+t =\s+[\d.]+s\s+Terminate xyz\.gufy\.player:(\d+)\s*$")
PROGRESS_RE = re.compile(r"^\s+t =\s+[\d.]+s\s|^Test Case |Failed to terminate")


class Tracker:
    """Tracks PID termination events from test logs."""

    def __init__(self):
        self.pid = None
        self.since = None

    def feed(self, line, now):
        """Feed a log line and current time.
        If TERMINATE_RE matches, set pid and since.
        If PROGRESS_RE matches, reset pid and since to None.
        """
        match = TERMINATE_RE.match(line)
        if match:
            self.pid = int(match.group(1))
            self.since = now
        elif PROGRESS_RE.search(line):
            self.pid = None
            self.since = None

    def due(self, now, wait):
        """If pid is not None and now - since >= wait, return the pid and reset.
        Otherwise return None.
        """
        if self.pid is not None and now - self.since >= wait:
            pid = self.pid
            self.pid = None
            self.since = None
            return pid
        return None


def process_state(pid):
    """Run ps to get the state of a process. Return empty string if gone."""
    result = subprocess.run(
        ["ps", "-o", "stat=,command=", "-p", str(pid)],
        capture_output=True,
        text=True
    )
    return result.stdout.strip()


def unstick(pid, state=process_state, kill=os.kill):
    """Kill the process if it's the GufyPlayer app."""
    s = state(pid)
    if not s:
        return f"pid {pid} already gone"
    if "GufyPlayer" not in s:
        return f"pid {pid} is not the app, left alone: {s[:200]}"
    try:
        kill(pid, signal.SIGKILL)
    except ProcessLookupError:
        return f"pid {pid} kill failed: ProcessLookupError"
    except PermissionError:
        return f"pid {pid} kill failed: PermissionError"
    return f"killed pid {pid}, it was: {s[:200]}"


def main():
    """Main entry point."""
    parser = argparse.ArgumentParser(
        description="Monitor test log and kill stale simulator PIDs"
    )
    parser.add_argument("log_path", help="Path to the test log file")
    parser.add_argument("--wait", type=float, default=15.0,
                        help="Seconds to wait after termination message before killing (default: 15)")
    args = parser.parse_args()

    log_path = args.log_path
    wait = args.wait

    # Wait for the log file to exist
    while not os.path.exists(log_path):
        time.sleep(0.5)

    tracker = Tracker()
    buffer = ""

    with open(log_path, "r", errors="replace") as f:
        while True:
            data = f.read()
            now = time.monotonic()
            # keep a half-written last line until the rest of it arrives
            *lines, buffer = (buffer + data).split("\n")
            for line in lines:
                tracker.feed(line, now)
            # checked on every turn: during a stall the log is silent
            pid = tracker.due(now, wait)
            if pid is not None:
                print("unstick: " + unstick(pid), flush=True)
            if not data:
                time.sleep(0.5)


if __name__ == "__main__":
    main()
