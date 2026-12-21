#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Release an App Store version that Apple approved and that waits for the developer
(state PENDING_DEVELOPER_RELEASE). Without RELEASE=1 it only reports. Only with Elija's OK.
With WITHDRAW=1 it does the opposite: it takes the approved version back (Developer Rejected), so a newer
build and new store texts can go in under the same version number (release_submit.py then attaches them).
A version that still waits for review (or is in review) is taken out of review the same way (Elijá 20.12.2026).

env: KEY_ID, ISSUER_ID, P8 (App Store Connect API key), RELEASE or WITHDRAW (optional "1"). Writes report.txt.
"""
import os
import time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com"
BUNDLE = "io.github.elija7580.publit"
out = []


class rs:  # same helpers as release_submit.py (which runs on import)
    @staticmethod
    def log(*a):
        s = " ".join(str(x) for x in a)
        print(s, flush=True)
        out.append(s)

    @staticmethod
    def call(m, p, b=None):
        now = int(time.time())
        t = jwt.encode({"iss": os.environ["ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                       os.environ["P8"], algorithm="ES256", headers={"kid": os.environ["KEY_ID"], "typ": "JWT"})
        r = requests.request(m, API + p, json=b, headers={"Authorization": "Bearer " + t}, timeout=60)
        if r.status_code >= 300:
            rs.log("!!", m, p, r.status_code, r.text[:800])
        return r


def main():
    app = rs.call("GET", f"/v1/apps?filter[bundleId]={BUNDLE}").json()["data"][0]["id"]
    versions = rs.call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=10").json()["data"]
    waiting = [v for v in versions if v["attributes"]["appStoreState"] == "PENDING_DEVELOPER_RELEASE"]
    if not waiting and os.environ.get("WITHDRAW") == "1":
        # Not approved yet but still waiting for (or in) review: cancel the review submission, so the version
        # becomes editable again (Developer Rejected) and release_submit.py can attach a newer build.
        in_review = [v for v in versions if v["attributes"]["appStoreState"] in ("WAITING_FOR_REVIEW", "IN_REVIEW")]
        if in_review:
            name = in_review[0]["attributes"]["versionString"]
            subs = rs.call("GET", f"/v1/apps/{app}/reviewSubmissions?filter[platform]=IOS"
                                  "&filter[state]=WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES").json().get("data", [])
            if not subs:
                rs.log("ERROR: no open review submission found for", name, "- cancel it in App Store Connect")
                return
            for sub in subs:
                r = rs.call("PATCH", f"/v1/reviewSubmissions/{sub['id']}",
                            {"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"canceled": True}}})
                rs.log("cancel review of", name, sub["id"], r.status_code, "" if r.status_code < 300 else "ERROR")
            for _ in range(20):
                time.sleep(15)
                state = rs.call("GET", f"/v1/appStoreVersions/{in_review[0]['id']}").json().get("data", {}).get("attributes", {}).get("appStoreState")
                if state not in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
                    break
            rs.log("state now", state)
            return
    if not waiting:
        rs.log("nothing to release:", ", ".join(f'{v["attributes"]["versionString"]} {v["attributes"]["appStoreState"]}' for v in versions))
        return
    v = waiting[0]
    name = v["attributes"]["versionString"]
    if os.environ.get("WITHDRAW") == "1":
        sub = rs.call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionSubmission").json().get("data")
        if sub:
            r = rs.call("DELETE", f"/v1/appStoreVersionSubmissions/{sub['id']}")
            rs.log("withdraw", name, r.status_code, "" if r.status_code < 300 else "ERROR")
        else:
            rs.log("ERROR: no submission found for", name, "- withdraw it in App Store Connect (Cancel this release)")
        after = rs.call("GET", f"/v1/appStoreVersions/{v['id']}").json().get("data", {}).get("attributes", {})
        rs.log("state now", after.get("appStoreState"))
        return
    if os.environ.get("RELEASE") != "1":
        rs.log("approved and waiting:", name, "- run with release to put it on the App Store")
        return
    r = rs.call("POST", "/v1/appStoreVersionReleaseRequests",
                {"data": {"type": "appStoreVersionReleaseRequests",
                          "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    rs.log("release", name, r.status_code, "" if r.status_code < 300 else "ERROR " + r.text[:500])


if __name__ == "__main__":
    try:
        main()
    except Exception as ex:
        rs.log("ERROR", repr(ex))
    open("report.txt", "w").write("\n".join(out) + "\n")
