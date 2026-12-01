# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Read only: walk the retention message resources the team API key reaches and print them."""
import os, time, json, jwt, requests
KEY_ID, ISSUER, P8 = os.environ["KEY_ID"], os.environ["ISSUER_ID"], os.environ["P8"]
APP, MSG = "6824481988", "7b56239a-86b0-4e07-809e-02ccb5bdbfb4"
def tok():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
seen = set()
def get(url, depth=0):
    if url in seen or depth > 3: return
    seen.add(url)
    r = requests.get(url, headers={"Authorization": f"Bearer {tok()}"}, timeout=30)
    print("=====", r.status_code, url); print(r.text[:2500])
    if r.status_code != 200: return
    data = r.json().get("data"); items = data if isinstance(data, list) else [data] if data else []
    for it in items:
        for rel in (it.get("relationships") or {}).values():
            link = (rel.get("links") or {}).get("related")
            if link: get(link, depth + 1)
asc = "https://api.appstoreconnect.apple.com"
r = requests.get(f"{asc}/v1/retentionMessages?filter[app]={APP}", headers={"Authorization": f"Bearer {tok()}"}); print(r.text[:800])
get(f"{asc}/v1/retentionMessages/{MSG}")
get(f"{asc}/v1/subscriptionGroups/22587155/subscriptions?fields[subscriptions]=productId,name,state")
