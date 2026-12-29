# Performance changes and verification

## Changes

- Station grouping indexes candidates by normalised name and memoises repeated
  names. It preserves the previous grouping semantics (name + 300 m radius).
- Concurrent live refreshes from an open trip and the foreground activity loop
  share one request. A 3-second result window absorbs staggered timers. Errors
  are not cached; subsequent requests may retry.
- Persisted trip, ticket and history snapshots are encoded and atomically
  written on an ordered utility queue, not in a SwiftUI event handler. Reloads
  flush earlier snapshots; critical ticket imports await completed storage.
- Ticket file loading, decoding and import writes run off the main actor.
  Display thumbnails are capped at 2048 pixels; a 6-item / 48 MiB cache limits
  retained images. Original source bytes remain unchanged.
- Number formatters are reused by locale. Clock formatters are keyed by locale
  and timezone, with bounded caches. Locale changes do not retain old formatting.
- Loading the previous nearby board uses a non-main-actor async path.
- Existing 300 ms place-search debounce remains. Token checks prevent an old
  cancelled search from replacing newer results or clearing its loading state.
  Cancelled plan searches no longer leave a stuck loading state.
- Points of Interest signposts cover transit requests, local saves, ticket
  import and ticket image loading. They log no location, ticket contents or URLs.

## Measured scope

The regression benchmark compares the previous and indexed grouping algorithms
on the same 1,200-record fixture, five runs each. In the Linux Swift 6.0.3 debug
workspace run: previous 28.860 ms, indexed 6.561 ms (4.40× faster). This measures
that algorithm and workload, not device FPS, app launch time or all API latency.
The test prints new results on each run and checks result parity. It does not
use a brittle fixed performance threshold.

A concurrency test submits 12 identical refreshes and verifies one loader call,
then verifies expiry and retry after errors. UI regression tests cover ordinary,
dark and large accessibility text layouts.

## On-device profiling

Use Instruments Time Profiler, Hangs, Allocations and Points of Interest on a
physical iPhone. Compare cold launch, scrolling Nearby, route comparison, an
80-row departure refresh, repeated trip open/close, a large ticket image and
10-minute active-trip tracking. Record main thread stalls, frame hitches, peak
memory, request count and battery impact.

As of 2026-10-13 (0.5.1 / build 6, `c38c2a5`):

- Debug build installs and launches on Elijá’s iPhone Pro (`io.github.publit.app`)
  via CoreDevice.
- Simulator iPhone 17 Pro (iOS 26.5) Instruments:
  - **Time Profiler** (10.6 s attach): completed; `potential-hangs` export returned
    schema only (no hang rows above 250 ms microhang threshold in that idle window).
  - **Allocations** (10.6 s attach): completed; open the `.trace` in Instruments for
    peak heap — CLI export does not print a single peak-RSS number here.
  - **App Launch** / `--launch` often fails with ambiguous Publit vs
    PublitWidgets process when multiple installs exist; uninstall duplicates first.
- Physical-device `xctrace` attach remains unreliable (device boot timeout /
  ambiguous Publit vs widget). Use Xcode → Product → Profile over USB for Network
  and Energy Log while scrolling Nearby and comparing routes.
- Do not treat CI Linux grouping benchmarks as device FPS or battery results.

## Outdoor checklist (physical iPhone)

- [ ] Location permission and Nearby departures around you
- [ ] Plan a route (now and later)
- [ ] Start a trip: Live Activity / Dynamic Island updates
- [ ] Home-screen widget (small / medium)
- [ ] Siri / App Shortcut for a saved stop
- [ ] Ticket full screen at full brightness
- [ ] Airplane / offline: last departures and saved trips still readable
- [ ] Dark Mode
- [ ] Larger Dynamic Type
- [ ] VoiceOver on Nearby and ticket screens

## 0.5.1 code review and regression checks

This is a code/lifecycle review, not a measured device performance profile. Existing native SwiftUI,
transit data, privacy rules, persistence and visual foundations remain in place.

| Finding | Targeted change | Verification |
| --- | --- | --- |
| Shared downloads counted cancelled callers until completion, so all-cancelled flights could keep running | Per-waiter continuations, last-waiter cancellation, generation IDs | Cancellation/reuse tests + existing overlap/retry tests |
| Periodic view tasks could survive background/hidden screens | Scene/visibility/tab task keys on Nearby, Plan, Go Now, trip/line/stop views | Source inspection; UI regression; device energy check still pending |
| Nearby woke twice a second even after GPS settled | Five-second movement checks after first fix; keep 30-second server cadence | Source inspection; physical walking/re-entry check pending |
| PDF text was recognized by OCR and then discarded for embedded text | Embedded text suppresses OCR, barcode detection remains | iOS synthetic PDF/image recognition tests |
| Long PDFs could accumulate every visited thumbnail | Cell-local thumbnails cleared offscreen; sequential bounded auto-analysis | Code inspection; device Allocations check pending |
| A single oversized response bypassed the memory budget | Skip its memory retention; replacing keys does not trigger count pruning | Cache regression tests |
| Operator logos had no explicit retained-image budget | 80 entries / 8 MiB decoded-cost NSCache limits | Source inspection; device scrolling check pending |

