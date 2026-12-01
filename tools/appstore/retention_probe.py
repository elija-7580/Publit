# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Read only: which App Store Connect / Retention Messaging endpoints the team API key reaches."""
import os, time, jwt, requests
KEY_ID, ISSUER, P8 = os.environ["KEY_ID"], os.environ["ISSUER_ID"], os.environ["P8"]
APP = "6824481988"
def tok(extra=None):
    now = int(time.time()); body = {"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}
    body.update(extra or {})
    return jwt.encode(body, P8, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
def get(url, t=None):
    r = requests.get(url, headers={"Authorization": f"Bearer {t or tok()}"}, timeout=30)
    print(r.status_code, url, r.text[:300].replace("\n", " "))
    return r
asc = "https://api.appstoreconnect.apple.com"
g = get(f"{asc}/v1/apps/{APP}/subscriptionGroups?include=subscriptions&fields[subscriptions]=productId,name")
bid = get(f"{asc}/v1/apps/{APP}?fields[apps]=bundleId").json().get("data", {}).get("attributes", {}).get("bundleId")
for path in [f"/v1/apps/{APP}/retentionMessages", f"/v1/retentionMessages?filter[app]={APP}", f"/v1/apps/{APP}/subscriptionRetentionMessages"]:
    get(asc + path)
st = tok({"bid": bid})
for base in ["https://api.storekit.itunes.apple.com", "https://api.storekit-sandbox.itunes.apple.com"]:
    get(base + "/inApps/v1/messaging/message/list", st)
