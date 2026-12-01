#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Submit the In-App Events named in SUBMIT (comma-separated ids from events.json) and the Custom Product
Pages named in SUBMIT_PAGES (ids from pages.json) for App Review.

Only for what Elija has approved. Everything else stays a draft.
env: KEY_ID, ISSUER_ID, P8, SUBMIT, SUBMIT_PAGES. Appends to report.txt.
"""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campaign_upload as cu  # noqa: E402  (shares the API helpers)

ids = [x.strip() for x in os.environ.get("SUBMIT", "").split(",") if x.strip()]
page_ids = [x.strip() for x in os.environ.get("SUBMIT_PAGES", "").split(",") if x.strip()]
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
    for e in have.values():
        cu.log("state", e["attributes"]["referenceName"], e["attributes"].get("eventState"))
    pnames = {p["id"]: p["name"] for p in json.load(open(f"{cu.CAMP}/pages.json"))["pages"]}
    phave = {p["attributes"]["name"]: p for p in cu.call("GET", f"/v1/apps/{app}/appCustomProductPages?limit=100").json().get("data", [])}
    pversions = []
    for i in page_ids:
        p = phave.get(pnames.get(i, ""))
        if not p: cu.log("page not found", i); continue
        for v in cu.call("GET", f"/v1/appCustomProductPages/{p['id']}/appCustomProductPageVersions").json().get("data", []):
            st = v["attributes"].get("state")
            cu.log("page", p["attributes"]["name"], st)
            if st in ("PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "REJECTED"): pversions.append((p["attributes"]["name"], v["id"]))
    if items or pversions:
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
            for k in range(20):  # images still being processed: wait (up to ~10 min) instead of giving up
                r = cu.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                    "reviewSubmission": cu.rel("reviewSubmissions", sid), "appEvent": cu.rel("appEvents", e["id"])}}})
                if r.status_code < 300 or "IN_PROGRESS" not in r.text: break
                time.sleep(30)
            cu.log("added", e["attributes"]["referenceName"], r.status_code)
        for name, vid in pversions:
            r = cu.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": cu.rel("reviewSubmissions", sid), "appCustomProductPageVersion": cu.rel("appCustomProductPageVersions", vid)}}})
            cu.log("added page", name, r.status_code)
        if os.environ.get("PPO") == "1":  # the approved screenshot A/B test goes into the same submission
            name = json.load(open(f"{cu.CAMP}/ppo.json"))["name"]
            exp = next((x for x in cu.call("GET", f"/v1/apps/{app}/appStoreVersionExperimentsV2?limit=50").json().get("data", [])
                        if x["attributes"].get("name") == name), None)
            if exp:
                r = cu.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                    "reviewSubmission": cu.rel("reviewSubmissions", sid), "appStoreVersionExperimentV2": cu.rel("appStoreVersionExperiments", exp["id"])}}})
                cu.log("added experiment", name, r.status_code)
        for k in range(10):
            r = cu.call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
            if r.status_code < 300 or r.status_code != 409: break
            time.sleep(30)
        cu.log("submitted for review", r.status_code, sid)
except Exception as ex:
    cu.log("ERROR", repr(ex))
open("report.txt", "a").write("\n".join(cu.out) + "\n")
