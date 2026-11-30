#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Shows the newest TestFlight builds (processing, beta state, groups) with the App Store Connect API.

With --fix, a processed build that is missing from a beta group the build before it was in is added to
that group. Same JWT code as asc-profile.py, no packages needed.

Usage: asc-builds.py <key id> <issuer id> <key.p8> [--fix]
"""
import base64, json, subprocess, sys, tempfile, time, urllib.error, urllib.parse, urllib.request

key_id, issuer, key_path = sys.argv[1:4]
fix = "--fix" in sys.argv
API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "io.github.elija7580.publit"


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    parts = []
    for _ in range(2):
        n = der[i + 1]
        parts.append(der[i + 2:i + 2 + n].lstrip(b"\x00").rjust(32, b"\x00"))
        i += 2 + n
    return parts[0] + parts[1]


def token():
    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    now = int(time.time())
    payload = b64url(json.dumps({"iss": issuer, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}).encode())
    msg = f"{header}.{payload}".encode()
    with tempfile.NamedTemporaryFile() as f:
        f.write(msg)
        f.flush()
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path, f.name],
                             check=True, capture_output=True).stdout
    return f"{header}.{payload}.{b64url(der_to_raw(der))}"


TOKEN = token()


def call(method, path, body=None, query=None):
    url = API + path + ("?" + urllib.parse.urlencode(query) if query else "")
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path}: HTTP {e.code} {e.read()[:500]!r}")


app = call("GET", "/apps", query={"filter[bundleId]": BUNDLE})["data"][0]
builds = call("GET", "/builds", query={"filter[app]": app["id"], "sort": "-uploadedDate", "limit": "6",
                                       "include": "buildBetaDetail,preReleaseVersion"})
details = {d["id"]: d["attributes"] for d in builds.get("included", []) if d["type"] == "buildBetaDetails"}
rows = []
for b in builds["data"]:
    a = b["attributes"]
    det = details.get(b["relationships"]["buildBetaDetail"]["data"]["id"], {})
    rows.append(b)
    print(f"build {a['version']}: uploaded {a['uploadedDate']} processing={a['processingState']} "
          f"expired={a['expired']} encryption={a.get('usesNonExemptEncryption')} "
          f"internal={det.get('internalBuildState')} external={det.get('externalBuildState')}")

groups = call("GET", "/betaGroups", query={"filter[app]": app["id"]})["data"]
member = {}
for g in groups:
    ga = g["attributes"]
    ids = {d["id"] for d in call("GET", f"/betaGroups/{g['id']}/relationships/builds", query={"limit": "200"}).get("data", [])}
    member[g["id"]] = ids
    have = [b["attributes"]["version"] for b in rows if b["id"] in ids]
    print(f"group {ga['name']}: internal={ga.get('isInternalGroup')} allBuilds={ga.get('hasAccessToAllBuilds')} "
          f"has builds {have}")

if fix and len(rows) >= 2:
    newest, before = rows[0], rows[1]
    missing = [g for g in groups if before["id"] in member[g["id"]] and newest["id"] not in member[g["id"]]]
    if newest["attributes"]["processingState"] == "VALID" and missing:
        for g in missing:
            call("POST", f"/betaGroups/{g['id']}/relationships/builds", body={"data": [{"type": "builds", "id": newest["id"]}]})
            print("added build", newest["attributes"]["version"], "to", g["attributes"]["name"])
