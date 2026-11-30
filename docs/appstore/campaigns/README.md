<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich -->
# App Store campaigns: In-App Events and Custom Product Pages

Two free App Store levers that few apps use: **In-App Events** (event cards in search, on the product
page and in Today/Games tabs; they also rank for their own text) and **Custom Product Pages** (own
screenshots and promotional text per audience, each with its own link).

| File | What |
| --- | --- |
| `events.json` | 8 events Dec 2026 – Feb 2027, texts DE/EN, dates (UTC), badge, screenshot, background, deep link (required by App Review; `publit://open` just opens the app) |
| `pages.json` | 5 Custom Product Pages, promotional text DE/EN, 5–6 iPhone slides with captions each |
| `art/events/` | `<id>-<lang>-card.png` 1920×1080 and `<id>-<lang>-details.png` 1080×1920 (no text, the App Store overlays it) |
| `art/pages/<id>/iphone/<lang>/` | 1320×2868 screenshots inside Apple's iPhone 18 Pro Max bezel |
| `upload-report.txt` | What the last draft run created in App Store Connect |

Build: workflow **App Store campaigns** (`.github/workflows/appstore-campaigns.yml`), by hand or with
`[campaigns]` in a commit message on main; `drafts` (or `[drafts]`) also creates everything as **drafts**
in App Store Connect (`tools/appstore/campaign_upload.py`). Only events Elija approved by name are submitted,
with the input `submit_events` (`tools/appstore/campaign_submit.py`); everything else stays a draft:
check each draft in App Store Connect and press "Submit for Review" yourself.

## Event calendar (one new event about every week)

| Submit by | Shown from | Event | Badge | Territories |
| --- | --- | --- | --- | --- |
| 1 Dec | 2 Dec | Publit 1.2: A calmer map (2–16 Dec) | Major update | Europe |
| 1 Dec | 3 Dec | Christmas markets by transit (5–24 Dec) | Special event | Europe |
| 5 Dec | 8 Dec | Timetable change on 13 Dec (13–20 Dec) | New season | Europe |
| 8 Dec | 10 Dec | Home for the holidays by train (17 Dec – 6 Jan) | Special event | Europe |
| 20 Dec | 24 Dec | New Year's Eve: get home safe (31 Dec 16:00 – 1 Jan 09:00) | Live event | Europe |
| 22 Dec | 27 Dec | Ski trip by train (2 Jan – 1 Feb) | Special event | Europe |
| 1 Jan | 4 Jan | Back to the daily commute (7–24 Jan) | Special event | Europe |
| 20 Jan | 25 Jan | Semester break across Europe (1–28 Feb) | Special event | Europe |

Rules that matter: an event can be shown at most 14 days before it starts and last at most 31 days;
at most 10 approved events at a time, 5 on the product page. Review takes about a day, so submit a
few days ahead. Apple rejects events that are only ads for a feature: each one names a real date or
season and what the app does for it. Next ideas after February: Easter trains, Eurovision 2027,
UEFA/concert weekends per city, summer Interrail (from June).

## Custom Product Pages and where to link them

| Page | Audience | Link it from |
| --- | --- | --- |
| Pendeln / Commuters | daily trips in Vienna, Munich … | city Reddit posts, local LinkedIn, `publit.eu` city landing pages |
| Europa reisen / Interrail | Interrail, backpacking, city trips | r/Interrail, travel posts, `/routenplaner/` |
| Fernzug / Long-distance train | train instead of plane/car | r/europe, night-train and rail posts |
| Barrierefrei / Accessible | wheelchair, pram, VoiceOver, large text | accessibility groups, press |
| Privat & Open Source / Private | privacy, open source, Fediverse | GitHub README, Mastodon, F-Droid/privacy press |

After approval each page has a link `https://apps.apple.com/app/id<APP_ID>?ppid=<page id>`
(App Store Connect → the page → "Copy Link"); its downloads show up separately in App Analytics,
so after 4–6 weeks you can see which audience converts best and make more pages for it.

## Known issue in the current default screenshots

The German raw plan screenshot (`raw/iphone/de/as-02-plan.png`, also on the live German product page as
slide 2) shows "Serverfehler (HTTP 429)", and the German live screenshot shows "Live-Status nicht verfügbar".
The campaign images avoid both shots where possible; a fresh screenshot run fixes the default page.
