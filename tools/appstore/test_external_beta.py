# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import unittest
from external_beta import GROUP, distribute


class BetaTests(unittest.TestCase):
    def setUp(self):
        self.attached = False
        self.state = "READY_FOR_BETA_SUBMISSION"
        self.platform = "IOS"
        self.calls = []
        self.expired = False

    def request(self, method, path, body=None):
        if method != "GET":
            self.calls.append(path)
            if path.endswith("/relationships/builds"):
                self.assertEqual(body["data"][0]["id"], "target")
                self.attached = True
            elif path == "betaAppReviewSubmissions":
                self.assertTrue(self.attached)
                self.state = "WAITING_FOR_BETA_REVIEW"
            return
        if path.startswith("apps?"):
            return [{"id": "app"}]
        if path.startswith("apps/app/betaGroups"):
            return [{"id": GROUP, "attributes": {"isInternalGroup": False}}]
        if path.startswith("builds?"):
            return [{"id": "target", "attributes": {"version": "189", "expired": self.expired, "processingState": "VALID"}}]
        if path.endswith("preReleaseVersion"):
            return {"attributes": {"platform": self.platform, "version": "1.3"}}
        if path.endswith("buildBetaDetail"):
            return {"attributes": {"externalBuildState": self.state}}
        if path.endswith("betaBuildLocalizations"):
            return [{"id": "en", "attributes": {"locale": "en-GB", "whatsNew": "keep"}}]
        if path.startswith("betaGroups/"):
            return [{"id": "target"}] if self.attached else []
        self.fail(path)

    def publish(self):
        distribute("1.3", "189", "Check search", self.request, lambda _: None)

    def test_exact_target_and_safe_retry(self):
        self.publish()
        self.publish()
        self.assertEqual(self.calls, [f"betaGroups/{GROUP}/relationships/builds", "betaAppReviewSubmissions"])

    def test_wrong_platform(self):
        self.platform = "MAC_OS"
        with self.assertRaises(TimeoutError):
            self.publish()
        self.assertFalse(self.calls)

    def test_expired(self):
        self.expired = True
        with self.assertRaises(RuntimeError):
            self.publish()
        self.assertFalse(self.calls)

    def test_compliance_required(self):
        self.state = "MISSING_EXPORT_COMPLIANCE"
        with self.assertRaises(RuntimeError):
            self.publish()
        self.assertFalse(self.calls)


if __name__ == "__main__":
    unittest.main()
