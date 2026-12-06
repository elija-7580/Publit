#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Marks finished wish and roadmap issues as released once a build containing them is out.

publit.eu shows a wish as "done" only when its issue has the label "released"; an issue that is
closed as completed but not labelled stays "in progress" on the board for good (this happened to
about 20 wishes in Nov/Dec 2026). This script closes that gap: after every successful TestFlight
upload (.github/workflows/wishes-released.yml) each issue labelled "wish" or "roadmap" that
  - is closed as completed,
  - was closed before the build started (so the merged work is in the build),
  - has no "released" label yet,
gets "released", and "in progress" / "planned" are removed. publit-site's wishes sync then shows
the wish as done. Issues closed as "not planned" are left alone.

Run: GITHUB_TOKEN=… GITHUB_REPOSITORY=elija-7580/Publit python3 tools/wishes/mark_released.py [--before ISO] [--dry-run]
"""
import json, os, sys, urllib.parse, urllib.request
from datetime import datetime, timezone

REPO = os.environ.get("GITHUB_REPOSITORY") or "elija-7580/Publit"
TOKEN = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
LABELS = ("wish", "roadmap")
DROP = {"in progress", "planned"}


def call(url, method="GET", data=None):
    h = {"Accept": "application/vnd.github+json", "User-Agent": "publit-wishes-released"}
    if TOKEN:
        h["Authorization"] = f"Bearer {TOKEN}"
    body = None
    if data is not None:
        body = json.dumps(data).encode()
        h["Content-Type"] = "application/json"
    with urllib.request.urlopen(urllib.request.Request(url, data=body, headers=h, method=method), timeout=30) as r:
        raw = r.read()
        return json.loads(raw) if raw else None


def when(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def to_release(issues, before):
    """The issues that the build started at `before` shipped and that still lack "released"."""
    out, seen = [], set()
    for i in issues:
        if "pull_request" in i or i["number"] in seen:
            continue
        labels = {l["name"].lower() for l in i.get("labels", [])}
        if "released" in labels or i.get("state") != "closed" or i.get("state_reason") != "completed":
            continue
        if not i.get("closed_at") or when(i["closed_at"]) > before:
            continue
        seen.add(i["number"])
        out.append(i)
    return sorted(out, key=lambda i: i["number"])


def closed_issues(label):
    out, page = [], 1
    while page <= 20:
        q = urllib.parse.urlencode({"labels": label, "state": "closed", "per_page": 100, "page": page})
        batch = call(f"https://api.github.com/repos/{REPO}/issues?{q}")
        out += batch
        if len(batch) < 100:
            break
        page += 1
    return out


def main(argv):
    dry = "--dry-run" in argv
    before = datetime.now(timezone.utc)
    if "--before" in argv:
        before = when(argv[argv.index("--before") + 1])
    issues = [i for label in LABELS for i in closed_issues(label)]
    todo = to_release(issues, before)
    print(f"{len(todo)} issue(s) to mark as released (closed before {before.isoformat()})")
    for i in todo:
        n = i["number"]
        print(f"#{n} {i['title']}")
        if dry:
            continue
        base = f"https://api.github.com/repos/{REPO}/issues/{n}/labels"
        call(base, "POST", {"labels": ["released"]})
        for l in i.get("labels", []):
            if l["name"].lower() in DROP:
                call(f"{base}/{urllib.parse.quote(l['name'])}", "DELETE")


if __name__ == "__main__":
    main(sys.argv[1:])
