#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Read-only: the current App Store metadata of Publit (name, subtitle, keywords, promotional text,
description per language, versions, categories) into docs/appstore/campaigns/aso-current.json."""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campaign_upload as cu  # noqa: E402

out = {}
app = cu.call("GET", "/v1/apps?filter[bundleId]=io.github.elija7580.publit").json()["data"][0]
out["app"] = app["attributes"]
infos = cu.call("GET", f"/v1/apps/{app['id']}/appInfos?include=primaryCategory,secondaryCategory").json()
out["appInfos"] = []
for i in infos.get("data", []):
    locs = cu.call("GET", f"/v1/appInfos/{i['id']}/appInfoLocalizations?limit=50").json().get("data", [])
    out["appInfos"].append({"state": i["attributes"].get("appStoreState") or i["attributes"].get("state"),
                            "relationships": {k: (v.get("data") or {}).get("id") for k, v in i.get("relationships", {}).items() if isinstance(v.get("data"), dict)},
                            "localizations": {l["attributes"]["locale"]: l["attributes"] for l in locs}})
out["versions"] = []
for v in cu.call("GET", f"/v1/apps/{app['id']}/appStoreVersions?filter[platform]=IOS&limit=3").json().get("data", []):
    locs = cu.call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=50").json().get("data", [])
    out["versions"].append({"version": v["attributes"].get("versionString"), "state": v["attributes"].get("appStoreState"),
                            "localizations": {l["attributes"]["locale"]: l["attributes"] for l in locs}})
json.dump(out, open("docs/appstore/campaigns/aso-current.json", "w"), ensure_ascii=False, indent=1)
print(json.dumps(out, ensure_ascii=False)[:3000])

# Review state: which submissions are open, since when, and what is in them (why a version waits).
out["reviewSubmissions"] = []
for s in cu.call("GET", f"/v1/reviewSubmissions?filter[app]={app['id']}&limit=10").json().get("data", []):
    a = s["attributes"]
    if a.get("state") in ("COMPLETE",): continue
    items = cu.call("GET", f"/v1/reviewSubmissions/{s['id']}/items?limit=50").json().get("data", [])
    out["reviewSubmissions"].append({"id": s["id"], "state": a.get("state"), "submittedDate": a.get("submittedDate"),
                                     "platform": a.get("platform"),
                                     "items": [{"state": i["attributes"].get("state"),
                                                "kind": [k for k, v in i.get("relationships", {}).items() if (v.get("data") or None)]} for i in items]})
for v in cu.call("GET", f"/v1/apps/{app['id']}/appStoreVersions?filter[platform]=IOS&limit=3&include=build").json().get("data", []):
    b = (v.get("relationships", {}).get("build", {}) or {}).get("data")
    if b:
        bd = cu.call("GET", f"/v1/builds/{b['id']}").json().get("data", {}).get("attributes", {})
        for x in out["versions"]:
            if x["version"] == v["attributes"].get("versionString"):
                x["build"] = {k: bd.get(k) for k in ("version", "processingState", "expired", "uploadedDate", "expirationDate")}
                x["createdDate"] = v["attributes"].get("createdDate")
terr = cu.call("GET", f"/v1/apps/{app['id']}/appAvailabilityV2").json()
out["availability"] = terr.get("data", {}).get("attributes", {}) if terr.get("data") else terr.get("errors")
json.dump(out, open("docs/appstore/campaigns/aso-current.json", "w"), ensure_ascii=False, indent=1)
print(json.dumps({k: out[k] for k in ("reviewSubmissions", "availability")}, ensure_ascii=False)[:4000])
print(json.dumps([{k: v.get(k) for k in ("version", "state", "build", "createdDate")} for v in out["versions"]]))
