#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Release notes from Sources/Shared/ReleaseNotes.json (#138).

  python3 scripts/release_notes.py            # writes docs/RELEASE_NOTES.md (all releases, DE + EN)
  python3 scripts/release_notes.py --store en # prints the App Store / Play "What's new" text of the newest release
                                              # (its "store" text when it has one, else highlights + notes)
  python3 scripts/release_notes.py --check    # fails when the file is invalid or a language is missing
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILE = ROOT / "Sources/Shared/ReleaseNotes.json"
OUT = ROOT / "docs/RELEASE_NOTES.md"
LANGUAGES = ["en", "de", "cs", "el", "es", "fr", "hu", "it", "nl", "pl", "pt-PT", "ro", "sv", "tr", "uk", "hr", "sl", "bg",
             "zh-Hans", "zh-Hant", "ja", "ko", "ar", "th"]
# App languages added later: required from this build on (older entries fall back to English in the app).
LANGUAGES_SINCE = {"hr": 165, "sl": 165, "bg": 165, "zh-Hans": 182, "zh-Hant": 182, "ja": 182, "ko": 182, "ar": 182, "th": 182}
STORE_LIMIT = 4000  # App Store "What's New" field


def load():
    return json.loads(FILE.read_text(encoding="utf-8"))["entries"]


def check(entries):
    problems = []
    builds = [e["build"] for e in entries]
    if builds != sorted(builds, reverse=True) or len(set(builds)) != len(builds):
        problems.append("entries must be newest first and unique")
    for e in entries:
        if len(e["items"]) > 3:
            problems.append(f"build {e['build']}: more than three items")
        for item in e["items"]:
            for key in ("title", "text"):
                missing = [l for l in LANGUAGES if not item[key].get(l) and e["build"] >= LANGUAGES_SINCE.get(l, 0)]
                if missing:
                    problems.append(f"build {e['build']} {key} '{item[key].get('en')}': missing {', '.join(missing)}")
        notes = e.get("notes")
        if notes and len(notes.get("en", [])) != len(notes.get("de", [])):
            problems.append(f"build {e['build']}: English and German notes differ in length")
        store = e.get("store")
        if store is not None:
            if not notes:
                problems.append(f"build {e['build']}: a store text belongs to a release entry with notes")
            for language in ("en", "de"):
                if not (store.get(language) or "").strip():
                    problems.append(f"build {e['build']}: store text '{language}' missing")
            for language, text in store.items():
                if len(text) > STORE_LIMIT:
                    problems.append(f"build {e['build']}: store text '{language}' longer than {STORE_LIMIT} characters")
    return problems


def store_text(entries, language):
    """The App Store / Play "What's new" text of the newest release's version, cut at a whole line to
    fit the store field. First the highlights (the What's-new items of every build of the version,
    newest first, as "Title: text"), then all notes, newest build first. Until 1.3 the notes came
    oldest first, so a long version lost its biggest changes at the 4000-character cut."""
    newest = next(e for e in entries if e.get("notes"))
    # A release can carry its own written store text (Elijá 27.12.2026: the store page of a release reads as one
    # story, not as every build's list); English stands in for a language without one.
    store = newest.get("store")
    if store:
        return (store.get(language) or store["en"]).strip()
    version = newest.get("version")
    same = [e for e in entries if e.get("notes") and version and e.get("version") == version] or [newest]
    same = sorted(same, key=lambda e: e["build"], reverse=True)
    pick = lambda d: d.get(language) or d.get("en", "")
    highlights = [f"• {pick(i['title'])}: {pick(i['text'])}"
                  for e in entries if e.get("version") == version or e in same for i in e.get("items", [])]
    notes = [f"• {line}" for e in same for line in e["notes"][language]]
    lines = highlights + ([""] if highlights and notes else []) + notes
    text = ""
    for line in lines:
        candidate = f"{text}\n{line}" if text else line
        if len(candidate) > STORE_LIMIT:
            break
        text = candidate
    return text.rstrip()


def markdown(entries):
    out = ["# Release notes", "", "Generated from `Sources/Shared/ReleaseNotes.json` by `scripts/release_notes.py`. Do not edit by hand.", ""]
    for e in entries:
        if not e.get("notes"):
            continue
        head = f"Publit {e.get('version', '')} (build {e['build']})".replace("  ", " ")
        out += [f"## {head}" + (f" – {e['date']}" if e.get("date") else ""), ""]
        for language, title in (("de", "Deutsch"), ("en", "English")):
            out += [f"### {title}", ""]
            out += [f"- {line}" for line in e["notes"][language]]
            out.append("")
    return "\n".join(out)


def main(args):
    entries = load()
    if "--check" in args:
        problems = check(entries)
        for p in problems:
            print("✗", p)
        print("ReleaseNotes.json ok" if not problems else f"{len(problems)} problem(s)")
        return 1 if problems else 0
    if "--store" in args:
        print(store_text(entries, args[args.index("--store") + 1]))
        return 0
    OUT.write_text(markdown(entries) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
