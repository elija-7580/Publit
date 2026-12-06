#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Two-way sync between GitHub issues and the Notion database "GitHub Issues" (Publit HQ → Development).

Runs in .github/workflows/notion-issues-sync.yml every 10 minutes and on issue events here.

What syncs:
  - GitHub → Notion: every issue (no pull requests) of the public repos in ISSUES_SYNC_REPOS gets one
    row: title, status, labels, link, author, created/updated, and the issue text as page content
    when the row is created.
  - Notion → GitHub: title, status (Offen/Geschlossen) and labels changed in Notion are written to
    the issue. A new row with a Repo and a title but no number becomes a new issue (its page text is
    the issue text); the row then gets the number and link.
  - Both sides changed: per field, a three-way merge against the last synced state (column "Sync").
    Labels merge as sets (added on either side stay, removed on either side go). For title and
    status GitHub wins.

Private repositories are never synced (Publit-core stays closed source): the script checks each
repo's visibility and refuses private ones, whatever ISSUES_SYNC_REPOS says.

Env:
  NOTION_TOKEN        Notion internal integration secret (the database must be shared with it).
  NOTION_ISSUES_DB    database id (default: the "GitHub Issues" database).
  ISSUES_SYNC_TOKEN   optional token with issues: write on all repos, so the other repos can be
                      written too. If GitHub rejects it (401), the run falls back to GITHUB_TOKEN.
  GITHUB_TOKEN        the workflow's own token (issues: write here; other public repos read-only).
  ISSUES_SYNC_REPOS   comma-separated owner/name list.

