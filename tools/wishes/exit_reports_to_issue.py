#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Keeps one issue here with the "Not right?" reports for "Board at the front/middle/back".

The apps send a report when someone corrects the part of the train to board (ExitAdvice). The wish
server on publit.eu counts them per station, line and direction (GET /api/wishes/exit-reports; only
station facts, nothing about the person). This script writes that table into one issue, found by
its marker <!-- publit-exit-reports -->, and creates it on the first report. Station and line names
come from the transit data via the apps, so they are defused like wish texts.

Runs in .github/workflows/wishes-to-issues.yml with the workflow's own token.
Run: GITHUB_TOKEN=… GITHUB_REPOSITORY=elija-7580/Publit python3 tools/wishes/exit_reports_to_issue.py [--dry-run]
"""
import json, os, sys, urllib.error, urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from wishes_to_issues import call, defang  # noqa: E402

API = os.environ.get("EXIT_REPORTS_API", "https://publit.eu/api/wishes/exit-reports")
REPO = os.environ.get("GITHUB_REPOSITORY") or "elija-7580/Publit"
MARKER = "<!-- publit-exit-reports -->"
TITLE = "Boarding hint: \"Not right?\" reports"
PART = {"front": "front", "middle": "middle", "back": "back", "": "nothing"}


def cell(text):
    return defang(str(text or "")).replace("|", "/").replace("\n", " ").strip() or "–"


def body(reports):
    lines = ["Reports from the apps' **Not right?** under *Board at the front / middle / back*, counted per "
             "station, line and direction (last 12 months, most first). Updated automatically every hour.",
             "", "Fix the cause in OpenStreetMap (stairs, lifts, platform) or in `ExitAdvice`; "
             "the person's own correction already applies on their device.", "",
             "| Reports | Station | Line → direction | For | Publit said | Right | Last | Map |",
             "|---:|---|---|---|---|---|---|---|"]
    for r in reports:
        where = f"[map](https://www.openstreetmap.org/?mlat={r['lat']}&mlon={r['lon']}#map=18/{r['lat']}/{r['lon']})" \
            if isinstance(r.get("lat"), (int, float)) and isinstance(r.get("lon"), (int, float)) else "–"
        lines.append(f"| {int(r.get('reports') or 0)} | {cell(r.get('station'))} | {cell(r.get('line'))} → "
                     f"{cell(r.get('headsign'))} | {'change' if r.get('change') else 'exit'} | "
                     f"{PART.get(r.get('said') or '', 'nothing')} | {PART.get(r.get('right'), cell(r.get('right')))} | "
                     f"{cell(r.get('last'))} | {where} |")
    if not reports:
        lines.append("| | No reports yet | | | | | | |")
    return "\n".join(lines) + f"\n\n{MARKER}\n"


def find_issue():
    for page in range(1, 6):
        batch = call(f"https://api.github.com/repos/{REPO}/issues?state=all&creator=github-actions%5Bbot%5D"
                     f"&per_page=100&page={page}")
        for i in batch:
            if MARKER in (i.get("body") or "") and "pull_request" not in i:
                return i
        if len(batch) < 100:
            return None
    return None


def main(dry):
    try:
        with urllib.request.urlopen(urllib.request.Request(API, headers={"User-Agent": "publit-exit-reports"}), timeout=30) as r:
            reports = json.load(r).get("reports") or []
    except (urllib.error.URLError, ValueError) as e:
        print(f"exit reports not available: {e}")         # the server may not have the endpoint yet
        return
    text = body(reports)
    if dry:
        print(text)
        return
    issue = find_issue()
    if issue is None:
        if not reports:
            print("no reports, no issue")
            return
        made = call(f"https://api.github.com/repos/{REPO}/issues", "POST", {"title": TITLE, "body": text})
        print(f"created #{made['number']}")
    elif issue.get("body") != text:
        call(f"https://api.github.com/repos/{REPO}/issues/{issue['number']}", "PATCH", {"body": text})
        print(f"updated #{issue['number']}")
    else:
        print("unchanged")


if __name__ == "__main__":
    main("--dry-run" in sys.argv)
