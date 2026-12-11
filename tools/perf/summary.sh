#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
#
# Collects the results of a performance run (Tests/UI/PerformanceUITests.swift) from its
# xcodebuild log: our own "PERF name value unit" lines and XCTest's "measured [...] average" lines.
# Usage: tools/perf/summary.sh perf.log
set -euo pipefail
log="${1:?xcodebuild log}"
grep -E '^PERF ' "$log" | sed 's/^PERF //' || true
grep -Eo 'Test Case .*-\[PerformanceUITests [^]]+\]. measured \[[^]]+\] average: [0-9.]+' "$log" \
  | sed -E 's/.*\[PerformanceUITests ([^]]+)\]. measured \[([^]]+)\] average: ([0-9.]+)/\1 | \2 | \3/' || true
