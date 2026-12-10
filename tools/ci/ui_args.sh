#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
#
# The -only-testing / -skip-testing arguments of the UI tests in ci.yml.
#
#   tools/ci/ui_args.sh [ONLY]
#
# Without ONLY: every UI test except the screenshot and store tests below.
# ONLY (a test name, from the manual run's ui_only input) runs just that test.
#
# 10.12.2026 the UI tests ran in two parallel jobs for a day: the xcode-27 runners were so scarce that
# the extra jobs waited 30–60 minutes for a runner, longer than the split saved. See docs/ci.md.
set -euo pipefail
ONLY="${1:-}"
T=PublitUITests/PublitUITests

# Screenshot and store tests: run by design.yml, appstore-*.yml and by hand, not on every push.
SKIP=(
  testF21DesignScreens testF22StartScreens testF24WebsiteTripLight testF25WebsiteTripDark
  testF26WebsiteStartLight testF27WebsiteStartDark testF28WebsiteExtras
  testF40AppStorePlanShots testF41AppStoreShots testF42AppStoreRouteShots testF43AppStoreMoreShots
  testF44AppStoreMapShots testF45ReleaseCheckMapLight testF46ReleaseCheckMapDark testF47ReleaseCheckPlanVia
)

if [ -n "$ONLY" ]; then echo "-only-testing:$T/$ONLY"; exit 0; fi
args=("-only-testing:PublitUITests")
for t in "${SKIP[@]}"; do args+=("-skip-testing:$T/$t"); done
echo "${args[*]}"
