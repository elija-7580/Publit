#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
set -euo pipefail

if [[ $1 == boot ]]; then
  xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
for kind, name in (("duo","iPhone Duo"), ("ipad","iPad Pro 13")):
    match=next(device for k in sorted(d, reverse=True) if "iOS" in k for device in d[k] if device["name"].startswith(name))
    print(kind+"="+match["udid"])
' > "$RUNNER_TEMP/layout-devices"
  cat "$RUNNER_TEMP/layout-devices" | tee -a "$GITHUB_OUTPUT"
  xcrun simctl boot "$(sed -n 's/^duo=//p' "$RUNNER_TEMP/layout-devices")"
  exit
fi
bundle=io.github.elija7580.publit
mkdir -p ci/layout
export DUOCTL_UDID="$DUO"
pose() { python3 .duoctl/bin/duoctl "$@"; }

prepare() {
  id="$1"
  tools/ci/sim.sh ready "$id"
  xcrun simctl install "$id" build/Build/Products/Debug-iphonesimulator/Publit.app
  xcrun simctl privacy "$id" grant location "$bundle"
  data="$(xcrun simctl get_app_container "$id" "$bundle" data)"
}
measure() {
  local name="$1" out="ci/layout/$1"
  rm -f "$data/tmp/layout.txt"
  SIMCTL_CHILD_PUBLIT_TAB=plan SIMCTL_CHILD_PUBLIT_UI_DARK=1 SIMCTL_CHILD_PUBLIT_LAYOUT=1 \
    xcrun simctl launch --terminate-running-process "$id" "$bundle" \
      -onboardingDone YES -tourDone YES -wishesHintShown YES -publitNoticesOff YES -whatsNewBuild 999999 \
      -AppleLanguages '(de)' -AppleLocale de_AT
  for i in {1..60}; do [[ -s "$data/tmp/layout.txt" ]] && break; sleep 1; done
  if [[ "$id" == "$DUO" ]]; then pose screenshot "$out.png"; else xcrun simctl io "$id" screenshot "$out.png"; fi
  cp "$data/tmp/layout.txt" "$out.txt"
  echo "MEASURE $name"
  grep -E 'LAYOUT|ROW |layout.panel|TabBarController|NavigationController|CollectionView|HostingScroll|ListCollection|SafeAreaSentinel' "$out.txt" | head -65 || true
  if [[ "$name" != duo-portrait ]]; then
    sips -Z 720 -s format jpeg -s formatOptions 72 "$out.png" --out "$RUNNER_TEMP/preview.jpg" >/dev/null
    echo "PREVIEW $name $(base64 < "$RUNNER_TEMP/preview.jpg")"
  fi
}
prepare "$DUO"
pose open
pose rotate landscape
measure duo-landscape
pose rotate portrait
measure duo-portrait
xcrun simctl shutdown "$DUO"
prepare "$IPAD"
measure ipad
