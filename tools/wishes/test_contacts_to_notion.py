# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import os, sys, unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import contacts_to_notion as cn  # noqa: E402

LINKS = {"7": ["elija-7580/Publit#300"], "8": []}


def c(w, mail="a@example.org"):
    return {"wish": w, "email": mail, "title": f"Wish {w}", "created": 1796380000}


class Plan(unittest.TestCase):
    def test_adds_new_and_trashes_gone(self):
        add, trash, refresh = cn.plan([c(7), c(9)], {7: ("p7", "a@example.org", True), 8: ("p8", "b@example.org", False)})
        self.assertEqual([x["wish"] for x in add], [9])
        self.assertEqual(trash, ["p8"])
        self.assertEqual(refresh, [])

    def test_changed_address_replaces_row(self):
        add, trash, _ = cn.plan([c(7, "new@example.org")], {7: ("p7", "old@example.org", True)})
        self.assertEqual([x["email"] for x in add], ["new@example.org"])
        self.assertEqual(trash, ["p7"])

    def test_row_without_issue_gets_refreshed(self):
        _, _, refresh = cn.plan([c(7)], {7: ("p7", "a@example.org", False)})
        self.assertEqual([(p, x["wish"]) for p, x in refresh], [("p7", 7)])


class Row(unittest.TestCase):
    def test_properties(self):
        p = cn.row(c(7), LINKS)
        self.assertEqual(p["Wunsch-ID"], {"number": 7})
        self.assertEqual(p["E-Mail"], {"email": "a@example.org"})
        self.assertEqual(p["Issue"], {"url": "https://github.com/elija-7580/Publit/issues/300"})
        self.assertEqual(p["Eingetragen"]["date"]["start"], "2026-12-04")
        self.assertNotIn("Issue", cn.row(c(8), LINKS))

    def test_no_tokens_does_nothing(self):
        cn.WISH_TOKEN = cn.NOTION_TOKEN = ""
        cn.main()   # must not call any server


if __name__ == "__main__":
    unittest.main()