### Test handoff

1. Cold launch, switch all five tabs, open/close route/line/stop screens, then background/return.
2. Share a PDF from Files/Mail and an image from WhatsApp where Open In is offered. If Publit is
   absent from that host's share sheet, use the in-app file picker; no Share Extension is shipped.
3. Single ticket, ticket + terms PDF, two tickets in one PDF, an expired ticket, no labelled dates,
   an ordinary non-ticket image, malformed data and a file above 25 MiB.
4. Repeat the same shared file: only one pass. Delete and re-import: source/code still accessible.
5. Check every extracted validity against the original, including timezone-sensitive tickets.
6. Instruments on the physical iPhone: Time Profiler/Hangs, Allocations, Network and Energy Log
   during 10 minutes foreground, 10 minutes background, map panning and repeated 25 MiB imports.
   Record actual traces before making FPS, memory-peak or battery improvement claims.

Residuals: a started Vision operation may finish after dismissal (saving is cancellation-guarded);
small operator-logo cache misses still load synchronously; TripRefreshCoordinator deliberately
finishes a short shared in-flight refresh. Device traces are needed to decide whether these matter.
No new background privilege, third-party import service or UI/framework rewrite was introduced.

## December 2026: measurements and fixes (PR #413)

### Tools

- iOS: `Tests/UI/PerformanceUITests.swift` (only with `PUBLIT_PERF`, so the normal CI run is unchanged), run by
  `tools/perf/run.sh` on a simulator in Release; `tools/perf/summary.sh` collects the numbers. P06 (station map) and
  P07 (started trip) measure CPU and memory without gestures: XCTest waits up to 60 s for the map's endless
  animations (your location, gliding vehicles) after every gesture.
- Android: `.github/workflows/android-perf.yml` builds a `perf` build type (release, R8, demo data server; added on CI
  by `android/tools/perf_buildtype.py`) for the branch and for main and measures both in one emulator run
  (`android/screenshots/perf.py`): cold start without and with the profile, janky frames, memory.

### Baseline (10.12.2026, main before #413)

MacBook Pro M3 Max, Xcode 27.2, iPhone 17 Pro simulator (iOS 26.5), Release, location Munich; another simulator ran
at the same time. UI-test times include XCTest's own waiting: compare before/after, not as felt time.

| Measurement | Value |
|---|---|
| P01 cold launch to first frame (5 runs) | 2.02 s |
| P02 launch to departures, median / max | 5.0–5.1 s / 5.9–6.1 s |
| P03 Nearby scroll: CPU per pass / memory | 3.93 s / 113 MB |
| P04 tab switch, median | 2.8 s |
| P05 launch to routes / open route detail, median | 5.3 s / 2.5 s |
| P06 station map memory, peak | 245 MB |
| Main thread while scrolling Nearby (Time Profiler) | 22 % busy, no hangs; own code: `MapHeroOverList.body` 1.8 % |
| Start | one microhang 280–400 ms (first SwiftUI render, protocol conformance lookups) |
| Android (Mac emulator, arm64 release) | cold start 730 ms median; Nearby scroll 33 % janky frames (emulated GPU); 70 MB PSS |

### Found and fixed

1. **"Sometimes it loads for ages"** (iPhone diagnostics 07.–10.12.2026: plan requests 3, 6, 9 … 18 s, then -1001):
   Transitous allows 20 route searches a minute per IP (`/plan` and `/map/trips`, 10 more at once, then each queued
   3 s longer, 3 at the same time; nginx in public-transport/transitous). One Publit search sent 5–9 (second walk
   limit, late trains, cycling/driving, catch earlier, longer waits, the minute's refresh). `PlanBudget` (iOS +
   Android) keeps the same count: at most three at once, extras only while more than three are left, dropped after 20 s.
2. **Departure boards waited up to 2 s for extra live sources** (ÖBB, Wiener Linien: about 1 s each from a fresh
   start): now shown at once with what is known, updated when the rest answered (`LiveOverlay.applyInStages`).
   Android routes waited up to 4 s for them on every search; now added after the list is shown, as on iOS.
3. **Live map "too many trips" (HTTP 422)** in busy areas: asked again with half the time window.
4. **Scrolling far down Nearby redrew the map layer every frame**: the list offset is clamped once the map is gone.
5. **Android baseline profile** for the app and MapLibre (`baseline-prof.txt`, `profileinstaller`), so GitHub and
   F-Droid installs also start with compiled code.

## Journey benchmarks

