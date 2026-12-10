# CI

`ci.yml` runs on every pull request and every push to `main` (Android-only changes excepted):

| Job | Runner | What | Time |
| --- | --- | --- | --- |
| Core tests (Linux) | ubuntu | `swift test` of the shared core | ~2 min |
| Feed converters | ubuntu | Python and Node tests in `feeds/` | <1 min |
| iOS build, unit and UI tests | macOS (`xcode-27`) | build, unit tests, UI tests, screenshots (artifact `screenshots`), on `main` the `ci-results` branch | ~40–50 min |

Until 10.12.2026 the iOS job took 55–62 minutes against a 60-minute limit (simulator boot 5, build 12–16,
unit 2–6, UI 30–35, runner cleanup 1–2); a run that was green in every step could still be stopped
"while cleaning up". What changed:

- **A newer push cancels the older run** of the same pull request (`concurrency`); on `main` runs queue instead.
- **The simulator boots while the app builds** (`tools/ci/sim.sh`), and boots again if that did not hold.
- **Faster build (3–5 min)**: Xcode's compilation cache (`COMPILATION_CACHE_ENABLE_CACHING=YES`; the cache and
  the Swift packages are saved from `main` with `actions/cache` and restored by every run), no index store.
  `-showBuildTimingSummary` prints where the time went.
- **The UI tests wait until the Mac has calmed down** after the fresh boot (`sim.sh settle`, load average,
  at most 10 min; the job log shows the busiest processes). UI tests started a few minutes after the
  boot sometimes failed with "does not have a process ID".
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
