#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
#
# Runs the performance UI tests on a simulator in Release configuration and prints the summary.
# Usage: tools/perf/run.sh [simulator name] [output log]
set -euo pipefail
sim="${1:-iPhone 17 Pro}"
log="${2:-perf.log}"
cd "$(dirname "$0")/../.."
command -v xcodegen >/dev/null && xcodegen generate >/dev/null
TEST_RUNNER_PUBLIT_PERF=1 xcodebuild test \
  -project Publit.xcodeproj -scheme Publit -configuration Release \
  -destination "platform=iOS Simulator,name=$sim" \
  -only-testing:PublitUITests/PerformanceUITests \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES 2>&1 | tee "$log" | grep -E '^PERF |measured \[|Test Case .* (passed|failed)' || true
echo "--- summary"
tools/perf/summary.sh "$log"
