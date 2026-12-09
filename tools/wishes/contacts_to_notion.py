#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Copies the e-mail addresses people left with wishes into Elija's private Notion database.

The addresses never go to GitHub: this reads them from the wish server (GET /api/wishes/contacts
with WISHES_CONTACTS_TOKEN) and writes them straight to Notion, one row per wish with its title,
id, address, issue link and date. Rows whose address is gone on the server (deleted after a year,
with the wish, or on request) are moved to the trash, so Notion never keeps more than the server.
Nothing personal is printed: this runs in a public repository, so the log only shows counts.

Environment:
  WISHES_CONTACTS_TOKEN  token from `wishes.py contacts-token` on the server (secret)
  NOTION_TOKEN           Notion integration with access to the database (secret)
  NOTION_CONTACTS_DB     database id (default: "Wunsch-Kontakte (privat)" under the private page "Publit")
Without both tokens it does nothing.
"""
import json, os, sys, time, urllib.error, urllib.request

API = os.environ.get("WISHES_CONTACTS_API", "https://publit.eu/api/wishes/contacts")
LINKS = os.environ.get("WISHES_LINKS", "https://raw.githubusercontent.com/elija-7580/publit-site/main/wuensche/links.json")
DB = os.environ.get("NOTION_CONTACTS_DB") or "42c618c1167e81ee8360e8a4b31b1fac"
NOTION = "https://api.notion.com/v1"
WISH_TOKEN = os.environ.get("WISHES_CONTACTS_TOKEN", "")
NOTION_TOKEN = os.environ.get("NOTION_TOKEN", "")


def call(url, method="GET", data=None, headers=None):
    h = {"User-Agent": "publit-wish-contacts", "Accept": "application/json"} | (headers or {})
    body = None
    if data is not None:
        body = json.dumps(data).encode()
        h["Content-Type"] = "application/json"
    with urllib.request.urlopen(urllib.request.Request(url, data=body, headers=h, method=method), timeout=30) as r:
        return json.load(r)


def notion(method, path, data=None):
    return call(NOTION + path, method, data, {"Authorization": f"Bearer {NOTION_TOKEN}", "Notion-Version": "2022-06-28"})


def issue_url(wish, links):
    """The first GitHub issue linked to the wish (publit-site's wuensche/links.json), or None."""
    for ref in links.get(str(wish)) or []:
        repo, _, num = ref.partition("#")
        if repo and num.isdigit():
            return f"https://github.com/{repo}/issues/{num}"
    return None


def row(contact, links):
    """Notion properties of one contact."""
    p = {"Wunsch": {"title": [{"text": {"content": (contact.get("title") or f"Wunsch {contact['wish']}")[:200]}}]},
         "Wunsch-ID": {"number": contact["wish"]},
         "E-Mail": {"email": contact["email"]}}
    url = issue_url(contact["wish"], links)
    if url:
        p["Issue"] = {"url": url}
    if contact.get("created"):
        p["Eingetragen"] = {"date": {"start": time.strftime("%Y-%m-%d", time.gmtime(contact["created"]))}}
    return p


def plan(contacts, existing):
    """(contacts to add, page ids to trash, (page id, issue-less contact) to update).

    existing: {wish id: (page id, e-mail, has issue)}. A changed address replaces the row."""
    want = {c["wish"]: c for c in contacts}
    add = [c for w, c in sorted(want.items()) if w not in existing or existing[w][1] != c["email"]]
    trash = [pid for w, (pid, mail, _) in existing.items() if w not in want or want[w]["email"] != mail]
    refresh = [(existing[w][0], c) for w, c in sorted(want.items())
               if w in existing and existing[w][1] == c["email"] and not existing[w][2]]
    return add, trash, refresh


def existing_rows():
    out, cursor = {}, None
    while True:
        q = {"page_size": 100} | ({"start_cursor": cursor} if cursor else {})
        r = notion("POST", f"/databases/{DB}/query", q)
        for p in r["results"]:
            props = p["properties"]
            wid = (props.get("Wunsch-ID") or {}).get("number")
            if wid is not None:
                out[int(wid)] = (p["id"], (props.get("E-Mail") or {}).get("email") or "", bool((props.get("Issue") or {}).get("url")))
        if not r.get("has_more"):
            return out
        cursor = r["next_cursor"]


def main():
    if not WISH_TOKEN or not NOTION_TOKEN:
        print("WISHES_CONTACTS_TOKEN or NOTION_TOKEN not set: nothing to do.")
        return
    try:
        contacts = call(API, headers={"Authorization": f"Bearer {WISH_TOKEN}"})["contacts"]
    except urllib.error.HTTPError as e:
        sys.exit(f"Wish server answered {e.code} (404 = wrong token or old wishes.py on the server).")
    try:
        links = call(LINKS)
    except (urllib.error.URLError, ValueError):
        links = {}
    add, trash, refresh = plan(contacts, existing_rows())
    for pid in trash:
        notion("PATCH", f"/pages/{pid}", {"archived": True})
    for c in add:
        notion("POST", "/pages", {"parent": {"database_id": DB}, "properties": row(c, links)})
    updated = 0
    for pid, c in refresh:
        url = issue_url(c["wish"], links)
        if url:
            notion("PATCH", f"/pages/{pid}", {"properties": {"Issue": {"url": url}}})
            updated += 1
    print(f"Wish contacts: {len(contacts)} on the server, {len(add)} added, {len(trash)} removed, {updated} linked to an issue.")


if __name__ == "__main__":
    main()
