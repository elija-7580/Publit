# Publit design language: Ink & Dot

Flat, matte and platform-neutral. One language for iOS, Android and the web. Values live in
`tokens.json`, a clickable preview (sample data) in `prototype.html`. This document is the
reference for every screen; the code names below are the iOS implementation
(`Sources/Views/Components/Design.swift`, `Sources/Util/Palette.swift`).

---

## 1. Principles
1. **Flat content.** Opaque cards on a light warm grey ground (dark: near black), large continuous radius (22), hairlines instead of shadows, no blur.
2. **Matte floating layer.** What floats (live bar, map chips, map controls, capsules) is an opaque white surface with a hairline. Over a map it gets the one soft shadow of the design (`mapShadow`); nowhere else.
3. **Ink, not colour.** The interface is black / white / grey. The primary action is ink (black; white in dark mode). Selected chips and segments are ink or a raised white key.
4. **Colour means something.** Line colours (badges, route tracks) are the main colour on screen. Green / orange / red only for on time / late / cancelled: a change that *may* not work is orange, red only once it is missed or cancelled. Notes in a row are plain text with the tint only in a small round plate behind the symbol (`RouteNoteLine`), never a tinted banner per row. Blue only for the way still ahead on a map (`routeAhead`).
5. **The dot is the signature.** The yellow dot of the logo (#FFC531) appears only where it means "you" or "live": your position, the trip in progress, the current tab. Never as a fill or a background. One dot detail per screen.
6. **The stroke comes from the logo.** Route lines and progress bars use the thick round-capped stroke; stops are rings; walks are rows of dots.
7. **Numbers first.** Minutes and times are large, bold and tabular; units small and grey (`DurationFigure`).
8. **Soft, not bevelled.** Inputs and secondary controls are flat soft wells (`inkFill`) with generous continuous corners (14–16) or capsules; no inner shadows, gradients or 3D keys.
9. **One family, few sizes.** SF Pro only (tabular digits via `.monospacedDigit()`, never SF Mono). At most four sizes and two weights per row.
10. **Say it once.** A fact appears once per screen: the overview says what, the steps say where. No list that repeats the list below it.

## 2. Foundations

### Colour (tokens → Swift)
| Role | Light | Dark | Swift |
|---|---|---|---|
| Ground (screen) | #F4F4F2 | #0B0B0C | `Color.ground` |
| Surface (cards, floating) | #FFFFFF | #19191B | `Color.surface` |
| Fill (wells, chips) | #EBEBE7 | #2A2A2D | `Color.inkFill` |
| Ink (text, primary action) | #111111 | #F4F4F2 | `Color.ink` |
| On ink | #FFFFFF | #111111 | `Color.onInk` |
| Hairline | ink 9 % | ink 9 % | `matteSurface` stroke |
| Live / on time | #1B7A33 | #30D158 | `Color.live` |
| Delay | #B25000 | #FF9F0A | `Color.delay` |
| Cancelled / danger | #D70015 | #FF453A | `Color.danger` |
| Way ahead (map) | #0A7CFF | #409CFF | `Color.routeAhead` |
| Way behind (map) | #A9CDFA | #5B7FA8 | `Color.routeTraveled` |
| Dot | #FFC531 | #FFC531 | `Color.signature` |

All text colours reach 4.5 : 1 on surface and ground in both modes (tested in `Palette` tests).
Secondary text is the system `.secondary`; tertiary only for chevrons and hints.

### Type
| Use | Style |
|---|---|
| Times in a route row, leave card | `headline` / `title2` bold, tabular |
| Durations | `DurationFigure` (number bold, unit caption) |
| Stop and place names | `subheadline` semibold |
| Secondary lines (platform, clock time, "from …") | `footnote`, secondary — never smaller in a row |
| Section headers | system list header |
| Minute labels on timelines | `caption2` semibold, tabular (the only place for `caption2`) |

### Spacing and shape
- 8-pt rhythm: 4 · 8 · 12 · 16 · 20 · 24 · 32. Rows: 12 between lines of one block, 16 card padding.
- Radii: cards 22, controls and wells 14–16, badges 8, chips and capsules full.
- Touch targets ≥ 44 pt (map controls 44 × 44, chips 34 high inside a 44 row).

### Elevation
- Content: flat. A `List` section is one card (`.inkList()`, `.inkCard()`).
- Raised key (`raisedKey`): the selected segment, one 6-pt shadow at 8 %.
- Floating over a map (`mapShadow`): 5-pt shadow at 16 %. Only chips, map controls, capsules and hints on maps or above a scrolling list.

## 3. Components

### Buttons
| Kind | Style | Use |
|---|---|---|
| Primary | `.buttonStyle(.ink)` | one per screen part: Start trip, Switch to this connection |
| Secondary | `.buttonStyle(.soft)` | next to a primary or alone: Other connections, Now, Open in Maps |
| Chip | `.buttonStyle(.chip)` | small controls above a list: sort, map |
| Map control | `.buttonStyle(.mapControl)` | round white 44-pt controls on maps: layers, my location |
| Round key | ink circle 34–40 pt with an `onInk` symbol | search next to the destination, swap |
| Text link | `Link` / plain button, semibold | "Fares and tickets: ACTV" |

No system `.bordered`, `.borderedProminent`, `.blue` or materials. Destructive actions use `role: .destructive` (system red).

### Chips and segments
- Mode chips (`ModeFilterBar`): in lists a fill capsule, selected ink. **On a map: white chips** (surface + hairline + map shadow), selected ink; one fixed row of symbols, no scrolling.
- Segments (`BevelSegmented`): a fill well with a raised white key for the selection. `large: true` for main controls (Plan: Depart / Arrive, 40 pt).

### Cards, rows and notices
- Route row (`ItineraryRow`): times + duration on one line; timeline bar (rides in line colour with the line name, walks as dots, waiting dashed; minutes under rides and under walks of 3 min or more); boarding line; changes; notices. The recommended route is marked by its "Recommended" line (sparkles), not by a different position and not by a coloured bar at its edge (removed 11 Dec 2026, feedback).
- Notices: `Notice` (coloured symbol, ink text; only critical is tinted; no coloured edge or stripe at the side of any card, feedback 11 Dec 2026) and `InlineNotice` for one line in a row (footnote, like every secondary line).
- Leave card (`LeaveHero`): the one number that decides, each time once.
- Region line (`RegionTicketRow`): "Venice · ACTV", a ticket symbol, one sentence on where to buy, a link to fares.

### Rows: what you look for first (Nov 2026)
Every list row answers its question in the first line; the second line is one grey `footnote` line with the rest.
- **Departure row** (`DepartureRow`): line 1 = line badge + destination (body semibold, one line, "…" at the end; no "Towards"), the minutes on the right (title2 bold; orange when late; "now"; clock time from 60 min). Line 2 = "Pl. 51 · 11:24 · +2 min". Live or timetable is a small symbol in front of the minutes (green radio waves / grey calendar), never the word on every row. Notes (alerts, replacement bus) only when there is one.
- **Route row** (`ItineraryRow`): times + duration; timeline; "Leave in 6 min · 1 change · U6 → Garching" (leave time in ink, within the hour); boarding line ("Board at …" unless the walk is 2 min or more).
- **Saved trip** (`SavedTripRow`): destination and "Leave in 6 min" (else the date); times + line badges; "from …".
- **Live trip**: the stage card says "Now" on the current stage only; no "3/8" counters (the timeline shows the stages).
- Row ends: › opens a page (settings, options, plan in sections); → means "routes there" (Home, Work, an appointment). Nothing else at the end of a row.
- No chevrons on rows that are links as a whole (`linkIndicatorHidden()`, iOS 26+). Action tiles: three in one row, four as two by two; the route screen uses the action bar instead.
- At a stop (`Reach.atStopMeters`, 50 m) the distance reads "Here" and nothing says "1 min".

### Floating capsules
`floatingCapsule()`: white capsule, hairline, map shadow, subheadline semibold ink label with a symbol.
Used for "Back to now" / "Trip overview" on the live map and "Recommended: 08:12 – 09:30" above the
route list. A floating capsule never covers the thing it points to: it hides once that is in view.

### Sheets
- Medium + large detents for map selections; background interaction up to medium.
- Every sheet closes three ways: swipe down, a ✕ (`xmark`, top trailing) or Done, and — on maps — a tap on empty map. The live trip sheet is the exception: no swipe-to-close (too easy to lose the trip), only its close button.

### One building block per job (Dec 2026)
A screen never draws its own version of something below: it uses the shared piece, so one change reaches
every screen (feedback 2026-12-06: "the map flows in on Nearby but is a window again on a stop"). A new need
gets a new shared piece here first, then the screens use it. Android names in brackets (`ui/SharedComponents.kt`,
`ui/Components.kt`).

| Job | iOS | Android |
|---|---|---|
| Map at the top of a screen (edge to edge, fades into the cards, expand key, full map) | `MapHeroSpace` + `inkList(hero:)` | `MapHero` + `FullMap` |
| Hide that map and bring it back (one choice for every screen, #510; hidden = not built, a "Show map" chip in its place) | built into `MapHeroSpace` + `inkList(hero:)` (`MapAtTop`) | built into `MapHero` (`MapAtTop`, `rememberMapAtTop`, `ShowMapKey`) |
| Map of a stop (stop or platforms, you) | `StopMap` | `PublitMap` in `MapHero` |
| Map look from Settings | `publitMapStyle()` | `PublitMap(base:)` |
| Disruptions on a route, ride or line map (red dashed closed stretch, warning sign at a stop) | `DisruptionMarks` (`DisruptionMap`) | `DisruptionMarks` (`DisruptionMap`) |
| Stops of a ride on a line (time, rail, rings, yellow dot) | `DiagramRow` (`action:` makes the whole row the button) | `DiagramRow` |
| Steps of a route in one card (time left, one stroke: ride in line colour, on foot dotted; change and exit as rows on the stroke) | `TimelineLegRow` + `TimelineEndRow` | `StepRow` (`RouteSteps.kt`) |
| A line with a symbol in a card ("Not right?", "Reminder set", ride summary, ride actions) | `.labelStyle(.cardRow)` / `.cardRowInfo` (`CardRowLabelStyle`) | — |
| A list section as a card | `inkCard()` / `List` + `inkList()` | `InkCard` |
| Departure row | `DepartureRow` | `DepartureRow` |
| Line badge | `LineBadge` | `LineBadge` (`compact` in route steps) |
| Round symbol plate in a widget (also tinted / clear Home Screen) | `WidgetIconPlate` | — |
| Primary / secondary button | `.buttonStyle(.ink)` / `.soft` | `InkButton` / `SoftButton` (with a text, or with own content for a spinner or two texts; never Material's `Button` or `OutlinedButton` in a screen) |
| Chip, chosen chip | `.buttonStyle(.chip)` / `.chip(selected:)` | `InkChip` (fill capsule, ink when chosen, white on maps); `ModeChips` for modes (iOS `ModeFilterBar`; on Nearby also "Next departure first" and "Next 30/60 min"), `TextChips` for a row of text choices (platforms) |
| Rows that move within a card | `List` with identified `ForEach` | `MovingRows` and `FavoriteRows` for drag handles |
| Opening a route | `expandSource` / `expands` | `RouteTransition` in Plan and Go now |
| Segment (2–4 choices) | `BevelSegmented` | `BevelSegmented` (never Material's segmented buttons) |
| Switch in a setting (live green when on, grey knob in a soft well when off) | `InkSwitchStyle` (app-wide) | `InkSwitch` (`SwitchRow` uses it) |
| Time column of a timeline (route steps, trip line, a ride's stops) | `TimelineTime.width` | `TimelineTime.width` |
| Section header above a card | system list header | sentence case, 13 sp semibold, grey (never uppercased) |
| Round control on a map | `.buttonStyle(.mapControl)` | `MapRoundKey` |
| Empty, error and "not found" states | `EmptyState` (never `ContentUnavailableView`) | `EmptyState` |
| A place held for something that is not there yet ("Coming soon") | `SoonBanner` | `SoonBanner` |
| Loading a page or a list | `LogoLoader` (a small `ProgressView` only inside a button or row) | `LogoLoader` |
| Warning in a card / in a row | `Notice` / `InlineNotice` | — |
| The one number of a phase (minutes, minutes to spare), unit small underneath — Ink & Dot 2.0 | `PhaseFigure` | — |
| A problem with its next step (symbol + words, text key “See alternatives”, 44 pt) — Ink & Dot 2.0 | `PhaseWarning` | — |
| Colour of a change or departure (on time / at risk / broken, from existing numbers) | `PhaseTone` (`Models/TripPhase.swift`) | — |
| The one note under a route in a result list (tight change, longer wait) | `RouteNoteLine` | wait line in `PlanScreen` route card |
| A bar pinned to the bottom of a screen (kept above the live trip bar) | `.clearOfLiveBar()` | — (Scaffold `bottomBar` pads the content) |
| Fade above a bar pinned to the bottom (content fades into the ground, nothing shows below the live bar) | `BottomBarFade` | — |
| A notice from Publit to everyone (publit.eu/hinweise: symbol plate, title, text, link capsule, close key; closed once, gone) | `PublitNoticeCard` | `PublitNoticeCard` |
| Data gaps (a card like the others: surface, no tint, no frame; the warning colour only in the symbol) | `CoverageBanner` | `CoverageBanner` |
| Offline / old times (saved copy, or times from a downloaded timetable) | `OfflineNote`; under a search that failed without a network `OfflineTimetablesHint` | `OfflineNote`, `OfflineTimetablesHint` |
| Offer the offline timetable of the country you are in (on Plan before a search; a card like `PublitNoticeCard`, progress and "done" in the same card) | `OfflineCardSection` (`OfflineCard`) | `OfflineCard` |
| Alerts of a stop, line or ride (most important two, the rest behind "Show all alerts (n)") | `ServiceAlertsView` | `AlertsCard` |
| Crowding under a ride (any source: NS, Swiss trains, Entur live) | `CrowdingRow` | `CrowdingLine` |
| Close or remove key (x on a soft round well, or only the x in the corner of a card or bar; 44-pt touch area, press feel) | `CloseKey` (`.round` / `.bare`) | — |
| Save / favourite key that confirms (symbol swap, one swell, a tap) | `.confirmPulse(isOn)` | `ConfirmIcon` |
| Press feel of any key (shrink + spring while held) | built into the button styles; `.buttonStyle(.pressable)` / `.pressFeel(_:)` | built into the keys; `Modifier.pressFeel(source)` + `pressClick(source)` |
| A row that opens a page growing out of it | `.expandSource(id:in:)` + `.expands(from:in:)` | — (normal push for now) |
| Charts of numbers (bars over time, on-time ring, share bar, weekday × time heat map): ink for amounts, green / orange / red only for on time / late | Swift Charts as in `TravelStatsSections`; `TravelHeatGrid`, `ModeShareBar`, `PunctualityRing` | Canvas pieces in `TravelStatsCard`: `TravelHeatGrid`, `ModeShareBar`, `PunctualityRing` |
| Drawing of a paper ticket (main part, perforation, stub with a code) at the top of "Add ticket" | `TicketArt` (`TicketStubShape`) | `TicketArt` |
| Sharing a route (short publit.eu/r/… link with preview, long link as fallback; text, then link, subject for mail) | `ShortLinks.route` + `ShareSheet.present` | `ShortLinks.route` + `Intent.createChooser` |
| A story (full screen, one dash per page, yellow dot + title, close; back / middle key / ink next; swipe, nothing moves by itself; chip and big headline per page): "What's new", "Your year in review" | `StoryHeader` + `StoryFooter`, `StoryChip`, `StoryStat` | `StoryHeader` + `StoryKeys`, `StoryChip`, `StoryStat` |

## 4. Screens

### Map (station map)
- Top: white mode chips floating below the search bar; hints ("Zoom in to see stations") as white capsules under them.
- Bottom trailing, one column: **compass** (MapKit's `MKCompassButton`, only while the map is turned), **layers**, then **my location**, all inside the safe area. Never the system compass in the top corner (under the search bar, cut off by rounded screen corners, #335). Nothing in the nav bar except Done (trailing, system).
- Look like Apple Maps' transit view (rules in `LiveMap`): muted base map, points of interest off by default. Zoomed out thin lines without edges (trains and metros 2.25 pt, trams 1.25 grey, buses 1), trains without a colour of their own in one rail blue (night shade on dark maps), small equal station dots (blue where trains stop), only the big stations named and one name bigger; vehicles as 8/6 pt dots. Close in 4/3/2.5 pt lines on a 1 pt edge, line badges never touching (a crowded one becomes a dot). Station symbols lifted on dark maps so they read at night.
- Loading: the logo mark in a white circle in the middle, not blocking taps.
- Selections open a sheet; the picked place's marker goes when the sheet closes.

### Plan
- One card for the journey: From, the stops in between ("Via …", at most two) and To as rows on **one** stroke (`JourneyRail`: open ring, small rings, dot), drawn behind each row so it is exactly as tall as the row and runs on through the hairlines. Swap key on the right. Under the places: the "+ Add stop" chip and, on the right, "Plan in sections" ("Plan each part separately" once there are stops). A stop's stay is a small fill capsule (hourglass + "15 min") with a menu, removing is a small round x.
- Depart / Arrive / Last as a segment, the date and time below it, a soft "Now" button at the end of that row.
- Options are **one** horizontally scrolling row of chips (`PlanOptionsRow`): "Route options", "Anywhere nearby", a short divider, the one-tap filters. A set option is an ink chip showing its value. No tiles, no second filter row above the results. Then the wide ink "Search routes" key.
- Results: network header ("Venice · ACTV"), route rows (a route through stops in between says "◉ Via …" in a footnote), "Later connections", footer with "Updated …". The floating "Recommended" capsule is a bottom safe-area inset (never over a row or the tab bar) and only appears once another route is on screen; over the form it is hidden.
- "Other ways" (walk, bike, car) only when realistic; each opens in the chosen maps app.
- Plan in sections: the journey at a glance on top (times, duration, the lines on one strip, changes, time at stops), then the time, then the itinerary on the same stroke: each place with its times there, each section with four mode chips (ink when chosen) and its way in a soft well. Empty and waiting states are footnotes in the place of the way ("Waiting for the section before."). "Show route" is an ink button in a bottom inset on the ground colour, no material.

### Route detail (layout A, Nov 2026)
1. Overview: map preview, live status, leave card, line chain (more than four rides: lines only, no walks), time-zone and driving notes.
2. Warnings, smart changes.
3. Steps: a timeline; each ride shows where to get on and off and opens for its stops, live source, notes and the get-off alarm.
4. Tickets: one network line per network along the way ("Venice · ACTV"), fares, ticket links; then the "All information without guarantee" footnote.
- Actions are a bar pinned to the bottom (`TripActionBar`): flat surface with a hairline on top; Save, Calendar, Share, Reminder as 46-pt soft square keys (symbol only, labelled for VoiceOver), Start trip as the ink button filling the rest. While the trip runs: Share and a red "End trip" (destructive). At accessibility text sizes the start button shows its symbol only.

### Live trip (layout A, Nov 2026)
- Panel down: the cards always in view: the stage card (what to do now, the minutes; swipe for other stages), on a ride or while waiting for one the **ride at a glance** (`RideGlanceCard`, Dec 2026: the line display above the doors as a card — line and direction, stops left; the stop behind you, where you are or the next stop with the yellow dot, the next ones, the rest counted "+3", the stop to get off ringed in ink with its time), and the next change (`NextChangeCard`: "Change at …", minutes to spare large, platforms, line, how sure, exit). No stage strip.
- Panel up: the shown stage in detail, then "Trip overview" as **one line like ÖBB Scotty** (`TripLineDiagram`, Dec 2026): times in a fixed column on the left, a continuous rail (rides in line colour, travelled part faded, walks as dots), a ringed node for every station where you get on, change or get off with its platform, the ride's stops folded ("5 stops", tap to unfold; the ride under way is unfolded), each change as its own row with the time to spare, the exit under each ride, the flag at the destination. The yellow dot sits where you are. Tapping a row shows that stage.
- Map with the current leg in full detail, the rest thinned; on a ride its stops as rings on the line (the ends larger), in the overview every station of the trip ringed with its name; floating "Back to now / Trip overview" capsule top leading.
- Alternatives compare with the trip ("8 min later than your trip"); primary "Switch to this connection", soft "Other connections".
- The live bar reserves its height at the bottom of every tab (`safeAreaPadding`), so nothing hides behind it.

### Settings (layout A, Nov 2026)
- Start page: search field always visible, the community group, then one group of categories (symbol in a 28-pt soft tile with radius 8, name in ink, current value in secondary). Each category is a short page of its own; the search finds every single setting and opens its page.
- Long explanations stay as section footers on the category pages, never on the start page.

## 5. Motion
- `.snappy(duration: 0.2–0.25)` for toggles, expands and segment changes; capsules move in from the bottom with opacity.
- Respect Reduce Motion: the logo loader is static, countdowns change without animation.
- No self-redrawing timers in rows: shared minute clock (`Ticker`), `Clocked(every:)` only for small parts.

### Motion and interaction rules (Dec 2026)
Small and quiet: motion confirms or explains, never decorates. Every rule below works with Reduce Motion
(then only the change, the tap or a crossfade remain) and uses the shared pieces from §3.
1. **Pulse to confirm.** A key that saves something (trip, stop, line, connection) swaps its symbol, swells once and gives a light tap when it turns on (`confirmPulse` / `ConfirmIcon`). Not when it turns off, not on screen load.
2. **Expand the same element.** A row that opens its own page lets the page grow out of the row and shrink back into it (route rows → route detail, `expandSource` + `expands`). Only for row → page, never for sheets.
3. **Crossfade icons.** A symbol that changes state (filled ↔ outline, play ↔ stop) crossfades, on iOS with the system's blurred replace; it never jumps.
4. **Rubber band past the edge.** Panels and sheets that are dragged past their last stop give a little and spring back (`TripPanel.rubberBand`: a third of the overshoot, at most 40 pt); they never stop dead.
5. **Reveal, don't pop.** New content (more routes, an opened ride) slides or fades in where it belongs; nothing appears out of nowhere over what you were reading.
6. **Stage the focus.** One thing leads per screen part: one ink button, one big number, one yellow dot (§1). Everything else steps back in grey.
7. **Fitts's law.** The main action is big and in thumb reach at the bottom (Search routes, the action bar with Start trip); touch targets ≥ 44 pt; destructive keys never next to the main one without space.
8. **Hick's law.** Few choices at once: one row of chips, at most two alerts before "Show all", options behind "Route options". A new filter replaces or joins an existing row, it does not add one.
9. **Doherty threshold.** Something answers within 0.4 s: a tap changes the key at once (optimistic), a search shows the `LogoLoader` in place of the list, old results stay until new ones arrive. Never a frozen key or a blank screen.
10. **Keys give way.** Every key (ink, soft, chip, map control, the Earlier/Later capsule, cards that open) shrinks a little with a quick spring while held and springs back on release, so a tap is seen (iOS `PressFeel`: built into `.ink`/`.soft`/`.chip`/`.mapControl`, `.pressable` for keys with their own look; Android `Modifier.pressFeel` + `pressClick`, built into `InkButton`/`SoftButton`/`InkChip`/`MapRoundKey`). Wide keys 0.97, capsules 0.94–0.96, round map keys 0.92, whole rows and wide cards 0.985 (`.pressableRow`); every key dims to 75 %. No `.buttonStyle(.plain)` in screens: use `.pressable` or `.pressableRow`. Loading answers with a light tick when the new content is in. Never a key that only dims.
11. **Keep the selection in view.** On Android one raised key travels between segments in 220 ms. A second tap redirects it. Use logical positions in RTL and preserve the individual accessibility labels.
12. **Follow the same row.** Use the departure identity for a live re-sort and the saved ID for a drag. Preserve the row’s state. The Android handle commits on drop only. Keep the existing menu actions for riders who do not drag.
13. **Undo a removal on Android.** Offer to restore the most recently removed stop or place at the bottom of Saved for eight seconds, extended for accessibility. Reinsert only a missing entry into the current order.

## 6. Writing
- Short, plain, second person: "Leave in 6 min", "Board at Rialto", "Get off at San Marco".
- Say what to do, not what failed: "This connection is already over. Plan again for a new one."
- Times as the clock shows them, durations in minutes, platforms as "Platform 3".
- Data honesty: live only when it is live ("Live · ÖBB"), "Timetable" otherwise; "All information without guarantee" under routes and in Settings → Data.

- Typographic marks in every language: the apostrophe is ’ (not '), quotes are the language's own („…“, “…”, «…»), three dots are … (Dec 2026).
- No text in the code: every sentence goes through the catalog, on Android too (`L10n.t`).

## 7. Accessibility
- Every control has a label; symbols-only controls (map controls, chips) get `accessibilityLabel`.
- Combined rows read as one sentence; decorative strokes are hidden.
- Whatever reacts to a tap is a button (`Button`, on Android `clickable` with a role), never a bare tap gesture: so it has the press feel, and VoiceOver, Switch Control and a keyboard reach it. Cards and map pins included (Dec 2026).
- Touch targets ≥ 44 pt also where the drawn key is smaller (`CloseKey`, platform pins): the touch area reaches past the drawing without moving the layout.
- Dynamic Type up to accessibility sizes: rows switch to stacked layouts by text size, not `ViewThatFits`.
- Contrast ≥ 4.5 : 1 for text, ≥ 3 : 1 for controls, in light and dark.

## 8. Live bar and loading (implementation notes)
- Install `.liveTripBar()` on each tab's NavigationStack. The host measures the bar and pads the tab content with `safeAreaPadding(.bottom, height)`; sheet roots without the bar reset `liveBarInset` to zero.
- Pull the live bar up or tap it to open the trip.
- Loading uses `LogoLoader`, the logo stroke and landing dot.
- `DurationFigure` keeps localized units small and numbers large, bold and tabular.

## 9. Review checklist (before shipping a screen)
- [ ] 8-pt spacing; max two weights and four sizes per row; aligned columns in repeated rows.
- [ ] The first line of a row says what matters most; secondary text is `footnote`, never `caption`/`caption2` (timeline minutes excepted).
- [ ] No word repeated on every row ("Live", "Towards", counters); a symbol or nothing instead.
- [ ] One yellow-dot detail at most; no colour without meaning; no system blue or materials.
- [ ] Primary = ink, secondary = soft, map = white controls with map shadow.
- [ ] Nothing said twice; nothing hidden behind the tab bar or live bar.
- [ ] Every sheet closes by swipe, ✕/Done and (maps) tap on empty map.
- [ ] Light and dark checked; Dynamic Type XL checked; VoiceOver labels on symbol-only controls.

## 10. Ink & Dot 2.0 (experiment, Dec 2026)
A calmer, more functional layer on top of Ink & Dot, tried on the live trip and the change cards first (iOS,
Settings → Travel preferences → Experiments → “Ink & Dot 2.0”, off by default; the sections above stay
the standard). Same tokens: neutral palette, radii, 8-pt spacing. Inspired by Apple HIG and IBM Carbon: hierarchy
by size and order, not by frames.
1. **One dominant fact and one main action per part.** A tile has one large number on the right and at most one
   key (“See alternatives”).
2. **What to do first, details under it.** Title = the action of the phase; one grey footnote line of facts.
3. **Big tabular numbers, small units** (`PhaseFigure`: heavy, `monospacedDigit`, unit `footnote` grey below).
4. **Less nesting.** No chips, capsules or badges for state; no frame inside a card; a line badge only for a line.
5. **Colour has one meaning each.** Green = confirmed on time (live times), orange = late, tight or at risk, red =
   cancelled or missed. Neutral is ink. Line colours only for lines. At most one yellow dot per view (the map’s).
6. **Warnings always with a symbol and plain words** (`PhaseWarning`), never colour alone.
7. **No redundant facts, no explanatory subtitles.**
8. **Native, quiet motion and haptics**: numbers count with `numericText` (none under Reduce Motion); the panel
   rises with the spring of `TripPanel`; the existing warning haptic of the live trip.

Phases of the live trip (`LivePhaseTile`): **Board** line + direction, platform, departure → minutes to departure.
**Ride** “Get off at …”, stops left, arrival → minutes left. **Change** “Go to platform 2”, “Departs in 6 min · 4 min
walk” → minutes to spare (`TransferInfo.spareSeconds`). **Problem** the concrete problem and “See alternatives”.
Existing calculations only (`TransferInfo`, `SmartRouting`, `TripGuide`); no new thresholds or invented live data.
