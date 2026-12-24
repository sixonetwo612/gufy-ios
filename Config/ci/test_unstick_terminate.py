import os
import subprocess
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import unstick_terminate  # noqa: E402


class TestUnstickTerminate(unittest.TestCase):
    def test_tracker_due_after_wait(self):
        """Test that Tracker returns pid after wait time has elapsed."""
        tracker = unstick_terminate.Tracker()
        tracker.feed("    t =     1.32s         Terminate xyz.gufy.player:49484", 100.0)
        # 10 seconds elapsed, wait is 15, should be None
        self.assertIsNone(tracker.due(110.0, 15))
        # 15 seconds elapsed, wait is 15, should return pid
        self.assertEqual(tracker.due(115.0, 15), 49484)
        # After due(), pid is reset, so should be None again
        self.assertIsNone(tracker.due(200.0, 15))

    def test_tracker_reset_on_progress(self):
        """Test that progress messages reset the tracker."""
        tracker = unstick_terminate.Tracker()
        tracker.feed("    t =     1.32s         Terminate xyz.gufy.player:49484", 100.0)
        # Feed a progress line that should reset the tracker
        tracker.feed("    t =     3.84s         Setting up automation session", 102.0)
        # Tracker was reset, so due should return None
        self.assertIsNone(tracker.due(115.0, 15))

    def test_tracker_other_lines_unchanged(self):
        """Test that non-matching lines don't affect the tracker."""
        tracker = unstick_terminate.Tracker()
        tracker.feed("    t =     1.32s         Terminate xyz.gufy.player:49484", 100.0)
        # Feed a line that doesn't match either pattern
        tracker.feed("2026-12-24 19:59:02.757 xcodebuild[4401:18985] [MT] IDELaunchParametersSnapshot: no debugger version", 101.0)
        # Tracker should still have the pid since this line didn't match PROGRESS_RE
        self.assertEqual(tracker.due(115.0, 15), 49484)

    def test_unstick_already_gone(self):
        """Test unstick with already-gone process."""
        fake_state = lambda pid: ""
        fake_kill = lambda pid, sig: None
        result = unstick_terminate.unstick(12345, state=fake_state, kill=fake_kill)
        self.assertIn("already gone", result)
        self.assertNotIn("killed", result)

    def test_unstick_not_gufyplayer(self):
        """Test unstick with non-GufyPlayer process."""
        fake_state = lambda pid: "S /usr/bin/other"
        kill_called = []
        fake_kill = lambda pid, sig: kill_called.append((pid, sig))
        result = unstick_terminate.unstick(12345, state=fake_state, kill=fake_kill)
        self.assertIn("is not the app", result)
        # kill should not be called
        self.assertEqual(len(kill_called), 0)

    def test_unstick_gufyplayer_killed(self):
        """Test unstick with actual GufyPlayer process."""
        fake_state = lambda pid: "S /path/GufyPlayer.app/GufyPlayer"
        kill_called = []
        fake_kill = lambda pid, sig: kill_called.append((pid, sig))
        result = unstick_terminate.unstick(12345, state=fake_state, kill=fake_kill)
        self.assertIn("killed", result)
        # kill should be called once with (pid, signal.SIGKILL)
        self.assertEqual(len(kill_called), 1)
        self.assertEqual(kill_called[0], (12345, unstick_terminate.signal.SIGKILL))

    def test_acts_while_the_log_is_silent(self):
        """The real script on a log that stops right after the Terminate line, as in a stall."""
        gone = subprocess.Popen(["true"])
        gone.wait()
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "test.log")
            with open(log, "w") as f:
                f.write(f"    t =     1.32s         Terminate xyz.gufy.player:{gone.pid}\n")
            script = subprocess.Popen([sys.executable, unstick_terminate.__file__, log, "--wait", "1"],
                                      stdout=subprocess.PIPE, text=True)
            timer = threading.Timer(15, script.kill)
            timer.start()
            try:
                self.assertIn("already gone", script.stdout.readline())
            finally:
                timer.cancel()
                script.kill()
                script.wait()
                script.stdout.close()


if __name__ == "__main__":
    unittest.main()
