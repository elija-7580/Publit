# CI

`ci.yml` runs on every pull request and every push to `main` (Android-only changes excepted):

| Job | Runner | What | Time |
| --- | --- | --- | --- |
| Core tests (Linux) | ubuntu | `swift test` of the shared core | ~2 min |
| Feed converters | ubuntu | Python and Node tests in `feeds/` | <1 min |
| iOS build, unit and UI tests | macOS (`xcode-27`) | build, unit tests, UI tests, screenshots (artifact `screenshots`), on `main` the `ci-results` branch | ~45 min (build 2–5, unit 2, wait for the simulator to settle, UI ~27) |

Until 10.12.2026 the iOS job took 55–62 minutes against a 60-minute limit (simulator boot 5, build 12–16,
unit 2–6, UI 30–35, runner cleanup 1–2); a run that was green in every step could still be stopped
"while cleaning up". What changed:

- **A newer push cancels the older run** of the same pull request (`concurrency`); on `main` runs queue instead.
- **The simulator boots while the app builds** (`tools/ci/sim.sh`), and boots again if that did not hold.
- **Faster build (3–5 min)**: Xcode's compilation cache (`COMPILATION_CACHE_ENABLE_CACHING=YES`; the cache and
  the Swift packages are saved from `main` with `actions/cache` and restored by every run), no index store.
  `-showBuildTimingSummary` prints where the time went.
- **The UI tests wait until the Mac has calmed down** after the fresh boot (`sim.sh settle`). A fresh
  simulator keeps the 3-core runner busy for about 20 minutes (load average ~300 at boot +13 min, 27 at
  +21); UI tests started earlier failed with "does not have a process ID". The old job hid this behind
  its slow build. The wait ends once the load is below 20 per core (at most 10 min); the job log shows
  the busiest processes.
- **XcodeGen from its release zip** instead of Homebrew (brew took 5 min once).
- **Timeouts per step** (job 75 min), the simulators are shut down before the runner cleans up, and the
  test lines appear in the job log as they run.

Tried and dropped (10.12.2026): build once and run the tests in two parallel jobs. Each job alone was
faster, but `xcode-27` runners were scarce that day and the extra jobs waited 30–60 minutes for one, and
each fresh simulator needed its settle time again.

Logs on `ci-results`: `build.log`, `unit.log`, `ui.log`, `ui-failures.txt`, `screenshots/`.

Manual run: Actions → CI → Run workflow, field `ui_only` = one UI test name (unit tests are skipped).
Which UI tests run: `tools/ci/ui_args.sh` (all but the screenshot and store tests).

Costs: the repository is public, so GitHub-hosted runners (macOS included) cost nothing.

Screenshot workflows (`design.yml`, `appstore-*.yml`) build on their own; `design.yml` retries a failed
screenshot test once (`testF27` sometimes failed with "no process ID" on launch).

## Layout audit

Run **UI audit screenshots** manually with `device=layout`, or include `[layout-audit]` in a branch
commit. Only the layout checks run. The older screenshot walks continue to use `iphone` and `ipad`.
Use the `layout-*` artifacts for the per-screen screenshots, UIKit hierarchies, JSON measurements and
test logs. The job fails on missing reports, skipped profiles or failed assertions.

The job lists the installed device types before boot. It uses the Xcode 27 Duo runtime on the runner.
The host checks out [duoctl 0.2.1](https://github.com/skarol/duoctl/tree/c6ff3e961a9858fb061907448e702d7d1617dc4a)
(MIT, pinned commit) to switch the hinge and rotate the inner screen. No helper is linked into Publit.
Tests also check the window's width and height so the outer display cannot pass as the inner display.
iPad uses XCUIDevice rotation. The split case constrains the real tab host to 507 pt with compact
horizontal size class. It does not drive the iPad window manager.

Three parallel jobs build once per runner and boot the first simulator during the build.
One covers the Duo (closed and both open orientations), another the iPad (portrait, landscape
and split) and the small phone. The iPhone 15 Pro replays the Work sequence before the large
phone runs. For a one-off comparison to 1.2 (125) in place of the large phone, include
`[layout-125]` alongside `[layout-audit]`. Each job has a 59-minute limit. `LayoutMatrixTests` samples both values of language (German/Arabic), type
(default/AX5) and trip (off/on) at each size. On Duo landscape and iPad portrait four profiles
cover every pair of values. Plan and route detail run on every profile. All sizes include Nearby, Tickets, Saved and
Settings. On iPad these four tabs alternate between the two profiles of each size. Active
profiles also open the trip guide. The resulting 110 screen readings replace a full
Cartesian product of 416. The separate `LiveBarLayoutTests` use the actual taps and check
hit testing after a push, a late bar, rotation and a trip to the background on the iPhone 15 Pro.
Its window stays portrait. On iPad the matrix also rotates the open route with a live trip
at AX5 and checks each action again in landscape and on returning to portrait.
The [Duo before](design/layout/duo-before.jpg) and [after](design/layout/duo-after.jpg)
show the 84 pt lost to the tab strip. The [iPad before](design/layout/ipad-before.jpg)
and [after](design/layout/ipad-after.jpg) are the control pair.

The DEBUG probe is opt-in. Coordinates are window points. Insets in the hierarchy are top, left,
bottom, right. The panel marker sits outside the navigation stack and inside the 12 pt outer padding.
Compare both visible cell edges and the content view with that independent reference. The glyph
check counts consecutive very short lines in rendered SwiftUI text. Scrollable rows may pass behind
a bar as they scroll. Pinned controls must remain reachable.
