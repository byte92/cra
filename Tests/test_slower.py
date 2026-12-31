#!/usr/bin/env python3
"""scripts/perf/slower.py: when a build counts as slower than the baseline, and when it is only noise."""
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("slower", ROOT / "scripts/perf/slower.py")
slower = importlib.util.module_from_spec(spec)
spec.loader.exec_module(slower)

SWITCH = "tab switch → shown (ms)"


class VerdictTests(unittest.TestCase):
    def test_every_run_worse_by_enough_is_slower(self):
        self.assertEqual(slower.verdict(SWITCH, [40, 42, 44], [60, 62, 64]), "slower")
        self.assertEqual(slower.verdict(SWITCH, [60, 62, 64], [40, 42, 44]), "faster")

    def test_overlapping_runs_are_noise(self):
        self.assertEqual(slower.verdict(SWITCH, [40, 42, 70], [60, 62, 64]), "same")

    def test_a_difference_nobody_could_tell(self):
        self.assertEqual(slower.verdict(SWITCH, [10, 10, 10], [16, 16, 16]), "same")
        self.assertEqual(slower.verdict("memory 20 (MB)", [1000, 1001, 1002], [1050, 1051, 1052]), "same")

    def test_fewer_switches_shown_is_worse(self):
        row = "tab switches shown (of 16)"
        self.assertEqual(slower.verdict(row, [16, 16, 16], [10, 11, 12]), "slower")
        self.assertEqual(slower.verdict(row, [10, 11, 12], [16, 16, 16]), "faster")

    def test_the_exception_for_more_is_better_names_a_real_row(self):
        text = (ROOT / "scripts/perf/report.py").read_text()
        for row in slower.MORE_IS_BETTER:
            self.assertIn(f'"{row}"', text)


class CompareTests(unittest.TestCase):
    def test_a_build_beside_itself(self):
        rows = {SWITCH: [40, 42, 44], "app size (MB)": [500]}
        self.assertFalse(slower.compare(rows, rows)[1])

    def test_a_row_that_wasnt_measured_fails(self):
        lines, bad = slower.compare({SWITCH: [40]}, {})
        self.assertTrue(bad)
        self.assertIn("MISSING", lines[0])


class JudgeTests(unittest.TestCase):
    """The bench stands still here: each folder's rows are handed over, by build and turn."""
    WINDOW = "new window → first paint (ms)"

    def judge(self, base, first, was=None, new=None):
        taken, said = [], []

        def bench(app, folder, modes):
            taken.append((app, Path(folder).name, tuple(modes)))
            return folder

        def rows(app, folders):
            name = Path(folders[0]).name
            return first if name.startswith("new-") else was if name.startswith("again-was") else new

        kept, slower.rows = slower.rows, rows
        try:
            return slower.judge({"rows": base}, "was.app", "new.app", "/out", 3, tuple(slower.MODES), bench=bench, say=said.append), taken, said
        finally:
            slower.rows = kept

    def test_nothing_slower_is_measured_once(self):
        code, taken, _ = self.judge({SWITCH: [20, 21, 22]}, {SWITCH: [20, 21, 23]})
        self.assertEqual(code, 0)
        self.assertEqual(len(taken), 3)

    def test_a_mac_that_drifted_is_no_slower_build(self):
        # 30 Dec 2026: the same Cra 1.0.8, two sittings an hour apart.
        code, taken, said = self.judge({self.WINDOW: [119.5, 136.9, 142.3], SWITCH: [20, 21, 22]}, {self.WINDOW: [151.1, 161.7, 167.4], SWITCH: [20, 21, 22]},
                                       {self.WINDOW: [150, 160, 166]}, {self.WINDOW: [149, 158, 170]})
        self.assertEqual(code, 0)
        self.assertEqual([t for t in taken[3:]], [("was.app", "again-was-1", ("launch",)), ("new.app", "again-new-1", ("launch",)),
                                                  ("new.app", "again-new-2", ("launch",)), ("was.app", "again-was-2", ("launch",)),
                                                  ("was.app", "again-was-3", ("launch",)), ("new.app", "again-new-3", ("launch",))])
        self.assertIn("Not slower", said[-1])

    def test_slower_both_times_is_slower(self):
        code, _, said = self.judge({self.WINDOW: [120, 130, 140]}, {self.WINDOW: [180, 185, 190]}, {self.WINDOW: [125, 130, 135]}, {self.WINDOW: [181, 186, 191]})
        self.assertEqual(code, 1)
        self.assertEqual(said[-1], f"SLOWER: {self.WINDOW}")

    def test_what_wasnt_measured_fails(self):
        self.assertEqual(self.judge({SWITCH: [20], self.WINDOW: [120]}, {SWITCH: [20]})[0], 1)
        self.assertEqual(self.judge({self.WINDOW: [120, 130, 140]}, {self.WINDOW: [180, 185, 190]}, {self.WINDOW: [125, 130, 135]}, {})[0], 1)

    def test_a_larger_app_needs_no_second_look(self):
        code, taken, said = self.judge({"app size (MB)": [480]}, {"app size (MB)": [600]})
        self.assertEqual((code, len(taken), said[-1]), (1, 3, "SLOWER: app size (MB)"))

    def test_every_row_of_the_baseline_has_its_part_of_the_bench(self):
        import json
        for row in json.loads((ROOT / "Tests/Speed/m2-max.json").read_text())["rows"]:
            self.assertTrue(slower.mode_of(row) or row == "app size (MB)", row)


if __name__ == "__main__":
    unittest.main()
