#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Featuring nominations from docs/appstore/campaigns/nominations.json.

NOMINATE=draft creates each nomination that does not exist yet (by name) as a draft; NOMINATE=submit
also submits it to App Store editors (only with Elija's OK). Anything else only lists what is there.

env: KEY_ID, ISSUER_ID, P8 (App Store Connect API key), NOMINATE. Writes report.txt.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from release_approved import rs, out  # noqa: E402  (helpers without side effects)

BUNDLE = "io.github.elija7580.publit"
PATH = "docs/appstore/campaigns/nominations.json"
FIELDS = ("name", "type", "description", "notes", "publishStartDate", "locales", "deviceFamilies", "hasInAppEvents")


def main():
    mode = os.environ.get("NOMINATE", "")
    cfg = json.load(open(PATH))["nominations"]
    app = rs.call("GET", f"/v1/apps?filter[bundleId]={BUNDLE}").json()["data"][0]["id"]
    have = {}
    for state in ("DRAFT", "SUBMITTED"):  # the API takes one state per request
        for n in rs.call("GET", f"/v1/nominations?filter[state]={state}&limit=200").json().get("data", []):
            have[n["attributes"]["name"]] = n
    for n in have.values():
        rs.log("existing:", n["attributes"].get("name"), n["attributes"].get("state"))
    for n in cfg:
        if len(n["description"]) > 1000 or len(n.get("notes", "")) > 1000:
            rs.log("STOP:", n["id"], "description or notes over 1000 characters")
            continue
        attrs = {k: n[k] for k in FIELDS if k in n}
        old = have.get(n["name"])
        if mode not in ("draft", "submit"):
            rs.log("would create" if not old else "exists", n["id"])
            continue
        if old and old["attributes"].get("state") == "SUBMITTED":
            continue
        if old:
            nid = old["id"]
            r = rs.call("PATCH", f"/v1/nominations/{nid}", {"data": {"type": "nominations", "id": nid,
                                                                      "attributes": {**attrs, "submitted": mode == "submit"}}})
        else:
            r = rs.call("POST", "/v1/nominations", {"data": {"type": "nominations",
                                                             "attributes": {**attrs, "submitted": mode == "submit"},
                                                             "relationships": {"relatedApps": {"data": [{"type": "apps", "id": app}]}}}})
        rs.log(("SUBMITTED" if mode == "submit" else "draft"), n["id"], r.status_code, "" if r.status_code < 300 else "ERROR")


if __name__ == "__main__":
    try:
        main()
    except Exception as ex:
        rs.log("ERROR", repr(ex))
    open("report.txt", "w").write("\n".join(out) + "\n")
