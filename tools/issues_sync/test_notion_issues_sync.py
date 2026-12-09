# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Offline tests for the Notion ↔ GitHub issue sync. Run: python3 tools/issues_sync/test_notion_issues_sync.py"""
import json, sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import notion_issues_sync as s


def st(title="A", state="open", labels=()):
    return {"title": title, "state": state, "labels": sorted(labels)}


class Merge(unittest.TestCase):
    def test_first_sight_takes_github(self):
        out, push = s.merge(None, st("gh", labels=["bug"]), st("notion"))
        self.assertEqual(out, st("gh", labels=["bug"]))
        self.assertEqual(push, {})

    def test_notion_change_is_pushed(self):
        out, push = s.merge(st(), st(), st("B", "closed", ["planned"]))
        self.assertEqual(out, st("B", "closed", ["planned"]))
        self.assertEqual(push, {"title": "B", "state": "closed", "labels": ["planned"]})

    def test_github_change_is_pulled(self):
        out, push = s.merge(st(), st("B", "closed", ["bug"]), st())
        self.assertEqual(out, st("B", "closed", ["bug"]))
        self.assertEqual(push, {})

    def test_conflict_github_wins_labels_merge(self):
        base = st(labels=["a", "b"])
        out, push = s.merge(base, st("G", labels=["a", "b", "g"]), st("N", "closed", ["b", "n"]))
        self.assertEqual(out["title"], "G")
        self.assertEqual(out["state"], "closed")             # only Notion changed it
        self.assertEqual(out["labels"], ["b", "g", "n"])     # a removed in Notion, g and n added
        self.assertEqual(push, {"state": "closed", "labels": ["b", "g", "n"]})

    def test_empty_notion_title_is_ignored(self):
        out, push = s.merge(st(), st(), st(""))
        self.assertEqual(out["title"], "A")
        self.assertNotIn("title", push)


class Notion(unittest.TestCase):
    def issue(self):
        return {"number": 7, "title": "T", "state": "open", "labels": [{"name": "bug"}, {"name": "x,y"}],
                "html_url": "https://github.com/o/r/issues/7", "user": {"login": "me"},
                "created_at": "2026-12-01T10:00:00Z", "updated_at": "2026-12-02T10:00:00Z", "body": "a\n\nb"}

    def page(self, props):
        """Turn the properties we write into the shape Notion returns."""
        out = {}
        for k, v in props.items():
            t = next(iter(v))
            if t in ("title", "rich_text"):
                out[k] = {"type": t, t: [{"plain_text": x["text"]["content"]} for x in v[t]]}
            else:
                out[k] = {"type": t, t: v[t]}
        return {"id": "p", "properties": out}

    def test_comma_labels(self):
        self.assertEqual(s.gh_state(self.issue())["labels"], ["bug", "x;y"])

    def test_roundtrip_has_no_diff(self):
        i = self.issue()
        want = s.page_props("o/r", i, s.gh_state(i))
        page = self.page(want)
        self.assertFalse(s.props_differ(page, want))
        self.assertEqual(s.notion_state(page), s.gh_state(i))
        self.assertEqual(json.loads(s.plain(page["properties"]["Sync"])), s.gh_state(i))
        i2 = dict(i, title="T2")
        self.assertTrue(s.props_differ(page, s.page_props("o/r", i2, s.gh_state(i2))))

    def test_body_blocks(self):
        self.assertEqual(len(s.body_blocks("a\n\nb")), 2)
        self.assertEqual(len(s.body_blocks("x" * 5000)), 3)
        self.assertEqual(len(s.body_blocks("\n\n".join("p" for _ in range(50)))), s.BODY_BLOCKS + 1)
        self.assertEqual(s.body_blocks(None), [])


if __name__ == "__main__":
    unittest.main()
