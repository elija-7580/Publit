#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Product Page Optimization: an A/B test of the default product page's iPhone screenshots.

Creates the experiment from docs/appstore/campaigns/ppo.json as a draft (two treatments next to the
current page). With PPO_SUBMIT=1 it also submits it for review; it starts once Apple approves it.
env: KEY_ID, ISSUER_ID, P8, PPO_SUBMIT. Appends to report.txt.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campaign_upload as cu  # noqa: E402

cfg = json.load(open(f"{cu.CAMP}/ppo.json"))
MOCK = "docs/appstore/mockups"
try:
    app = cu.call("GET", "/v1/apps?filter[bundleId]=io.github.elija7580.publit").json()["data"][0]["id"]
    exps = cu.call("GET", f"/v1/apps/{app}/appStoreVersionExperimentsV2?limit=50").json().get("data", [])
    for e in exps: cu.log("experiment", e["attributes"].get("name"), e["attributes"].get("state"))
    exp = next((e for e in exps if e["attributes"].get("name") == cfg["name"]), None)
    if not exp:
        r = cu.call("POST", "/v2/appStoreVersionExperiments", {"data": {"type": "appStoreVersionExperiments",
            "attributes": {"name": cfg["name"], "trafficProportion": cfg["traffic"], "platform": "IOS"},
            "relationships": {"app": cu.rel("apps", app)}}})
        exp = r.json()["data"]
    eid = exp["id"]
    have = {t["attributes"]["name"]: t for t in cu.call("GET", f"/v2/appStoreVersionExperiments/{eid}/appStoreVersionExperimentTreatments").json().get("data", [])}
    editable = exp["attributes"].get("state") in (None, "PREPARE_FOR_SUBMISSION", "REJECTED")
    for tr in (cfg["treatments"] if editable else []):
        t = have.get(tr["name"])
        if not t:
            r = cu.call("POST", "/v1/appStoreVersionExperimentTreatments", {"data": {"type": "appStoreVersionExperimentTreatments",
                "attributes": {"name": tr["name"]}, "relationships": {"appStoreVersionExperimentV2": cu.rel("appStoreVersionExperiments", eid)}}})
            if r.status_code >= 300: continue
            t = r.json()["data"]
        tid = t["id"]
        locs = {l["attributes"]["locale"]: l["id"] for l in cu.call("GET", f"/v1/appStoreVersionExperimentTreatments/{tid}/appStoreVersionExperimentTreatmentLocalizations").json().get("data", [])}
        for loc, lang in cu.LOCALES.items():
            if loc not in locs:
                r = cu.call("POST", "/v1/appStoreVersionExperimentTreatmentLocalizations", {"data": {"type": "appStoreVersionExperimentTreatmentLocalizations",
                    "attributes": {"locale": loc}, "relationships": {"appStoreVersionExperimentTreatment": cu.rel("appStoreVersionExperimentTreatments", tid)}}})
                if r.status_code >= 300: continue
                locs[loc] = r.json()["data"]["id"]
            lid = locs[loc]
            sets = {s["attributes"]["screenshotDisplayType"]: s["id"] for s in
                    cu.call("GET", f"/v1/appStoreVersionExperimentTreatmentLocalizations/{lid}/appScreenshotSets").json().get("data", [])}
            if "APP_IPHONE_67" not in sets:
                r = cu.call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                    "relationships": {"appStoreVersionExperimentTreatmentLocalization": cu.rel("appStoreVersionExperimentTreatmentLocalizations", lid)}}})
                if r.status_code >= 300: continue
                sets["APP_IPHONE_67"] = r.json()["data"]["id"]
            sid = sets["APP_IPHONE_67"]
            for s in cu.call("GET", f"/v1/appScreenshotSets/{sid}/appScreenshots").json().get("data", []):
                cu.call("DELETE", f"/v1/appScreenshots/{s['id']}")
            n = sum(cu.put_file("appScreenshots", {}, {"appScreenshotSet": cu.rel("appScreenshotSets", sid)}, f"{MOCK}/iphone/{lang}/{f}") for f in tr["order"])
            cu.log("treatment", tr["name"], loc, n, "/", len(tr["order"]))
    if os.environ.get("PPO_START") == "1" and exp["attributes"].get("state") == "APPROVED":  # approved by Apple: start the test
        r = cu.call("PATCH", f"/v2/appStoreVersionExperiments/{eid}", {"data": {"type": "appStoreVersionExperiments", "id": eid, "attributes": {"started": True}}})
        cu.log("experiment started", r.status_code)
    if os.environ.get("PPO_SUBMIT") == "1":
        open_ = cu.call("GET", f"/v1/apps/{app}/reviewSubmissions?filter[state]=READY_FOR_REVIEW&filter[platform]=IOS").json().get("data", [])
        sub = open_[0]["id"] if open_ else cu.call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
            "attributes": {"platform": "IOS"}, "relationships": {"app": cu.rel("apps", app)}}}).json()["data"]["id"]
        r = cu.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": cu.rel("reviewSubmissions", sub), "appStoreVersionExperimentV2": cu.rel("appStoreVersionExperiments", eid)}}})
        cu.log("experiment added", r.status_code)
        r = cu.call("PATCH", f"/v1/reviewSubmissions/{sub}", {"data": {"type": "reviewSubmissions", "id": sub, "attributes": {"submitted": True}}})
        cu.log("experiment submitted", r.status_code)
    else:
        cu.log("experiment is a draft", eid)
except Exception as ex:
    cu.log("ERROR", repr(ex))
open("report.txt", "a").write("\n".join(cu.out) + "\n")
