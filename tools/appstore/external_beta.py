#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""After an iOS upload, submit only that build to Publit's existing external beta."""
import json
import re
import sys
import time
from pathlib import Path

GROUP = "7ca7e558-fe3c-4239-a0c1-e09489da1831"
BUNDLE = "io.github.elija7580.publit"


def api(method, path, body=None):
    import requests
    from campaign_upload import API, tok
    response = requests.request(method, API + "/v1/" + path, json=body, timeout=90,
                                headers={"Authorization": "Bearer " + tok()})
    if not response.ok:
        codes = [e.get("code") for e in response.json().get("errors", [])]
        raise RuntimeError(f"{method} {path.split('?')[0]} HTTP {response.status_code} {codes}")
    return response.json()["data"] if response.content else None


def current():
    project = Path("project.yml").read_text()
    def setting(key):
        return re.search(r'(?m)^ +'+key+r': "([0-9.]+)"$', project).group(1)
    return setting("MARKETING_VERSION"), setting("CURRENT_PROJECT_VERSION")


def note(number):
    entries = json.loads(Path("Sources/Shared/ReleaseNotes.json").read_text())["entries"]
    entry = next(e for e in entries if str(e["build"]) == number)
    lines = entry.get("notes", {}).get("en") or [i["text"]["en"] for i in entry["items"]]
    if not lines:
        raise ValueError("Missing test notes")
    return "\n".join(lines)[:4000]


def locate(version, number, request, wait):
    app, = request("GET", "apps?filter[bundleId]=" + BUNDLE)
    groups = request("GET", f"apps/{app['id']}/betaGroups?limit=200")
    group, = [g for g in groups if g["id"] == GROUP]
    if group["attributes"].get("isInternalGroup") is not False:
        raise RuntimeError("Unexpected group type")
    for attempt in range(41):
        builds = request("GET", f"builds?filter[app]={app['id']}&filter[version]={number}&limit=200")
        matches = []
        for b in builds:
            if b["attributes"]["version"] != number:
                continue
            train = request("GET", f"builds/{b['id']}/preReleaseVersion")["attributes"]
            if train["version"] == version and train["platform"] == "IOS":
                matches.append(b)
        if matches:
            build, = matches
            a = build["attributes"]
            if a.get("expired") or a.get("processingState") not in {"PROCESSING", "VALID"}:
                raise RuntimeError("Expired or invalid build")
            if a["processingState"] == "VALID":
                return build["id"]
        if attempt < 40:
            wait(30)
    raise TimeoutError("Build still processing or missing")


def distribute(version, number, text, request=api, wait=time.sleep):
    bid = locate(version, number, request, wait)
    path = f"builds/{bid}"
    rel = {"data": {"type": "builds", "id": bid}}
    def state():
        return request("GET", path + "/buildBetaDetail")["attributes"]["externalBuildState"]
    initial = state()
    print("Beta", version, number, initial, flush=True)
    permitted = {"READY_FOR_BETA_SUBMISSION", "WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW",
                 "IN_BETA_TESTING", "BETA_APPROVED", "READY_FOR_BETA_TESTING"}
    if initial not in permitted:
        raise RuntimeError("Check beta compliance or review status")
    if initial == "READY_FOR_BETA_SUBMISSION":
        locales = request("GET", path + "/betaBuildLocalizations")
        english = next((loc for loc in locales if loc["attributes"]["locale"] in ("en-GB", "en-US")), None)
        if not english:
            request("POST", "betaBuildLocalizations", {"data": {"type": "betaBuildLocalizations",
                    "attributes": {"locale": "en-GB", "whatsNew": text}, "relationships": {"build": rel}}})
        elif not english["attributes"].get("whatsNew"):
            request("PATCH", "betaBuildLocalizations/" + english["id"],
                    {"data": {"type": "betaBuildLocalizations", "id": english["id"], "attributes": {"whatsNew": text}}})
    def attached():
        return any(b["id"] == bid for b in request("GET", f"betaGroups/{GROUP}/builds?limit=200"))
    if not attached():
        request("POST", f"betaGroups/{GROUP}/relationships/builds", {"data": [rel["data"]]})
        print("Attached to the existing external group", flush=True)
    if state() == "READY_FOR_BETA_SUBMISSION":
        request("POST", "betaAppReviewSubmissions", {"data": {"type": "betaAppReviewSubmissions",
                "relationships": {"build": rel}}})
        print("Submitted for TestFlight review", flush=True)
    for _ in range(12):
        result = state()
        if attached() and result in permitted - {"READY_FOR_BETA_SUBMISSION"}:
            print("Beta verified", number, result)
            return
        wait(5)
    raise RuntimeError("Check the external group and review status")


if __name__ == "__main__":
    version, number = current()
    if sys.argv[1:] and sys.argv[1:] != [version, number]:
        raise SystemExit("Unexpected build")
    distribute(version, number, note(number))
