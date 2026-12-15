#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Google Play store listing (title, short and full description) for every language in
fastlane/metadata/android/<locale>/. Opens an edit in the Play Developer API, writes all listings and
validates them. Only with APPLY=1 the edit is committed (goes live on the store page; only with
Elija's OK), otherwise it is thrown away and the run is a check.

env: PLAY_SERVICE_ACCOUNT_JSON, APPLY (optional "1"), PACKAGE (default io.github.elija7580.publit).
Writes report.txt.
"""
import json
import os
import time

import jwt
import requests

BASE = "fastlane/metadata/android"
PACKAGE = os.environ.get("PACKAGE") or "io.github.elija7580.publit"
API = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PACKAGE}"
LIMITS = {"title": 30, "shortDescription": 80, "fullDescription": 4000}
out = []


def log(*a):
    s = " ".join(str(x) for x in a)
    print(s, flush=True)
    out.append(s)


def token():
    sa = json.loads(os.environ["PLAY_SERVICE_ACCOUNT_JSON"])
    now = int(time.time())
    assertion = jwt.encode({"iss": sa["client_email"], "scope": "https://www.googleapis.com/auth/androidpublisher",
                            "aud": "https://oauth2.googleapis.com/token", "iat": now, "exp": now + 3000},
                           sa["private_key"], algorithm="RS256")
    r = requests.post("https://oauth2.googleapis.com/token",
                      data={"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion}, timeout=60)
    r.raise_for_status()
    return r.json()["access_token"]


def listings():
    for loc in sorted(os.listdir(BASE)):
        d = os.path.join(BASE, loc)
        if not os.path.isfile(os.path.join(d, "title.txt")):
            continue
        read = lambda f: open(os.path.join(d, f), encoding="utf-8").read().strip()  # noqa: E731
        body = {"language": loc, "title": read("title.txt"), "shortDescription": read("short_description.txt"),
                "fullDescription": read("full_description.txt")}
        bad = [f"{k} {len(body[k])}>{n}" for k, n in LIMITS.items() if len(body[k]) > n]
        yield loc, body, bad


def main():
    items = list(listings())
    problems = [(loc, bad) for loc, _, bad in items if bad]
    for loc, bad in problems:
        log("STOP:", loc, "too long:", ", ".join(bad))
    if problems or not os.environ.get("PLAY_SERVICE_ACCOUNT_JSON"):
        log(f"{len(items)} languages checked locally" + ("" if problems else " (no Play access, nothing sent)"))
        return
    h = {"Authorization": "Bearer " + token()}
    edit = requests.post(f"{API}/edits", headers=h, json={}, timeout=60).json()["id"]
    committed = False
    try:
        all_ok = True
        for loc, body, _ in items:
            r = requests.put(f"{API}/edits/{edit}/listings/{loc}", headers=h, json=body, timeout=60)
            all_ok &= r.ok
            log("listing", loc, r.status_code, "" if r.ok else "ERROR " + r.text[:400])
        r = requests.post(f"{API}/edits/{edit}:validate", headers=h, timeout=60)
        log("validate", r.status_code, "" if r.ok else "ERROR " + r.text[:600])
        # Commit only when every language went in: never a partial set on the live page.
        if os.environ.get("APPLY") == "1" and r.ok and all_ok:
            r = requests.post(f"{API}/edits/{edit}:commit", headers=h, timeout=60)
            committed = r.ok
            log("COMMITTED" if r.ok else "commit ERROR", r.status_code, "" if r.ok else r.text[:600])
    finally:
        if not committed:
            requests.delete(f"{API}/edits/{edit}", headers=h, timeout=60)
            log("edit discarded, nothing published")

if __name__ == "__main__":
    try:
        main()
    except Exception as ex:
        log("ERROR", repr(ex))
    open("report.txt", "w").write("\n".join(out) + "\n")
