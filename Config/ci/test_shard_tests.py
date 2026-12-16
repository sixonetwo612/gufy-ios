import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import shard_tests  # noqa: E402


class ShardTests(unittest.TestCase):
    def test_discover(self):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "Tests", "A"))
            os.makedirs(os.path.join(root, "UITests"))
            with open(os.path.join(root, "Tests", "A", "FooTests.swift"), "w") as f:
                f.write("import XCTest\nfinal class FooTests: XCTestCase {}\n"
                        "class HelperThing: NSObject {}\nprivate struct BarTests {}\n")
            with open(os.path.join(root, "UITests", "BazUITests.swift"), "w") as f:
                f.write("class BazUITests: XCTestCase {\n}\n")
            self.assertEqual(shard_tests.discover(root), {
                "GufyPlayerTests/FooTests": "GufyPlayerTests",
                "GufyPlayerUITests/BazUITests": "GufyPlayerUITests"})

    def test_times_from_log(self):
        log = (
            "Test Suite 'FooTests' passed at 2026-12-11 05:00:00.000.\n"
            "\t Executed 2 tests, with 0 failures (0 unexpected) in 10.04 (10.1) seconds\n"
            "Test Suite 'FooTests' failed at 2026-12-11 05:01:00.000.\n"
            "\t Executed 2 tests, with 1 failure (0 unexpected) in 5.0 (5.0) seconds\n"
            "Test Suite 'GufyPlayerTests.xctest' passed at 2026-12-11 05:02:00.000.\n"
            "\t Executed 4 tests, with 0 failures (0 unexpected) in 15.0 (15.0) seconds\n")
        classes = {"GufyPlayerTests/FooTests": "GufyPlayerTests"}
        self.assertEqual(shard_tests.times_from_log(log, classes),
                         {"GufyPlayerTests/FooTests": 15.0})

    def test_assign_example(self):
        keys = ["T/A", "T/B", "T/C", "T/D"]
        times = {"T/A": 100, "T/B": 60, "T/C": 50}
        self.assertEqual(shard_tests.assign(keys, times, 2, 30),
                         [["T/A", "T/D"], ["T/B", "T/C"]])

    def test_assign_covers_every_key_once(self):
        keys = [f"T/K{i}" for i in range(10)]
        groups = shard_tests.assign(keys, {}, 3)
        flat = [k for g in groups for k in g]
        self.assertEqual(sorted(flat), sorted(keys))

    def test_shard_args(self):
        groups = [["T/A", "T/D"], ["T/B", "T/C"]]
        self.assertEqual(shard_tests.shard_args(groups, 0), ["-only-testing:T/A", "-only-testing:T/D"])
        self.assertEqual(shard_tests.shard_args(groups, 1), ["-skip-testing:T/A", "-skip-testing:T/D"])

    def test_shard_args_by_target(self):
        groups = [["GufyPlayerTests/A", "GufyPlayerUITests/B"], ["GufyPlayerTests/C"], ["GufyPlayerUITests/D"]]
        self.assertEqual(shard_tests.shard_args(groups, 0, "unit"), ["-only-testing:GufyPlayerTests/A"])
        self.assertEqual(shard_tests.shard_args(groups, 0, "ui"), ["-only-testing:GufyPlayerUITests/B"])
        self.assertEqual(shard_tests.shard_args(groups, 1, "ui"), [])
        self.assertEqual(shard_tests.shard_args(groups, 2, "unit"),
                         ["-only-testing:GufyPlayerTests", "-skip-testing:GufyPlayerTests/A",
                          "-skip-testing:GufyPlayerTests/C"])
        self.assertEqual(shard_tests.shard_args(groups, 2, "ui"),
                         ["-only-testing:GufyPlayerUITests", "-skip-testing:GufyPlayerUITests/B"])

    def test_empty_shard(self):
        with self.assertRaises(ValueError):
            shard_tests.shard_args([[], ["T/A"]], 0)


if __name__ == "__main__":
    unittest.main()
