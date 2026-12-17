#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Prepare the App Store version of the current release and, with SUBMIT=1, send it to App Review.

Reads MARKETING_VERSION and CURRENT_PROJECT_VERSION from project.yml. Finds (or creates) the iOS
App Store version with that version string, waits until the build with that number is processed,
attaches it, applies the store texts of docs/appstore/campaigns/aso.json (name, subtitle, keywords,
description, promo; tools/appstore/aso_apply.py), writes "What's New" for every store language (German for de-*, else English, from
scripts/release_notes.py --store) and, only with SUBMIT=1, adds the version to a review submission
and submits it. Without SUBMIT it only reports what it would do. The version goes live right after
Apple's approval (RELEASE_TYPE, default AFTER_APPROVAL; MANUAL to hold it).

env: KEY_ID, ISSUER_ID, P8 (App Store Connect API key), SUBMIT (optional "1"),
     WAIT_MINUTES (optional, how long to wait for build processing, default 45). Writes report.txt.
"""
import os
import re
import subprocess
import time

import jwt
import requests

KEY_ID, ISSUER, P8 = os.environ["KEY_ID"], os.environ["ISSUER_ID"], os.environ["P8"]
SUBMIT = os.environ.get("SUBMIT") == "1"
WAIT = int(os.environ.get("WAIT_MINUTES") or 45)
API = "https://api.appstoreconnect.apple.com"
BUNDLE = "io.github.elija7580.publit"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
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
    for attempt in range(3):  # App Store Connect sometimes answers very slowly
        try:
            r = requests.request(m, API + p, json=b, headers={"Authorization": "Bearer " + tok()}, timeout=120)
            break
        except requests.exceptions.Timeout:
            if attempt == 2 or m == "POST":
                raise
            time.sleep(15)
    if r.status_code >= 300:
        log("!!", m, p, r.status_code, r.text[:800])
    return r


def rel(t, i):
    return {"data": {"type": t, "id": i}}


def project_value(key):
    m = re.search(rf'{key}:\s*"?([^"\n]+)"?', open("project.yml").read())
    return m.group(1).strip()


def store_text(language):
    return subprocess.run(["python3", "scripts/release_notes.py", "--store", language],
                          check=True, capture_output=True, text=True).stdout.strip()


def apply_store_texts(vid):
    """Name, subtitle, keywords, description and promo from docs/appstore/campaigns/aso.json for this
    version (tools/appstore/aso_apply.py), so the store texts never lag behind a release. A failing
    check or upload is reported but does not stop the release."""
    check = subprocess.run(["python3", "tools/appstore/aso_check.py"], capture_output=True, text=True)
    if check.returncode != 0:
        log("store texts NOT applied, aso.json check failed:", check.stdout.strip().replace("\n", " | "))
        return
    r = subprocess.run(["python3", "tools/appstore/aso_apply.py"], capture_output=True, text=True,
                       env={**os.environ, "ASO": "next", "ASO_VERSION_ID": vid})
    for line in (r.stdout + r.stderr).splitlines():
        log("store texts:", line)


def main():
    version, build = project_value("MARKETING_VERSION"), project_value("CURRENT_PROJECT_VERSION")
    log("release", version, "build", build, "submit" if SUBMIT else "dry run")
    app = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE}").json()["data"][0]["id"]

    versions = call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=10").json()["data"]
    for v in versions:
        log("store version", v["attributes"]["versionString"], v["attributes"]["appStoreState"])
    ver = next((v for v in versions if v["attributes"]["versionString"] == version), None)
    if ver and ver["attributes"]["appStoreState"] not in EDITABLE:
        log("STOP: version", version, "is", ver["attributes"]["appStoreState"], "- raise MARKETING_VERSION for a new release")
        return
    if not ver:
        open_ = [v for v in versions if v["attributes"]["appStoreState"] in EDITABLE]
        if open_:
            # One editable version at a time: rename it to this release.
            ver = open_[0]
            r = call("PATCH", f"/v1/appStoreVersions/{ver['id']}", {"data": {"type": "appStoreVersions", "id": ver["id"],
                                                                             "attributes": {"versionString": version}}})
            log("renamed open version to", version, r.status_code)
        elif SUBMIT:
            r = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
                                                                "attributes": {"platform": "IOS", "versionString": version},
                                                                "relationships": {"app": rel("apps", app)}}})
            if r.status_code >= 300:
                return
            ver = r.json()["data"]
            log("created version", version)
        else:
            log("would create version", version)
            return
    vid = ver["id"]

    # The build: uploaded by the TestFlight workflow, processed by Apple.
    deadline = time.time() + WAIT * 60
    bid = None
    while True:
        builds = call("GET", f"/v1/builds?filter[app]={app}&filter[version]={build}"
                             f"&filter[preReleaseVersion.version]={version}&limit=5").json().get("data", [])
        state = builds[0]["attributes"].get("processingState") if builds else "NOT_UPLOADED"
        log("build", build, state)
        if state == "VALID":
            bid = builds[0]["id"]
            break
        if state in ("FAILED", "INVALID") or time.time() > deadline:
            log("STOP: build", build, "is not ready (", state, ")")
            return
        time.sleep(60)
    if builds[0]["attributes"].get("usesNonExemptEncryption") is None:
        r = call("PATCH", f"/v1/builds/{bid}", {"data": {"type": "builds", "id": bid,
                                                         "attributes": {"usesNonExemptEncryption": False}}})
        log("export compliance: no non-exempt encryption", r.status_code)
    r = call("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": bid}})
    log("attached build", build, r.status_code)
    # Go live as soon as Apple approves: 1.3 sat approved but unreleased for a week because the
    # version was on manual release (15 Dec 2026). RELEASE_TYPE=MANUAL keeps the old behaviour.
    # Only on a real submit, so a prepare-only run leaves App Store Connect's setting alone.
    rt = os.environ.get("RELEASE_TYPE") or "AFTER_APPROVAL"
    if SUBMIT:
        r = call("PATCH", f"/v1/appStoreVersions/{vid}", {"data": {"type": "appStoreVersions", "id": vid,
                                                                   "attributes": {"releaseType": rt}}})
        log("release type", rt, r.status_code)
        if r.status_code >= 300:
            log("STOP: could not set the release type - not submitting")
            return
    else:
        log("would set release type", rt)

    apply_store_texts(vid)

    texts = {"de": store_text("de"), "en": store_text("en")}
    locs = call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=50").json().get("data", [])
    for loc in locs:
        locale = loc["attributes"]["locale"]
        text = texts["de" if locale.startswith("de") else "en"]
        r = call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
                 {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": text}}})
        log("what's new", locale, len(text), "chars", r.status_code)

    if not SUBMIT:
        log("dry run: not submitted")
        return
    open_ = call("GET", f"/v1/apps/{app}/reviewSubmissions?filter[state]=READY_FOR_REVIEW&filter[platform]=IOS").json().get("data", [])
    if open_:
        sid = open_[0]["id"]
    else:
        r = call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                                                            "relationships": {"app": rel("apps", app)}}})
        sid = r.json()["data"]["id"]
    r = call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": rel("reviewSubmissions", sid), "appStoreVersion": rel("appStoreVersions", vid)}}})
    log("added version to review submission", r.status_code)
    r = call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid,
                                                                "attributes": {"submitted": True}}})
    log("SUBMITTED for review" if r.status_code < 300 else "submit failed", r.status_code, sid)


try:
    main()
except Exception as ex:
    log("ERROR", repr(ex))
open("report.txt", "w").write("\n".join(out) + "\n")