On 29 December 2026 the following core operations ran on the same Apple Silicon Mac
before and after the change, using main at `4a03ca6a` as the baseline. Values are
median milliseconds per operation across three paired runs, except for the two Swift
offline rows, where timings varied with build activity. For those rows we waited until
compilation had stopped and used 12 runs per version, alternating A B B A. Swift used release
optimisation and Kotlin ran on the desktop JVM. Compare each platform with its own
baseline. These measurements exclude the network, GPS, drawing and device startup.

| Operation | Swift before | Swift after | Kotlin before | Kotlin after |
|---|---:|---:|---:|---:|
| Rank 13 Berlin place matches | 0.2554 | 0.0691 | — | — |
| Prune 9 itineraries to 5 | 0.0878 | 0.0072 | 0.0145 | 0.0062 |
| Prune four copies of the same page | 1.0002 | 0.0320 | 0.1061 | 0.0261 |
| Group 2,000 platforms into 250 visible pins | 4.3609 | 2.0231 | 1.0070 | 0.4048 |
| Place 500 vehicle labels on a grid | 0.5135 | 0.1122 | 0.3822 | 0.3602 |
| Find four offline journeys in a sparse pack | 0.3118 | 0.0136 | 0.8095 | 0.0398 |
| Repeat full offline plan for those four journeys | 0.4592 | 0.0431 | 0.9994 | 0.0784 |

Offline stop labels are allocated in blocks of 256 and reused across the forward and
reverse searches within one page. Each opened pack can retain the stop indices for eight
areas (up to 2,048 candidates each) and 16 station IDs (up to 256 platforms each).
Larger sets are used in full and then discarded. Distances and eligibility are recalculated
for each query. Swift also reuses up to 32 service day starts calculated from local noon,
including on days with a clock change. A separate local calendar day interval expires
at midnight, also on 23-hour and 25-hour days.

A separate check compared 1,920 queries per implementation
against the previous router on the five-stop fixture. It covered all distinct stop pairs,
24 times, both directions, and transfer limits of zero and two. All times, ride indices,
page frontiers and edges matched, including the 468 cases with results. Repeating the
check with the five stops spread across indices 0, 255, 256, 512 and 1,024 also matched.

A fresh decoded search result for the exact query, scope, language and coarse position
can appear before the usual 220 ms (iOS) or 300 ms (Android) typing pause. The warm-search
test measures the lookup and ordering only. Network misses keep the existing request rate.

The route fixture is `plan_arrive_by_slow_direct.json`. The repeated page stresses
duplicate detection. Station names in this workload use plain ASCII. The grid leaves
all labels visible. The small Kotlin label improvement varied between runs. The offline
fixture adds 150,000 unserved stops to the five-stop test valley to isolate the cost of
preparing work arrays. The full plan benchmark repeats the endpoints with an open pack
and warm candidate lists, including both lookups, routing and itinerary construction.
It excludes opening the file and the first search in a new area. Real timetables with many reachable stops will behave differently.
The tests verify all four departure times and the paging boundary. They also cover
late platforms at the pin limit and overlapping vehicles across the date line and near a pole.

The local Swift timing harness ran 11 batches of 10 operations per case. The separate
Swift offline harness took 31 samples after 11 warm-ups for routing, and 71 after 19
warm-ups for full plans, advancing the query time one second per sample.
Kotlin used 11 batches of 50
after 150 warm-ups. To repeat with the checked-in tests, run these commands from the
repository root with Swift, the Android SDK and Gradle available. Both suites use
batched timing for all cases. Omit the two environment variables for normal assertions.

```sh
export PUBLIT_PERF_PACK="$(mktemp -d)/sparse.timetable"
python3 scripts/benchmark_timetable.py "$PUBLIT_PERF_PACK"
export PUBLIT_PERF=1
swift test -c release --filter JourneyPerformanceTests
(cd android && gradle :app:testReleaseUnitTest --tests '*JourneyPerformanceTest' --rerun-tasks --info)
```

The Android emulator comparison also measures a profiled restart to the first frame with
both a recognised Munich stop and a destination. Each APK uses the same scene. Captures
run separately from the system cold-start measurement. OCR runs afterwards. The sampled
time includes adb overhead and is an upper bound. An incomplete set of readings hides the
median and reports the number of successful detections.

### Startup and search checks for devices

- Start Nearby with and without a saved board. The first location should trigger
  loading immediately. Improving accuracy must leave the pending request running.
- On a normal launch the logo begins fading on readiness or after 420 ms. The fade
  lasts 120 ms. Check reduced motion, links, onboarding and the Plan start tab separately.
- Delay each search provider in turn. Pick an early result, then repeat while editing
  or clearing the query. A delayed response must never replace a newer query.
- Pan across a dense station map and switch to a live trip. Compare visible pins and
  labels at the same zoom. Use the existing device procedures above to measure frames.
