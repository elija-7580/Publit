# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Offline tests for tools/wishes/mark_released.py. Run: python3 tools/wishes/test_mark_released.py"""
import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import mark_released as mr

BUILD = mr.when("2026-12-05T19:42:30Z")


def issue(n, state="closed", reason="completed", closed="2026-12-05T10:00:00Z", labels=("wish",), pr=False):
    i = {"number": n, "title": f"Issue {n}", "state": state, "state_reason": reason,
         "closed_at": closed if state == "closed" else None, "labels": [{"name": l} for l in labels]}
    if pr:
        i["pull_request"] = {}
    return i


class ToRelease(unittest.TestCase):
    def test_only_shipped_and_unlabelled(self):
        issues = [issue(1), issue(2, labels=("wish", "released")), issue(3, reason="not_planned"),
                  issue(4, state="open"), issue(5, closed="2026-12-05T20:00:00Z"), issue(6, pr=True),
                  issue(7, labels=("roadmap", "in progress")), issue(1)]
        self.assertEqual([i["number"] for i in mr.to_release(issues, BUILD)], [1, 7])

    def test_case_insensitive_released(self):
        self.assertEqual(mr.to_release([issue(8, labels=("Released",))], BUILD), [])


if __name__ == "__main__":
    unittest.main()
