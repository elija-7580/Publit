# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import unittest
from play_internal import plan


class TestPlay(unittest.TestCase):
    def setUp(self):
        self.tracks = {k: [{'versionCodes': [v], 'status':'completed'}] for k, v in
                       [('alpha','1004024'),('wear:Wear Beta','2001418'),('internal','1201'),
                        ('wear:internal','2001200'),('production','80'),('wear:production','90')]}

    def moves(self):
        return plan(self.tracks, '1004024', '2001418')

    def test_internal_only(self):
        self.assertEqual([t for t, release in self.moves()], ['internal','wear:internal'])
        for t, release in self.moves():
            self.tracks[t] = [release]
        self.assertEqual(self.moves(), [])

    def test_do_not_downgrade(self):
        self.tracks['wear:internal'][0]['versionCodes'] = ['2001419']
        with self.assertRaises(RuntimeError):
            self.moves()

    def test_do_not_publish_draft(self):
        self.tracks['alpha'][0]['status'] = 'draft'
        with self.assertRaises(RuntimeError):
            self.moves()


if __name__ == '__main__':
    unittest.main()
