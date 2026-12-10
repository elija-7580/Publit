#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Remove a version train from TestFlight: expire every build of one version (e.g. 1.4).

Apple does not delete builds; an expired build disappears for testers and cannot be installed again.
Lists all TestFlight versions with their builds first. Without EXPIRE=1 it only reports.
Refuses the current MARKETING_VERSION of project.yml.

env: KEY_ID, ISSUER_ID, P8 (App Store Connect API key), VERSION (e.g. "1.4"), EXPIRE (optional "1").
Writes report.txt.
"""
import os
import re
import time

import jwt
import requests

KEY_ID, ISSUER, P8 = os.environ["KEY_ID"], os.environ["ISSUER_ID"], os.environ["P8"]
VERSION = os.environ["VERSION"].strip()
EXPIRE = os.environ.get("EXPIRE") == "1"
API = "https://api.appstoreconnect.apple.com"
BUNDLE = "io.github.elija7580.publit"
out = []


def log(*a):
    s = " ".join(str(x) for x in a)
    print(s, flush=True)
    out.append(s)


def tok():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}, P8,
                      algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def call(m, p, b=None):
    r = requests.request(m, API + p, json=b, headers={"Authorization": "Bearer " + tok()}, timeout=60)
    if r.status_code >= 300:
        log("!!", m, p, r.status_code, r.text[:800])
    return r


def build_key(b):
    """Build numbers can have dots ("155.90", a side test build), so sort them as number tuples."""
    return tuple(int(x) if x.isdigit() else 0 for x in str(b).split("."))


def main():
    current = re.search(r'MARKETING_VERSION:\s*"?([0-9.]+)', open("project.yml").read()).group(1)
    if not re.fullmatch(r"[0-9]+(\.[0-9]+){1,2}", VERSION):
        log("ERROR: not a version:", VERSION)
        return
    if VERSION == current:
        log("ERROR: refusing to expire the current version", current)
        return
    app = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE}").json()["data"][0]["id"]
    pre = call("GET", f"/v1/preReleaseVersions?filter[app]={app}&filter[platform]=IOS&limit=50").json()["data"]
    target = None
    for v in sorted(pre, key=lambda v: v["attributes"]["version"]):
        builds = call("GET", f"/v1/builds?filter[preReleaseVersion]={v['id']}&limit=200").json()["data"]
        live = [b for b in builds if not b["attributes"].get("expired")]
        log("TestFlight", v["attributes"]["version"], f"{len(live)} active of {len(builds)} builds:",
            " ".join(sorted((b["attributes"]["version"] for b in live), key=build_key)) or "-")
        # The newest build: is it processed and out to testers? ("I see nothing in TestFlight", 10.12.2026)
        if live:
            newest = max(live, key=lambda b: build_key(b["attributes"]["version"]))
            try:
                r = call("GET", f"/v1/builds/{newest['id']}/buildBetaDetail")
                beta = ((r.json().get("data") or {}).get("attributes") or {}) if r.ok else {}
            except ValueError:
                beta = {}
            log("  newest", newest["attributes"]["version"], "processing:", newest["attributes"].get("processingState"),
                "uploaded:", newest["attributes"].get("uploadedDate"),
                "internal:", beta.get("internalBuildState"), "external:", beta.get("externalBuildState"))
        if v["attributes"]["version"] == VERSION:
            target = live
    if target is None:
        log("no TestFlight version", VERSION)
        return
    for b in target:
        if not EXPIRE:
            log("would expire", VERSION, "build", b["attributes"]["version"])
            continue
        r = call("PATCH", f"/v1/builds/{b['id']}", {"data": {"type": "builds", "id": b["id"],
                                                             "attributes": {"expired": True}}})
        log("expired" if r.status_code < 300 else "ERROR expiring", VERSION, "build", b["attributes"]["version"])


try:
    main()
finally:
    open("report.txt", "w").write("\n".join(out) + "\n")
