#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

# A single build and one boot per simulator. Only invoked on the ephemeral Actions runner.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "Run the layout audit in Actions"; exit 2; }

if [[ "$1" == boot ]]; then
  python3 - <<'PY' > "$RUNNER_TEMP/layout-devices"
import json, os, subprocess, sys
def sim(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True)
devices = json.loads(sim("list", "devices", "available", "-j"))["devices"]
runtimes = [k for k in sorted(devices, reverse=True) if "iOS-" in k]
def existing(prefix):
    return next(d["udid"] for r in runtimes for d in devices[r] if d["name"].startswith(prefix))
def create(*models):
    for model in models:
        for runtime in runtimes:
            if "iPhone19-4" in runtime:
                continue
            try:
                udid = sim("create", "Layout " + model, "com.apple.CoreSimulator.SimDeviceType." + model, runtime).strip()
                print(model, runtime, udid, file=sys.stderr)
                return udid
            except subprocess.CalledProcessError:
                continue
    raise SystemExit("No compatible runtime for " + str(models))
group = os.environ["GROUP"]
if group == "duo":
    first = existing("iPhone Duo")
elif group == "ipad":
    first = existing("iPad Pro 13")
    print("small=" + create("iPhone-SE-3rd-generation", "iPhone-13-mini", "iPhone-17e"))
elif group == "phone":
    first = create("iPhone-15-Pro")
    print("large=" + existing("iPhone 18 Pro Max"))
else:
    raise SystemExit("Unknown simulator group")
print(group + "=" + first)
print("first=" + first)
PY
  tee -a "$GITHUB_OUTPUT" < "$RUNNER_TEMP/layout-devices"
  xcrun simctl boot "$(sed -n 's/^first=//p' "$RUNNER_TEMP/layout-devices")"
  exit
fi

export DUOCTL_UDID="$DUO"
bundle=io.github.elija7580.publit
mkdir -p ci/layout "$HOME/publit-shots"
pose() { python3 .duoctl/bin/duoctl "$@"; }
prepare() {
  id="$1"
  tools/ci/sim.sh ready "$id"
  xcrun simctl install "$id" build/Build/Products/Debug-iphonesimulator/Publit.app
  xcrun simctl privacy "$id" grant location "$bundle"
  tools/ci/sim.sh settle "$id" 0 120
}
# One bad screen should not hide the rest. Still fail the job for any test failure,
# missing test, failed launch, or skipped measurement.
failed=0
tests() {
  local profile="$1" suite="$2"
  local log="ci/layout/$profile-$suite.log" ok=1
  TEST_RUNNER_LAYOUT_CASE="$profile" xcodebuild test-without-building \
    -project Publit.xcodeproj -scheme Publit -derivedDataPath build \
    -destination "id=$id" -parallel-testing-enabled NO -only-testing:"PublitUITests/$suite" \
    2>&1 | tee "$log" | grep --line-buffered -E 'Test Case|error:|Executed|^LAYOUT|TEST EXECUTE' || ok=0
  if [[ "$suite" == LayoutMatrixTests ]]; then
    local container
    container=$(xcrun simctl get_app_container "$id" "$bundle" data) || ok=0
    mkdir -p "ci/layout/$profile"
    cp "$container"/tmp/layout-*.txt "ci/layout/$profile/" || ok=0
    local expected=13
    case "$profile" in duo-landscape) expected=26 ;; ipad) expected=32 ;; esac
    local actual=0
    for report in "$HOME/publit-shots/$profile"-*.json; do
      [[ -s "$report" ]] || continue
      echo "LAYOUT $(basename "$report") $(cat "$report")"
      actual=$((actual+1))
    done
    if [[ -s "$HOME/publit-shots/$profile"-de-default-off-plan.json ]]; then
      echo "REFERENCE $profile $(cat "$HOME/publit-shots/$profile"-de-default-off-plan.json)"
    fi
    if [[ "$actual" != "$expected" ]]; then
      echo "::error::$profile produced $actual of $expected reports"
      ok=0
    fi
  else
    for report in "$HOME/publit-shots/$profile"-471-*.txt; do
      if [[ -s "$report" ]]; then head -c 4200 "$report"; echo; fi
    done
    grep -q 'testNearbyWorkThenPlan.*passed' "$log" || ok=0
    grep -q 'testLateLiveBarAX5.*passed' "$log" || ok=0
  fi
  if [[ "$ok" != 1 ]] || ! grep -q 'TEST EXECUTE SUCCEEDED' "$log"; then
    echo "::error::$suite failed for $profile"
    failed=1
  fi
}

