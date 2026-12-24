#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Applies docs/appstore/campaigns/aso.json to App Store Connect.

ASO=promo  only the promotional text of the live version (allowed at any time, no review needed).
ASO=next   name and subtitle (editable app info) plus keywords, description and promotional text of the
           version being prepared; missing store languages are created. Goes live with that version.
           ASO_VERSION_ID (optional) picks that version; the App Store release workflow passes the version it
           prepares, so every store release carries aso.json (tools/appstore/release_submit.py).
Nothing is submitted for review here. env: KEY_ID, ISSUER_ID, P8, ASO. Appends to report.txt.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campaign_upload as cu  # noqa: E402

EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "WAITING_FOR_REVIEW", "INVALID_BINARY"}
cfg = {k: v for k, v in json.load(open(f"{cu.CAMP}/aso.json")).items() if not k.startswith("_")}
mode = os.environ.get("ASO", "promo")


def state(a): return a.get("appStoreState") or a.get("appVersionState") or a.get("state")


def upsert(kind, parent_rel, parent_type, parent_id, have, loc, attrs):
    if loc in have:
        r = cu.call("PATCH", f"/v1/{kind}/{have[loc]}", {"data": {"type": kind, "id": have[loc], "attributes": attrs}})
    else:
        r = cu.call("POST", f"/v1/{kind}", {"data": {"type": kind, "attributes": {"locale": loc, **attrs},
                    "relationships": {parent_rel: cu.rel(parent_type, parent_id)}}})
    cu.log(kind, loc, r.status_code, "" if r.status_code < 300 else r.text[:400])


try:
    app = cu.call("GET", "/v1/apps?filter[bundleId]=io.github.elija7580.publit").json()["data"][0]["id"]
    versions = cu.call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=5").json().get("data", [])
    for v in versions: cu.log("version", v["attributes"].get("versionString"), state(v["attributes"]))
    if mode == "promo":
        live = next(v for v in versions if state(v["attributes"]) == "READY_FOR_SALE")
        for l in cu.call("GET", f"/v1/appStoreVersions/{live['id']}/appStoreVersionLocalizations?limit=50").json().get("data", []):
            loc = l["attributes"]["locale"]
            if loc in cfg:
                upsert("appStoreVersionLocalizations", "appStoreVersion", "appStoreVersions", live["id"], {loc: l["id"]}, loc, {"promotionalText": cfg[loc]["promo"]})
    else:
        vid = os.environ.get("ASO_VERSION_ID")
        nxt = next((v for v in versions if (v["id"] == vid if vid else state(v["attributes"]) in EDITABLE)), None)
        if not nxt:
            raise SystemExit("no version in preparation: create the next version first (App Store release workflow)")
        cu.log("next version", nxt["attributes"]["versionString"])
        infos = cu.call("GET", f"/v1/apps/{app}/appInfos").json().get("data", [])
        info = next((i for i in infos if state(i["attributes"]) != "READY_FOR_SALE"), None)
        if info:
            have = {l["attributes"]["locale"]: l["id"] for l in cu.call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations?limit=50").json().get("data", [])}
            for loc, t in cfg.items():
                attrs = {"name": t["name"], "subtitle": t["subtitle"]}
                if loc not in have:  # a new language needs it, or App Review refuses the version
                    attrs["privacyPolicyUrl"] = "https://publit.eu/privacy/"
                upsert("appInfoLocalizations", "appInfo", "appInfos", info["id"], have, loc, attrs)
        else:
            cu.log("no editable app info: name and subtitle unchanged")
        vl = cu.call("GET", f"/v1/appStoreVersions/{nxt['id']}/appStoreVersionLocalizations?limit=50").json().get("data", [])
        have = {l["attributes"]["locale"]: l["id"] for l in vl}
        news = {l["attributes"]["locale"]: l["attributes"].get("whatsNew") for l in vl}
        # A language another tool created (e.g. the screenshot upload) can lack the support URL,
        # which App Review requires: fill it there too, never overwrite a link that is set.
        missing = {l["attributes"]["locale"] for l in vl if not l["attributes"].get("supportUrl")}
        # New languages need a support URL (and get the marketing URL), copied from the existing English page.
        base = next((l["attributes"] for l in vl if l["attributes"]["locale"] in ("en-GB", "en-US")), {})
        links = {k: base.get(k) or d for k, d in (("supportUrl", "https://github.com/elija-7580/Publit/issues"),
                                                   ("marketingUrl", "https://publit.eu/"))}
        for loc, t in cfg.items():
            attrs = {"keywords": t["keywords"], "description": t["description"], "promotionalText": t["promo"]}
            if loc not in have:  # existing languages keep their own links
                attrs.update(links)
            elif loc in missing:
                attrs["supportUrl"] = links["supportUrl"]
            if loc not in have and (news.get("en-GB") or news.get("en-US")):
                attrs["whatsNew"] = news.get("en-GB") or news.get("en-US")
            upsert("appStoreVersionLocalizations", "appStoreVersion", "appStoreVersions", nxt["id"], have, loc, attrs)
        for loc in sorted(missing - set(cfg)):  # languages without aso.json texts still need the link
            upsert("appStoreVersionLocalizations", "appStoreVersion", "appStoreVersions", nxt["id"], have, loc,
                   {"supportUrl": links["supportUrl"]})
except SystemExit as ex:
    cu.log("STOP", str(ex))
except Exception as ex:
    cu.log("ERROR", repr(ex))
open("report.txt", "a").write("\n".join(cu.out) + "\n")
print("\n".join(cu.out))
