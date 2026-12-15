#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Create the In-App Events and Custom Product Pages from docs/appstore/campaigns/ as DRAFTS in App Store Connect.

Never submits anything for review and never publishes: that stays a manual step in App Store Connect.
Idempotent: an event (by reference name) or page (by name) that already exists is left alone,
unless REPLACE=1, which refreshes texts and images of drafts only.

env: KEY_ID, ISSUER_ID, P8 (App Store Connect API key), ONLY (optional: "events" or "pages").
Writes report.txt.
"""
import hashlib, io, json, os, time
import jwt, requests
from PIL import Image

KEY_ID, ISSUER, P8 = os.environ["KEY_ID"], os.environ["ISSUER_ID"], os.environ["P8"]
API = "https://api.appstoreconnect.apple.com"
CAMP = "docs/appstore/campaigns"
ART = f"{CAMP}/art"
LOCALES = {"de-DE": "de", "en-GB": "en", "en-US": "en"}
REPLACE = os.environ.get("REPLACE") == "1"
ONLY = os.environ.get("ONLY", "")
EUROPE = ("ALB AND AUT BEL BGR BIH BLR CHE CYP CZE DEU DNK ESP EST FIN FRA GBR GRC HRV HUN IRL ISL ITA LIE LTU LUX LVA "
          "MCO MDA MKD MLT MNE NLD NOR POL PRT ROU SMR SRB SVK SVN SWE TUR UKR XKS").split()
out = []


def log(*a):
    s = " ".join(str(x) for x in a); print(s, flush=True); out.append(s)


def tok():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256",
                      headers={"kid": KEY_ID, "typ": "JWT"})


def call(m, p, b=None):
    for attempt in range(3):  # App Store Connect sometimes answers very slowly
        try:
            r = requests.request(m, API + p, json=b, headers={"Authorization": "Bearer " + tok()}, timeout=120)
            break
        except requests.exceptions.Timeout:
            if attempt == 2 or m == "POST":
                raise
            time.sleep(15)
    if r.status_code >= 300: log("!!", m, p, r.status_code, r.text[:3000])
    return r


def rel(t, i): return {"data": {"type": t, "id": i}}


def png(path):
    b = io.BytesIO(); Image.open(path).convert("RGB").save(b, "PNG"); return b.getvalue()


def put_file(kind, attrs, relation, path, checksum=True):
    """Reserve, upload and commit one asset (screenshot or event image)."""
    data = png(path)
    r = call("POST", f"/v1/{kind}", {"data": {"type": kind, "attributes": {"fileName": os.path.basename(path), "fileSize": len(data), **attrs},
                                               "relationships": relation}})
    if r.status_code >= 300: return False
    a = r.json()["data"]
    for op in a["attributes"]["uploadOperations"]:
        h = {x["name"]: x["value"] for x in op.get("requestHeaders", [])}
        requests.request(op["method"], op["url"], headers=h, data=data[op["offset"]:op["offset"] + op["length"]], timeout=120).raise_for_status()
    done = {"uploaded": True}
    if checksum: done["sourceFileChecksum"] = hashlib.md5(data).hexdigest()
    for k in range(5):  # Apple sometimes refuses the commit right after the upload (403/409); it works a little later
        if call("PATCH", f"/v1/{kind}/{a['id']}", {"data": {"type": kind, "id": a["id"], "attributes": done}}).status_code < 300: return True
        time.sleep(10 * (k + 1))
    return False


def territories(app):
    """European territories the app is available in (falls back to the fixed list)."""
    try:
        av = call("GET", f"/v1/apps/{app}/appAvailabilityV2").json()["data"]["id"]
        ids, url = [], f"/v2/appAvailabilities/{av}/territoryAvailabilities?limit=200&include=territory"
        r = call("GET", url).json()
        for t in r.get("data", []):
            if t["attributes"].get("available"):
                ids.append(t["relationships"]["territory"]["data"]["id"])
        got = [t for t in EUROPE if t in ids]
        if got: return got
    except Exception as e:
        log("territories fallback", repr(e))
    return EUROPE


# ---------- In-App Events ----------

def events(app, primary):
    terr = territories(app)
    log("territories", len(terr), " ".join(terr))
    have = {e["attributes"]["referenceName"]: e for e in call("GET", f"/v1/apps/{app}/appEvents?limit=200").json().get("data", [])}
    for ev in json.load(open(f"{CAMP}/events.json"))["events"]:
        ref = ev["reference"]
        attrs = {"referenceName": ref, "badge": ev["badge"], "purpose": ev["purpose"], "priority": ev["priority"],
                 "purchaseRequirement": "NO_COST_ASSOCIATED", "primaryLocale": primary,
                 "territorySchedules": [{"territories": terr, "publishStart": ev["publish"], "eventStart": ev["start"], "eventEnd": ev["end"]}]}
        if ev.get("deepLink"): attrs["deepLink"] = ev["deepLink"]
        if ref in have:
            e = have[ref]; state = e["attributes"].get("eventState")
            if not REPLACE or state not in ("DRAFT", "REJECTED"):  # READY_FOR_REVIEW is locked inside a submission
                log("event exists", ref, state); continue
            eid = e["id"]; attrs.pop("primaryLocale")
            call("PATCH", f"/v1/appEvents/{eid}", {"data": {"type": "appEvents", "id": eid, "attributes": attrs}})
        else:
            r = call("POST", "/v1/appEvents", {"data": {"type": "appEvents", "attributes": attrs, "relationships": {"app": rel("apps", app)}}})
            if r.status_code >= 300: log("event FAILED", ref); continue
            eid = r.json()["data"]["id"]
        locs = {l["attributes"]["locale"]: l["id"] for l in call("GET", f"/v1/appEvents/{eid}/localizations?limit=50").json().get("data", [])}
        for loc, lang in LOCALES.items():
            t = ev[lang]
            la = {"name": t["name"], "shortDescription": t["short"], "longDescription": t["long"]}
            if loc in locs:
                lid = locs[loc]
                call("PATCH", f"/v1/appEventLocalizations/{lid}", {"data": {"type": "appEventLocalizations", "id": lid, "attributes": la}})
            else:
                r = call("POST", "/v1/appEventLocalizations", {"data": {"type": "appEventLocalizations", "attributes": {"locale": loc, **la},
                                                                         "relationships": {"appEvent": rel("appEvents", eid)}}})
                if r.status_code >= 300: continue
                lid = r.json()["data"]["id"]
            shots = call("GET", f"/v1/appEventLocalizations/{lid}/appEventScreenshots").json().get("data", [])
            n = 0
            for asset, suffix in (("EVENT_CARD", "card"), ("EVENT_DETAILS_PAGE", "details")):
                old = [x for x in shots if x["attributes"].get("appEventAssetType") == asset]
                if [x for x in old if call("DELETE", f"/v1/appEventScreenshots/{x['id']}").status_code >= 300]:
                    log("event", ref, loc, asset, "old image cannot be removed yet"); continue
                n += put_file("appEventScreenshots", {"appEventAssetType": asset},
                              {"appEventLocalization": rel("appEventLocalizations", lid)}, f"{ART}/events/{ev['id']}-{lang}-{suffix}.png", checksum=False)
            log("event", ref, loc, "images", n, "/ 2")


# ---------- Custom Product Pages ----------

def page_locs(pid):
    vs = call("GET", f"/v1/appCustomProductPages/{pid}/appCustomProductPageVersions").json().get("data", [])
    if not vs:
        r = call("POST", "/v1/appCustomProductPageVersions", {"data": {"type": "appCustomProductPageVersions",
                                                                      "relationships": {"appCustomProductPage": rel("appCustomProductPages", pid)}}})
        if r.status_code >= 300: return None, {}
        vs = [r.json()["data"]]
    # An approved page is live and locked: edits go into a new version, which then goes to review.
    edit = [v for v in vs if (v["attributes"].get("state") or "PREPARE_FOR_SUBMISSION") in ("PREPARE_FOR_SUBMISSION", "REJECTED")]
    if not edit and REPLACE:
        r = call("POST", "/v1/appCustomProductPageVersions", {"data": {"type": "appCustomProductPageVersions",
                                                                      "relationships": {"appCustomProductPage": rel("appCustomProductPages", pid)}}})
        if r.status_code < 300: edit = [r.json()["data"]]; log("page new version", pid)
    vid = (edit or vs)[0]["id"]
    ls = call("GET", f"/v1/appCustomProductPageVersions/{vid}/appCustomProductPageLocalizations").json().get("data", [])
    return vid, {l["attributes"]["locale"]: l["id"] for l in ls}


def pages(app, primary):
    have = {p["attributes"]["name"]: p for p in call("GET", f"/v1/apps/{app}/appCustomProductPages?limit=100").json().get("data", [])}
    for pg in json.load(open(f"{CAMP}/pages.json"))["pages"]:
        name = pg["name"]
        if name in have and not REPLACE:
            log("page exists", name); continue
        if name in have:
            pid = have[name]["id"]
        else:
            # One request creates page, version and the primary localization (inline ids), as App Store Connect requires.
            body = {"data": {"type": "appCustomProductPages", "attributes": {"name": name},
                             "relationships": {"app": rel("apps", app),
                                               "appCustomProductPageVersions": {"data": [{"type": "appCustomProductPageVersions", "id": "${v1}"}]}}},
                    "included": [{"type": "appCustomProductPageVersions", "id": "${v1}",
                                  "relationships": {"appCustomProductPageLocalizations": {"data": [{"type": "appCustomProductPageLocalizations", "id": "${l1}"}]}}},
                                 {"type": "appCustomProductPageLocalizations", "id": "${l1}",
                                  "attributes": {"locale": primary, "promotionalText": pg[LOCALES.get(primary, "en")]["promo"]}}]}
            r = call("POST", "/v1/appCustomProductPages", body)
            if r.status_code >= 300: log("page FAILED", name); continue
            pid = r.json()["data"]["id"]
        vid, locs = page_locs(pid)
        if not vid: log("page has no version", name); continue
        vstate = (call("GET", f"/v1/appCustomProductPageVersions/{vid}").json().get("data", {}).get("attributes", {}) or {}).get("state")
        if name in have and vstate not in (None, "PREPARE_FOR_SUBMISSION", "REJECTED"):
            log("page not a draft, left alone", name, vstate); continue
        for loc, lang in LOCALES.items():
            promo = pg[lang]["promo"]
            if loc in locs:
                lid = locs[loc]
                call("PATCH", f"/v1/appCustomProductPageLocalizations/{lid}", {"data": {"type": "appCustomProductPageLocalizations", "id": lid,
                                                                                         "attributes": {"promotionalText": promo}}})
            else:
                r = call("POST", "/v1/appCustomProductPageLocalizations", {"data": {"type": "appCustomProductPageLocalizations",
                    "attributes": {"locale": loc, "promotionalText": promo},
                    "relationships": {"appCustomProductPageVersion": rel("appCustomProductPageVersions", vid)}}})
                if r.status_code >= 300: continue
                lid = r.json()["data"]["id"]
            sets = {s["attributes"]["screenshotDisplayType"]: s["id"]
                    for s in call("GET", f"/v1/appCustomProductPageLocalizations/{lid}/appScreenshotSets").json().get("data", [])}
            # iPhone gets the page's own screenshots; iPad reuses the default ones so the page is complete on both.
            for dtype, d in (("APP_IPHONE_67", f"{ART}/pages/{pg['id']}/iphone/{lang}"), ("APP_IPAD_PRO_3GEN_129", f"docs/appstore/mockups/ipad/{lang}")):
                if not os.path.isdir(d): log("missing", d); continue
                if dtype not in sets:
                    r = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": dtype},
                        "relationships": {"appCustomProductPageLocalization": rel("appCustomProductPageLocalizations", lid)}}})
                    if r.status_code >= 300: continue
                    sets[dtype] = r.json()["data"]["id"]
                sid = sets[dtype]
                for s in call("GET", f"/v1/appScreenshotSets/{sid}/appScreenshots").json().get("data", []):
                    call("DELETE", f"/v1/appScreenshots/{s['id']}")
                files = sorted(f for f in os.listdir(d) if f.endswith(".png"))[:10]
                n = sum(put_file("appScreenshots", {}, {"appScreenshotSet": rel("appScreenshotSets", sid)}, f"{d}/{f}") for f in files)
                log("page", name, loc, dtype, n, "/", len(files))
        log("page url id", name, pid)


if __name__ == "__main__":
    try:
        a = call("GET", "/v1/apps?filter[bundleId]=io.github.elija7580.publit").json()["data"][0]
        app, primary = a["id"], a["attributes"].get("primaryLocale", "en-US")
        log("app", app, "primary locale", primary)
        if ONLY in ("", "events"): events(app, primary)
        if ONLY in ("", "pages"): pages(app, primary)
        log("done: drafts only, nothing was submitted for review")
    except Exception as e:
        log("ERROR", repr(e))
    open("report.txt", "w").write("\n".join(out) + "\n")
