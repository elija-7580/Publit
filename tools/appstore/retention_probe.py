# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Fill the draft retention message (still PREPARE_FOR_SUBMISSION, nothing is submitted) and print what Apple answers."""
import os, time, json, jwt, requests
KEY_ID, ISSUER, P8 = os.environ["KEY_ID"], os.environ["ISSUER_ID"], os.environ["P8"]
VER = "b65f9936-3b6d-4500-9604-217db0b51388"
def tok():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
asc = "https://api.appstoreconnect.apple.com"
def call(method, path, body=None):
    r = requests.request(method, asc + path, headers={"Authorization": f"Bearer {tok()}", "Content-Type": "application/json"}, data=json.dumps(body) if body else None, timeout=30)
    print("=====", r.status_code, method, path); print(r.text[:1500]); return r
H = {"en-GB": ("Your support keeps Publit free for everyone", "Publit has no ads and no tracking. Your support pays for servers and live data, so new cities and features keep coming."),
     "de-DE": ("Deine Unterstützung hält Publit für alle kostenlos", "Publit hat keine Werbung und kein Tracking. Deine Unterstützung zahlt Server und Live-Daten, damit neue Städte und Funktionen kommen.")}
MSG = "7b56239a-86b0-4e07-809e-02ccb5bdbfb4"
SUBS = ["6835666404", "6835664877", "6835664464", "6835665915", "6835665377", "6835663821"]
subs = {"data": [{"type": "subscriptions", "id": i} for i in SUBS]}
ver = {"data": {"type": "retentionMessageVersions", "id": VER}}
for t in ["retentionMessagePlacements", "retentionMessageVersionPlacements", "retentionMessagePlacement"]:
    r = call("POST", "/v1/" + t, {"data": {"type": t, "relationships": {"retentionMessageVersion": ver, "subscriptions": subs}}})
    if r.status_code != 404: break
for t in ["retentionMessageImages", "retentionMessageVersionImages", "retentionMessageImage"]:
    r = call("POST", "/v1/" + t, {"data": {"type": t, "attributes": {"fileName": "retention.png", "fileSize": 69975},
         "relationships": {"retentionMessageVersion": ver}}})
    if r.status_code != 404: break
