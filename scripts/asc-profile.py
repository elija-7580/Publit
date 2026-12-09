#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Fetches (or creates) an App Store provisioning profile for one bundle ID with the App Store Connect API.

Used by testflight.yml for targets added after the profile secrets were set up (the watch complications):
registers the bundle ID if needed, reuses an active profile of the same name or creates one with every
distribution certificate of the team, and writes it to <out>. No packages needed: the JWT is signed with
openssl. Exits non-zero on any failure; the caller then ships the build without that target.

Usage: asc-profile.py <key id> <issuer id> <key.p8> <bundle id> <profile name> <out.mobileprovision> [entitlement]
                     [--want <entitlement> ...]

With an entitlement (e.g. com.apple.developer.carplay-driving-task): a reused profile without it is deleted
and made again, since capabilities turned on for the App ID later only reach new profiles. Exits with 3
when even the new profile lacks it (the capability is not on yet); nothing is written then.

With --want (e.g. com.apple.developer.ubiquity-kvstore-identifier for iCloud, #59): optional entitlements. A reused
profile without one is made again only when the App ID has that capability turned on, so a capability that is
still off never costs a new profile per build, and a missing one never fails the build.
"""
import base64, json, plistlib, subprocess, sys, tempfile, time, urllib.error, urllib.parse, urllib.request

key_id, issuer, key_path, bundle_id, name, out = sys.argv[1:7]
args = sys.argv[7:]
wanted = []
if "--want" in args:
    wanted = args[args.index("--want") + 1:]
    args = args[:args.index("--want")]
required = args[0] if args else None
# Capability of the App ID (App Store Connect API capabilityType) that brings each optional entitlement.
CAPABILITY = {"com.apple.developer.ubiquity-kvstore-identifier": "ICLOUD"}
API = "https://api.appstoreconnect.apple.com/v1"


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    """ECDSA signature: DER SEQUENCE(r, s) from openssl to the 64-byte r||s a JWT wants."""
    assert der[0] == 0x30
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    parts = []
    for _ in range(2):
        assert der[i] == 0x02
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
    except urllib.error.HTTPError as e:  # show Apple's reason (e.g. 409: name taken, invalid certificate)
        print(f"{method} {path}: HTTP {e.code}: {e.read().decode(errors='replace')[:800]}", file=sys.stderr)
        raise


bundles = call("GET", "/bundleIds", query={"filter[identifier]": bundle_id, "limit": "5"})["data"]
bundle = next((b for b in bundles if b["attributes"]["identifier"] == bundle_id), None)
if bundle is None:
    bundle = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
        "identifier": bundle_id, "name": name, "platform": "IOS"}}})["data"]
    print("registered", bundle_id)

profiles = call("GET", "/profiles", query={"filter[name]": name, "limit": "10"})["data"]
active = [p for p in profiles if p["attributes"].get("profileState") == "ACTIVE"
          and p["attributes"].get("profileType") == "IOS_APP_STORE"]


def has(content, entitlement):
    raw = base64.b64decode(content)
    start, end = raw.find(b"<?xml"), raw.find(b"</plist>")
    if start < 0 or end < 0:
        return False
    ents = plistlib.loads(raw[start:end + len(b"</plist>")]).get("Entitlements", {})
    return bool(ents.get(entitlement))


def has_required(content):
    return not required or has(content, required)


def missing_wanted(content):
    """Optional entitlements the profile lacks although the App ID has their capability on."""
    lacking = [w for w in wanted if not has(content, w)]
    if not lacking:
        return []
    try:
        caps = {c["attributes"].get("capabilityType") for c in
                call("GET", f"/bundleIds/{bundle['id']}/bundleIdCapabilities", query={"limit": "200"})["data"]}
    except Exception as e:  # not readable: keep the profile as it is
        print("warning: capabilities not readable:", e)
        return []
    return [w for w in lacking if CAPABILITY.get(w) in caps]


if active and not has_required(active[0]["attributes"]["profileContent"]):
    call("DELETE", "/profiles/" + active[0]["id"])
    print("deleted profile without", required)
    active = []
if active and (stale := missing_wanted(active[0]["attributes"]["profileContent"])):
    call("DELETE", "/profiles/" + active[0]["id"])
    print("deleted profile without", ", ".join(stale), "(on for the App ID now)")
    active = []
if active:
    content = active[0]["attributes"]["profileContent"]
    print("reusing profile", name)
else:
    # A profile of the same name that is no longer active (it turns INVALID when a capability of the App ID
    # changes) blocks a new one with that name (409), so it goes first.
    for p in profiles:
        if p["attributes"].get("profileState") != "ACTIVE":
            call("DELETE", "/profiles/" + p["id"])
            print("deleted", str(p["attributes"].get("profileState", "inactive")).lower(), "profile", name)
    now = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime())
    certs = [c for c in call("GET", "/certificates", query={"limit": "50"})["data"]
             if c["attributes"].get("certificateType") in ("DISTRIBUTION", "IOS_DISTRIBUTION")
             and (c["attributes"].get("expirationDate") or "9999") > now]
    if not certs:
        sys.exit("no distribution certificate")
    created = call("POST", "/profiles", {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
            "certificates": {"data": [{"type": "certificates", "id": c["id"]} for c in certs]},
        }}})["data"]
    content = created["attributes"]["profileContent"]
    print("created profile", name)
if not has_required(content):
    print("profile has no", required)
    sys.exit(3)
for w in wanted:
    print(("profile has " if has(content, w) else "profile without ") + w)
open(out, "wb").write(base64.b64decode(content))
