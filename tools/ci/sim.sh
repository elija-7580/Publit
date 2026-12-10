#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
#
# The iPhone simulator for the CI jobs (ci.yml, design.yml).
#
#   tools/ci/sim.sh pick              only picks it (for the build destination; nothing boots).
#   tools/ci/sim.sh boot              picks an iPhone (18/17/16 Pro, no Max), starts booting it in the
#                                     background and writes udid=… to $GITHUB_OUTPUT. The first boot on a
#                                     fresh runner takes 4 to 5 minutes, so it runs while the app builds
#                                     or the build products download.
#   tools/ci/sim.sh ready UDID LAT,LON waits until it has booted, then sets the status bar, the location
#                                     and the location permission.
#   tools/ci/sim.sh settle UDID [MIN MAX]  waits until the Mac is no longer busy with the fresh simulator.
#   tools/ci/sim.sh stop              shuts every simulator down, so the runner's cleanup does not have to
#                                     kill them (that took up to 2 minutes and pushed a run over its timeout).
set -euo pipefail

case "${1:-}" in
  pick|boot)
    UDID=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
d = json.load(sys.stdin)['devices']
p = [x for k in sorted(d, reverse=True) if 'iOS' in k for x in d[k] if x['name'].startswith('iPhone') and 'Max' not in x['name']]
c = [x for w in ('iPhone 18 Pro', 'iPhone 17 Pro', 'iPhone 16 Pro') for x in p if x['name'].startswith(w)] + p
print(c[0]['udid'])")
    echo "udid=$UDID" >> "${GITHUB_OUTPUT:-/dev/stdout}"
    [ "$1" = pick ] && exit 0
    date +%s > "${RUNNER_TEMP:-/tmp}/sim-booted-at"
    xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
    echo "Booting simulator $UDID in the background"
    ;;
  ready)
    UDID="$2"; LOC="${3:-48.13715,11.57540}"
    start=$(date +%s)
    state() { xcrun simctl list devices -j | python3 -c "import json,sys; print(next(x['state'] for v in json.load(sys.stdin)['devices'].values() for x in v if x['udid']=='$UDID'))"; }
    echo "State before waiting: $(state)"
    # The background boot does not always survive (10.12.2026: back to Shutdown when this step began, and
    # bootstatus gave up after 35 s). Boot again until it is up, at most three times.
    for attempt in 1 2 3; do
      xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
      xcrun simctl bootstatus "$UDID" -b || true
      [ "$(state)" = Booted ] && break
      echo "Not booted after attempt $attempt ($(state)), trying again"
      xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
      sleep 5
    done
    [ "$(state)" = Booted ] || { echo "::error::Simulator $UDID did not boot"; exit 1; }
    echo "Simulator ready after waiting $(( $(date +%s) - start )) s"
    xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
    xcrun simctl location "$UDID" set "$LOC"
    xcrun simctl privacy "$UDID" grant location io.github.elija7580.publit || true
    ;;
  settle)
    # A fresh simulator keeps the runner Mac extremely busy for about 20 minutes (10.12.2026, 3 cores:
    # load average ~300 at boot +13 min, 200 at +17, 53 at +20, 27 at +21; busiest: the simulator's own
    # processes, diagnosticd, Spotlight). UI tests started a few minutes after the boot failed with "does
    # not have a process ID" / "Failed to get background assertion"; the old single job started them
    # ~20 minutes after the boot (behind a 12–16 min build) and never did. Waits until the one-minute load
    # average is below 20 per core for a minute, at least MIN and at most MAX seconds, and logs the
    # busiest processes.
    UDID="$2"; MIN="${3:-180}"; MAX="${4:-900}"
    since=$(cat "${RUNNER_TEMP:-/tmp}/sim-booted-at" 2>/dev/null || date +%s)
    cores=$(sysctl -n hw.ncpu); calm=0; start=$(date +%s)
    while :; do
      now=$(date +%s); age=$(( now - since ))
      load=$(sysctl -n vm.loadavg | awk '{print $2}')
      low=$(awk -v l="$load" -v c="$cores" 'BEGIN{print (l < 20 * c) ? 1 : 0}')
      if [ "$low" = 1 ]; then calm=$((calm + 1)); else calm=0; fi
      top=$( (ps -Ao pcpu=,comm= -r || true) | awk 'NR<=4 {n=split($2,a,"/"); printf "%s %s%%  ", a[n], $1}')
      echo "boot +${age}s  load $load ($cores cores)  $top"
      if [ "$age" -ge "$MIN" ] && [ "$calm" -ge 4 ]; then echo "Settled after $(( now - start )) s of waiting"; break; fi
      if [ $(( now - start )) -ge "$MAX" ]; then echo "::warning::Simulator still busy after $MAX s of waiting; going on"; break; fi
      sleep 15
    done
    ;;
  stop)
    xcrun simctl shutdown all >/dev/null 2>&1 || true
    ;;
  *)
    echo "usage: $0 pick | boot | ready UDID [LAT,LON] | settle UDID [MIN MAX] | stop" >&2; exit 2
    ;;
esac
