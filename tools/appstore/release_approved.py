#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Release an App Store version that Apple approved and that waits for the developer
(state PENDING_DEVELOPER_RELEASE). Without RELEASE=1 it only reports. Only with Elija's OK.

env: KEY_ID, ISSUER_ID, P8 (App Store Connect API key), RELEASE (optional "1"). Writes report.txt.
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
    if not waiting:
        rs.log("nothing to release:", ", ".join(f'{v["attributes"]["versionString"]} {v["attributes"]["appStoreState"]}' for v in versions))
        return
    v = waiting[0]
    name = v["attributes"]["versionString"]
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
