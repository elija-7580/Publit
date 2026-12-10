# CI

`ci.yml` runs on every pull request and every push to `main` (Android-only changes excepted):

| Job | Runner | What | Time |
| --- | --- | --- | --- |
| Core tests (Linux) | ubuntu | `swift test` of the shared core | ~2 min |
| Feed converters | ubuntu | Python and Node tests in `feeds/` | <1 min |
| iOS build | macOS (`xcode-27`) | `build-for-testing` once, products as artifact `ios-products` | ~12–16 min, less with a warm cache |
| iOS tests (UI part 1) | macOS | about half of the UI tests | ~17 min |
| iOS tests (unit + UI part 2) | macOS | unit tests and the other half of the UI tests | ~20 min |
| iOS results | ubuntu | merges screenshots and logs (artifact `screenshots`), on `main` the `ci-results` branch | <1 min |

Until 10.12.2026 the iOS part was one job of 55–62 minutes against a 60-minute limit (simulator boot 5,
build 12–16, unit 2–6, UI 30–35, runner cleanup 1–2); a run that was green in every step could still
be stopped "while cleaning up". What changed:

- **A newer push cancels the older run** of the same pull request (`concurrency`); on `main` runs queue instead.
- **Build once, test in two parallel jobs.** The test jobs boot their simulator while the build products
  download (`tools/ci/sim.sh`). Which UI test runs where: `tools/ci/ui_args.sh` (part 1 is a fixed list,
  part 2 everything else, so new tests always run). Balance it with the `TIMING:` lines in the job logs.
- **Compilation cache**: `COMPILATION_CACHE_ENABLE_CACHING=YES`, the cache and the Swift packages are
  saved from `main` (`actions/cache`) and restored by every run. No index store while building.
- **Timeouts per step**, and the simulators are shut down before the runner cleans up.
- `-showBuildTimingSummary`: the build step prints where the time went.

Logs on `ci-results`: `build.log`, `unit.log`, `ui-1.log`, `ui-2.log`, `ui-failures.txt`, `screenshots/`.

Manual run: Actions → CI → Run workflow, field `ui_only` = one UI test name (it runs in part 1, unit tests are skipped).

Costs: the repository is public, so GitHub-hosted runners (macOS included) cost nothing. Free accounts can
run 5 macOS jobs at once; one CI run uses at most 2 at a time.

Screenshot workflows (`design.yml`, `appstore-*.yml`) build on their own; `design.yml` retries a failed
screenshot test once (`testF27` sometimes failed with "no process ID" on launch).