Run: NOTION_TOKEN=… GITHUB_TOKEN=… python3 tools/issues_sync/notion_issues_sync.py [--dry-run]
"""
import json, os, sys, time, urllib.error, urllib.parse, urllib.request

NOTION_API = "https://api.notion.com/v1"
NOTION_VERSION = "2022-06-28"
GITHUB_API = "https://api.github.com"
DB = os.environ.get("NOTION_ISSUES_DB") or "42c618c1167e81e68dd2d980ca18dd8d"
REPOS = [r.strip() for r in (os.environ.get("ISSUES_SYNC_REPOS")
         or "elija-7580/Publit,elija-7580/Publit-Android,elija-7580/publit-site").split(",") if r.strip()]
NOTION_TOKEN = os.environ.get("NOTION_TOKEN", "")
GH_TOKEN = os.environ.get("ISSUES_SYNC_TOKEN") or os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or ""
GH_FALLBACK = os.environ.get("GITHUB_TOKEN") or ""   # the workflow's own token, if the sync token is rejected
DRY = "--dry-run" in sys.argv
STATE = {"open": "Offen", "closed": "Geschlossen"}
STATE_BACK = {v: k for k, v in STATE.items()}
FOOTER = "\n\n_Angelegt aus der Notion-Übersicht „GitHub Issues“._"
TEXT_MAX = 1900          # Notion: at most 2000 characters per rich-text item
BODY_BLOCKS = 20         # at most this many paragraphs of issue text on a new page


# ---------- pure logic (tested offline) ----------

def label_name(name):
    """Notion select options cannot contain commas."""
    return name.replace(",", ";")


def merge(base, gh, nt):
    """Three-way merge of {title, state, labels}. Returns (result, push_to_github: dict of fields)."""
    if base is None:                       # first sight: GitHub is the truth
        return dict(gh), {}
    out, push = {}, {}
    for f in ("title", "state"):
        if nt[f] != base[f] and gh[f] == base[f] and nt[f]:
            out[f] = nt[f]
            push[f] = nt[f]
        else:
            out[f] = gh[f]
    b, g, n = set(base["labels"]), set(gh["labels"]), set(nt["labels"])
    labels = sorted(((b | g | n) - (b - g) - (b - n)))
    out["labels"] = labels
    if set(labels) != g:
        push["labels"] = labels
    return out, push


def gh_state(issue):
    return {"title": issue["title"], "state": issue["state"], "labels": sorted(label_name(l["name"]) for l in issue["labels"])}


def chunks(text, size=TEXT_MAX):
    return [text[i:i + size] for i in range(0, len(text), size)] or [""]


def rich(text):
    return [{"type": "text", "text": {"content": c}} for c in chunks(text)][:100]


def body_blocks(text):
    paras = [p for p in (text or "").replace("\r\n", "\n").split("\n\n") if p.strip()]
    blocks = []
    for p in paras:
        for c in chunks(p):
            blocks.append({"object": "block", "type": "paragraph", "paragraph": {"rich_text": rich(c)}})
    if len(blocks) > BODY_BLOCKS:
        blocks = blocks[:BODY_BLOCKS] + [{"object": "block", "type": "paragraph",
                                          "paragraph": {"rich_text": rich("… (gekürzt, ganzer Text auf GitHub)")}}]
    return blocks


def plain(prop):
    if not prop:
        return ""
    t = prop.get("type")
    if t in ("title", "rich_text"):
        return "".join(x.get("plain_text", "") for x in prop[t])
    if t == "select":
        return (prop["select"] or {}).get("name", "")
    if t == "number":
        return prop["number"]
    if t == "url":
        return prop["url"] or ""
    if t == "multi_select":
        return sorted(x["name"] for x in prop["multi_select"])
    return ""


def notion_state(page):
    p = page["properties"]
    return {"title": plain(p.get("Titel")).strip(), "state": STATE_BACK.get(plain(p.get("Status")), "open"),
            "labels": plain(p.get("Labels")) or []}


def short(repo):
    return repo.split("/", 1)[1]


def page_props(repo, issue, merged):
    return {
        "Titel": {"title": rich(merged["title"])},
        "Status": {"select": {"name": STATE[merged["state"]]}},
        "Repo": {"select": {"name": short(repo)}},
        "Nummer": {"number": issue["number"]},
        "Labels": {"multi_select": [{"name": l} for l in merged["labels"]]},
        "GitHub": {"url": issue["html_url"]},
        "Autor": {"rich_text": rich((issue.get("user") or {}).get("login", ""))},
        "Erstellt": {"date": {"start": issue["created_at"]}},
        "Aktualisiert": {"date": {"start": issue["updated_at"]}},
        "Sync": {"rich_text": rich(json.dumps(merged, ensure_ascii=False, sort_keys=True))},
    }


def props_differ(page, want):
    """Only write to Notion when something visible changed (keeps runs cheap and quiet)."""
    p = page["properties"]
    for k, v in want.items():
        cur = p.get(k)
        if k in ("Erstellt", "Aktualisiert"):
            if ((cur or {}).get("date") or {}).get("start", "")[:16] != v["date"]["start"][:16]:
                return True
            continue
        if k == "Labels":
            if plain(cur) != sorted(x["name"] for x in v["multi_select"]):
                return True
            continue
        if k == "Status" or k == "Repo":
            if plain(cur) != v["select"]["name"]:
                return True
            continue
        if k == "Nummer":
            if plain(cur) != v["number"]:
                return True
            continue
        if k == "GitHub":
            if plain(cur) != v["url"]:
                return True
            continue
        if plain(cur) != "".join(x["text"]["content"] for x in next(iter(v.values()))):
            return True
    return False


# ---------- HTTP ----------

def http(method, url, data=None, headers=None, tries=5):
    body = json.dumps(data).encode() if data is not None else None
    for attempt in range(tries):
        req = urllib.request.Request(url, data=body, headers=dict(headers or {}), method=method)
        if body is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=40) as r:
                raw = r.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504) and attempt < tries - 1:
                time.sleep(float(e.headers.get("Retry-After") or 2 * (attempt + 1)))
                continue
            detail = e.read().decode(errors="replace")[:300]
            raise RuntimeError(f"{method} {url.split('?')[0]} → {e.code}: {detail}") from None


def notion(method, path, data=None):
    time.sleep(0.34)                       # Notion: about 3 requests per second
    return http(method, NOTION_API + path, data, {"Authorization": f"Bearer {NOTION_TOKEN}",
                                                  "Notion-Version": NOTION_VERSION})


def github(method, path, data=None):
    h = {"Accept": "application/vnd.github+json", "User-Agent": "publit-notion-issues-sync",
         "X-GitHub-Api-Version": "2022-11-28"}
    if GH_TOKEN:
        h["Authorization"] = f"Bearer {GH_TOKEN}"
    return http(method, GITHUB_API + path, data, h)


def all_issues(repo):
    out, page = [], 1
    while True:
        batch = github("GET", f"/repos/{repo}/issues?state=all&per_page=100&page={page}")
        out += [i for i in batch if "pull_request" not in i]
        if len(batch) < 100:
            return out
        page += 1


def all_pages():
    out, cursor = [], None
    while True:
        q = {"page_size": 100}
        if cursor:
            q["start_cursor"] = cursor
        r = notion("POST", f"/databases/{DB}/query", q)
        out += r["results"]
        if not r.get("has_more"):
            return out
        cursor = r["next_cursor"]


def page_text(page_id):
    r = notion("GET", f"/blocks/{page_id}/children?page_size=100")
    lines = []
    for b in r.get("results", []):
        t = b.get(b.get("type"), {})
        if isinstance(t, dict) and "rich_text" in t:
            s = "".join(x.get("plain_text", "") for x in t["rich_text"])
            lines.append(("- " + s) if b["type"].endswith("list_item") else s)
    return "\n\n".join(l for l in lines if l.strip())


# ---------- sync ----------

def check_token():
    """A wrong or expired ISSUES_SYNC_TOKEN must not stop the sync: fall back to the workflow token."""
    global GH_TOKEN
    if not GH_TOKEN or GH_TOKEN == GH_FALLBACK:
        return
    try:
        github("GET", "/rate_limit")
    except RuntimeError as e:
        if "→ 401" not in str(e):
            raise
        print("::warning::ISSUES_SYNC_TOKEN was rejected by GitHub (401). Using the workflow's own token: "
              "changes from Notion reach only this repository until the secret is fixed.")
        GH_TOKEN = GH_FALLBACK


def sync():
    if not NOTION_TOKEN:
        print("::notice::NOTION_TOKEN is not set, nothing to sync.")
        return 0
    check_token()
    repos = []
    for r in REPOS:
        meta = github("GET", f"/repos/{r}")
        if meta.get("private"):
            print(f"::warning::{r} is private and is never synced.")
            continue
        repos.append(meta["full_name"])
    by_short = {short(r): r for r in repos}

    pages = all_pages()
    index, fresh = {}, []
    for p in pages:
        num, repo = plain(p["properties"].get("Nummer")), plain(p["properties"].get("Repo"))
        if num in (None, ""):
            fresh.append(p)
        elif repo in by_short:
            index.setdefault((repo, int(num)), p)
    stats = {"created_issues": 0, "created_rows": 0, "updated_rows": 0, "pushed": 0, "errors": 0}

    # Notion → GitHub: new rows become issues
    for p in fresh:
        st, repo = notion_state(p), by_short.get(plain(p["properties"].get("Repo")))
        if not repo or not st["title"] or plain(p["properties"].get("Sync")):
            continue
        body = page_text(p["id"]) + FOOTER
        print(f"new issue in {repo}: {st['title']!r}")
        if DRY:
            continue
        try:
            issue = github("POST", f"/repos/{repo}/issues", {"title": st["title"], "body": body, "labels": st["labels"]})
            if st["state"] == "closed":
                issue = github("PATCH", f"/repos/{repo}/issues/{issue['number']}", {"state": "closed"})
            merged = gh_state(issue)
            notion("PATCH", f"/pages/{p['id']}", {"properties": page_props(repo, issue, merged)})
            index[(short(repo), issue["number"])] = None     # already done
            stats["created_issues"] += 1
        except RuntimeError as e:
            stats["errors"] += 1
            print(f"::warning::could not create the issue for {st['title']!r} in {repo}: {e}")

    # both ways for existing issues
    for repo in repos:
        for issue in all_issues(repo):
            key = (short(repo), issue["number"])
            page = index.get(key, False)
            if page is None:
                continue
            gh = gh_state(issue)
            if page is False:
                print(f"new row: {repo}#{issue['number']}")
                if not DRY:
                    notion("POST", "/pages", {"parent": {"database_id": DB},
                                              "properties": page_props(repo, issue, gh),
                                              "children": body_blocks(issue.get("body"))})
                stats["created_rows"] += 1
                continue
            raw = plain(page["properties"].get("Sync"))
            try:
                base = json.loads(raw) if raw else None
            except ValueError:
                base = None
            merged, push = merge(base, gh, notion_state(page))
            if push:
                print(f"to GitHub {repo}#{issue['number']}: {push}")
                data = dict(push)
                if "state" in data and data["state"] == "closed":
                    data["state_reason"] = "completed"
                if not DRY:
                    try:
                        issue = github("PATCH", f"/repos/{repo}/issues/{issue['number']}", data)
                        merged = gh_state(issue)
                        stats["pushed"] += 1
                    except RuntimeError as e:
                        stats["errors"] += 1
                        print(f"::warning::could not update {repo}#{issue['number']} (token without write access?): {e}")
                        merged = gh
            want = page_props(repo, issue, merged)
            if props_differ(page, want):
                if not DRY:
                    notion("PATCH", f"/pages/{page['id']}", {"properties": want})
                stats["updated_rows"] += 1
    print("summary:", json.dumps(stats))
    return 1 if stats["errors"] and not (stats["created_rows"] or stats["updated_rows"] or stats["pushed"]) else 0


if __name__ == "__main__":
    sys.exit(sync())
