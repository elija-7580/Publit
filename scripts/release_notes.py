#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Release notes from ios/Sources/Shared/ReleaseNotes.json (#138).

  python3 scripts/release_notes.py            # writes docs/RELEASE_NOTES.md (all releases, DE + EN)
  python3 scripts/release_notes.py --store en # prints the App Store / Play "What's new" text of the newest release
  python3 scripts/release_notes.py --check    # fails when the file is invalid or a language is missing
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILE = ROOT / "ios/Sources/Shared/ReleaseNotes.json"
OUT = ROOT / "docs/RELEASE_NOTES.md"
LANGUAGES = ["en", "de", "cs", "el", "es", "fr", "hu", "it", "nl", "pl", "pt-PT", "ro", "sv", "tr", "uk"]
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
                missing = [l for l in LANGUAGES if not item[key].get(l)]
                if missing:
                    problems.append(f"build {e['build']} {key} '{item[key].get('en')}': missing {', '.join(missing)}")
        notes = e.get("notes")
        if notes and len(notes.get("en", [])) != len(notes.get("de", [])):
            problems.append(f"build {e['build']}: English and German notes differ in length")
    return problems


def store_text(entries, language):
    """All notes of the newest release's version, oldest build first (the store shows the whole
    version, not only its last build), cut at a whole line to fit the store field."""
    newest = next(e for e in entries if e.get("notes"))
    version = newest.get("version")
    same = [e for e in entries if e.get("notes") and version and e.get("version") == version] or [newest]
    lines = [f"• {line}" for e in sorted(same, key=lambda e: e["build"]) for line in e["notes"][language]]
    text = ""
    for line in lines:
        candidate = f"{text}\n{line}" if text else line
        if len(candidate) > STORE_LIMIT:
            break
        text = candidate
    return text


def markdown(entries):
    out = ["# Release notes", "", "Generated from `ios/Sources/Shared/ReleaseNotes.json` by `scripts/release_notes.py`. Do not edit by hand.", ""]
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
