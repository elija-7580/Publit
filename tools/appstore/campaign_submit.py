#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Submit the In-App Events named in SUBMIT (comma-separated ids from events.json) for App Review.

Only for events Elija has approved by name. Everything else stays a draft.
env: KEY_ID, ISSUER_ID, P8, SUBMIT. Appends to report.txt.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campaign_upload as cu  # noqa: E402  (shares the API helpers)

ids = [x.strip() for x in os.environ.get("SUBMIT", "").split(",") if x.strip()]
out = []
try:
    data = {e["id"]: e for e in json.load(open(f"{cu.CAMP}/events.json"))["events"]}
    evs = {i: e["reference"] for i, e in data.items()}
    links = {e["reference"]: e.get("deepLink") for e in data.values()}
    app = cu.call("GET", "/v1/apps?filter[bundleId]=io.github.elija7580.publit").json()["data"][0]["id"]
    have = {e["attributes"]["referenceName"]: e for e in cu.call("GET", f"/v1/apps/{app}/appEvents?limit=200").json().get("data", [])}
    items = []
    for i in ids:
        ref = evs.get(i)
        e = have.get(ref)
        if not e: cu.log("not found", i, ref); continue
        cu.log("event", ref, e["attributes"].get("eventState"))
        if e["attributes"].get("eventState") in ("DRAFT", "READY_FOR_REVIEW", "REJECTED"):
            # App Review needs a deep link; the app ignores unknown publit:// links and simply opens.
            if links.get(ref) and e["attributes"].get("deepLink") != links[ref]:
                cu.call("PATCH", f"/v1/appEvents/{e['id']}", {"data": {"type": "appEvents", "id": e["id"], "attributes": {"deepLink": links[ref]}}})
            items.append(e)
    if items:
        for e in items:  # what App Store Connect has, to see a missing attribute in the log
            cu.log("attrs", json.dumps(cu.call("GET", f"/v1/appEvents/{e['id']}").json().get("data", {}).get("attributes", {}))[:1500])
        # Reuse an open (not yet submitted) review submission: there can only be one per platform.
        open_ = cu.call("GET", f"/v1/apps/{app}/reviewSubmissions?filter[state]=READY_FOR_REVIEW&filter[platform]=IOS").json().get("data", [])
        if open_:
            sid = open_[0]["id"]
        else:
            r = cu.call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                                                                   "relationships": {"app": cu.rel("apps", app)}}})
            sid = r.json()["data"]["id"]
        for e in items:
            r = cu.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": cu.rel("reviewSubmissions", sid), "appEvent": cu.rel("appEvents", e["id"])}}})
            cu.log("added", e["attributes"]["referenceName"], r.status_code)
        r = cu.call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
        cu.log("submitted for review", r.status_code, sid)
except Exception as ex:
    cu.log("ERROR", repr(ex))
open("report.txt", "a").write("\n".join(cu.out) + "\n")
