#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
#
# The -only-testing / -skip-testing arguments of one UI test shard in ci.yml.
#
#   tools/ci/ui_args.sh SHARD [ONLY]
#
# The UI tests (about 30 minutes in one go) run in two parallel jobs of about 15 minutes each;
# shard 2 also runs the unit tests (2 to 6 minutes), so shard 1 gets a little more UI time.
# Shard 1 runs the tests listed in SHARD1, shard 2 everything else, so a new test always runs
# (in shard 2) without touching this file. Balance the lists by the "TIMING:" lines of the job logs.
# ONLY (a test name, from the manual run's ui_only input) runs just that test, in shard 1.
set -euo pipefail
SHARD="${1:?shard 1 or 2}"
ONLY="${2:-}"
T=PublitUITests/PublitUITests

# Screenshot and store tests: run by design.yml, appstore-*.yml and by hand, not on every push.
SKIP=(
  testF21DesignScreens testF22StartScreens testF24WebsiteTripLight testF25WebsiteTripDark
  testF26WebsiteStartLight testF27WebsiteStartDark testF28WebsiteExtras
  testF40AppStorePlanShots testF41AppStoreShots testF42AppStoreRouteShots testF43AppStoreMoreShots
  testF44AppStoreMapShots testF45ReleaseCheckMapLight testF46ReleaseCheckMapDark testF47ReleaseCheckPlanVia
)

# About half of the time (seconds per test on 09.12.2026 in brackets).
SHARD1=(
  testF16SharedTicketImport            # 144
  testF12TicketPassScreens             # 103
  testF01NearbyShowsDepartures         # 89
  testF09TransitPresentationLightDarkAndAccessibility  # 80
  testF23WideLayout                    # 72
  testF29WebsiteMissed                 # 69
  testF13ModeFiltersAndLines           # 121
  testF05GoNowFromNearby               # 55
  testF17TicketFieldReview             # 52
  testF18FarStopIsShownWithWalk        # 42
  testF19DropPinOnMap                  # 40
  testF20PastedMapLinkIsAPlace         # 36
  testF11DisruptionDetailsAndConditionalFareEstimate  # 32
  testLiveTripOpensSavedUndatedTicketInsteadOfImport  # 24
)

args=()
if [ -n "$ONLY" ]; then
  [ "$SHARD" = 1 ] && args+=("-only-testing:$T/$ONLY")
  echo "${args[*]:-}"; exit 0
fi
if [ "$SHARD" = 1 ]; then
  for t in "${SHARD1[@]}"; do args+=("-only-testing:$T/$t"); done
else
  args+=("-only-testing:PublitUITests")
  for t in "${SHARD1[@]}" "${SKIP[@]}"; do args+=("-skip-testing:$T/$t"); done
fi
echo "${args[*]}"