measure() {
  local data
  data="$(xcrun simctl get_app_container "$id" "$bundle" data)"
  local name="$1" out="ci/layout/$1"
  rm -f "$data/tmp/layout-plan.txt"
  SIMCTL_CHILD_PUBLIT_TAB=plan SIMCTL_CHILD_PUBLIT_UI_DARK=1 SIMCTL_CHILD_PUBLIT_LAYOUT=1 \
    xcrun simctl launch --terminate-running-process "$id" "$bundle" \
      -onboardingDone YES -tourDone YES -wishesHintShown YES -publitNoticesOff YES -whatsNewBuild 999999 \
      -AppleLanguages '(de)' -AppleLocale de_AT
  for i in {1..120}; do [[ -s "$data/tmp/layout-plan.txt" ]] && break; sleep 1; done
  if [[ "$id" == "$DUO" ]]; then pose screenshot "$out.png"; else xcrun simctl io "$id" screenshot "$out.png"; fi
  cp "$data/tmp/layout-plan.txt" "$out.txt" || { echo "::error::Missing $name measurement"; failed=1; return; }
  echo "MEASURE $name"
  grep -E 'LAYOUT|ROW |layout\.|TabBarController|NavigationController|CollectionView|HostingScroll|ListCollection|SafeAreaSentinel' "$out.txt" | head -65 || true
  if [[ "$name" != duo-portrait ]]; then
    sips -Z 720 -s format jpeg -s formatOptions 72 "$out.png" --out "$RUNNER_TEMP/preview.jpg" >/dev/null
    echo "PREVIEW $name $(base64 < "$RUNNER_TEMP/preview.jpg")"
  fi
}
case "$GROUP" in
  duo)
    prepare "$DUO"
    pose open
    pose rotate landscape
    measure duo-landscape
    tests duo-landscape LayoutMatrixTests
    pose rotate portrait
    tests duo-portrait LayoutMatrixTests
    pose close
    tests duo-closed LayoutMatrixTests
    xcrun simctl shutdown "$DUO"
    ;;
  ipad)
    prepare "$IPAD"
    measure ipad
    tests ipad LiveBarLayoutTests
    tests ipad LayoutMatrixTests
    xcrun simctl shutdown "$IPAD"
    prepare "$SMALL"
    tests small LayoutMatrixTests
    ;;
  phone)
    prepare "$PHONE"
    tests iphone15 LiveBarLayoutTests
    # Optional evidence run. An old build failure or a missing control isn't
    # evidence of overlap. Retain the signed clearances even for a red replay.
    if [[ "$BASELINE" == true ]]; then
      old="$RUNNER_TEMP/build125"
      revision=095aaee6e2e452bb4f829910777023741623d8ec
      git fetch --no-tags --depth=1 https://github.com/elija-7580/Publit.git "$revision"
      git worktree add --detach "$old" "$revision"
      python3 tools/ci/prepare-125.py "$old"
      (
        cd "$old"
        "$XG" generate
        xcodebuild build-for-testing -project Publit.xcodeproj -scheme Publit -derivedDataPath build \
          -destination "id=$id" -skipMacroValidation -skipPackagePluginValidation \
          COMPILATION_CACHE_ENABLE_CACHING=YES COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO \
          2>&1 | tee "$GITHUB_WORKSPACE/ci/layout/125-build.log" | grep -E ': error:|BUILD'
        TEST_RUNNER_LAYOUT_CASE=build125 xcodebuild test-without-building -project Publit.xcodeproj \
          -scheme Publit -derivedDataPath build -destination "id=$id" -parallel-testing-enabled NO \
          -only-testing:PublitUITests/LiveBarLayoutTests/testNearbyWorkThenPlan \
          2>&1 | tee "$GITHUB_WORKSPACE/ci/layout/125.log" | grep -E 'Test Case|error:|Executed' || true
        cat "$HOME/publit-shots/build125-471-started.txt"
      ) || { echo "::error::Build 125 did not reach the measurement"; failed=1; }
    else
      xcrun simctl shutdown "$PHONE"
      prepare "$LARGE"
      tests large LayoutMatrixTests
    fi
    ;;
esac
exit "$failed"
