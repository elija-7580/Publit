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
