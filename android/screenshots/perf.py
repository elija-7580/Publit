#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Performance numbers of the Android app on the emulator (android-perf.yml), with the demo data server
(mock_server.py) so every run sees the same departures and routes.

For each APK given (e.g. main and this branch, both "perf" builds: R8, not debuggable):
- cold start (am start -W, TotalTime) as installed without any compiled code ("verify") and after the
  profile was applied ("speed-profile", what a phone has a day after install), 10 runs each, median;
- scrolling Nearby, the route list and panning the map: janky frames and frame-time percentiles
  (dumpsys gfxinfo);
- memory (TOTAL PSS) after Nearby and after the map.
The emulator draws in software, so absolute frame times are higher than on a phone: compare the two APKs
of one run, not runs on different machines."""
import argparse, json, os, re, statistics, time

import capture as C

ACTIVITY = "io.github.elija7580.publit.MainActivity"


def compile_mode(pkg, mode):
    C.shell(f"cmd package compile -f -m {mode} {pkg}", check=False, timeout=600)


def cold_start(pkg, runs):
    times = []
    for _ in range(runs):
        C.shell(f"am force-stop {pkg}", check=False)
        C.shell("echo 3 > /proc/sys/vm/drop_caches", check=False)
        time.sleep(1)
        out = C.shell(f"am start -W -n {pkg}/{ACTIVITY}", timeout=60)
        m = re.search(r"TotalTime:\s*(\d+)", out)
        if m:
            times.append(int(m.group(1)))
        time.sleep(4)
    return times


def gfx(pkg):
    out = C.shell(f"dumpsys gfxinfo {pkg}", check=False)
    res = {}
    for key, pat in {"frames": r"Total frames rendered:\s*(\d+)", "janky": r"Janky frames:\s*(\d+)",
                     "p50": r"50th percentile:\s*(\d+)ms", "p90": r"90th percentile:\s*(\d+)ms",
                     "p99": r"99th percentile:\s*(\d+)ms"}.items():
        m = re.search(pat, out)
        res[key] = int(m.group(1)) if m else None
    if res.get("frames"):
        res["janky_pct"] = round(100 * (res["janky"] or 0) / res["frames"], 1)
    return res


def pss(pkg):
    out = C.shell(f"dumpsys meminfo {pkg}", check=False)
    m = re.search(r"TOTAL PSS:\s*(\d+)", out) or re.search(r"TOTAL\s+(\d+)", out)
    return round(int(m.group(1)) / 1024) if m else None


def swipes(n, x1, y1, x2, y2, ms=120):
    for i in range(n):
        a, b = ((x1, y1), (x2, y2)) if i % 2 == 0 else ((x2, y2), (x1, y1))
        C.shell(f"input swipe {a[0]} {a[1]} {b[0]} {b[1]} {ms}", check=False)
        time.sleep(0.6)


def measure(dev, apk, label, server, runs, cfg):
    pkg = cfg["package"]
    C.shell(f"pm uninstall {pkg}", check=False)
    dev.install(apk)
    r = {"apk": os.path.basename(apk), "label": label,
         "apk_mb": round(os.path.getsize(apk) / 1e6, 1)}
    C.http(f"{server}/_demo/scene?offset=0"); C.http(f"{server}/_demo/reset")
    dev.reset_app("en-GB")
    dev.set_clock(dev.day, cfg["clock"])
    # First launch: the profile installer writes the app's profile; give it time.
    C.shell(f"am start -W -n {pkg}/{ACTIVITY}", timeout=60); time.sleep(12)
    compile_mode(pkg, "verify")
    t = cold_start(pkg, runs); r["start_verify_ms"] = statistics.median(t) if t else None; r["start_verify_all"] = t
    compile_mode(pkg, "speed-profile")
    t = cold_start(pkg, runs); r["start_profile_ms"] = statistics.median(t) if t else None; r["start_profile_all"] = t

    # Nearby: wait for departures (the demo server answers at once), then scroll.
    C.shell(f"am force-stop {pkg}", check=False)
    C.shell(f"am start -W -n {pkg}/{ACTIVITY}", timeout=60); time.sleep(10)
    C.shell(f"dumpsys gfxinfo {pkg} reset", check=False)
    swipes(12, 672, 2300, 672, 900)
    r["nearby_scroll"] = gfx(pkg)
    r["nearby_pss_mb"] = pss(pkg)

    # Route list (deep link to the airport, as in the screenshot scenes), then scroll it.
    C.shell(f"am start -W -a android.intent.action.VIEW -d 'publit://place?lat=48.3538&lon=11.7861&name=Flughafen' {pkg}", timeout=60)
    time.sleep(8)
    C.shell(f"dumpsys gfxinfo {pkg} reset", check=False)
    swipes(10, 672, 2300, 672, 1100)
    r["plan_scroll"] = gfx(pkg)

    # Map: open, let tiles and stops load, then pan.
    C.shell(f"am start -W -a android.intent.action.VIEW -d 'publit://map' {pkg}", timeout=60)
    time.sleep(15)
    C.shell(f"dumpsys gfxinfo {pkg} reset", check=False)
    swipes(10, 300, 1500, 1000, 1500, 200)
    r["map_pan"] = gfx(pkg)
    r["map_pss_mb"] = pss(pkg)
    C.shell(f"am force-stop {pkg}", check=False)
    return r


def table(results):
    rows = [("APK size (MB)", "apk_mb"), ("Cold start, no compiled code (ms, median)", "start_verify_ms"),
            ("Cold start, with profile (ms, median)", "start_profile_ms"),
            ("Nearby scroll: janky frames %", ("nearby_scroll", "janky_pct")), ("Nearby scroll: p90 frame ms", ("nearby_scroll", "p90")),
            ("Nearby scroll: p99 frame ms", ("nearby_scroll", "p99")), ("Routes scroll: janky frames %", ("plan_scroll", "janky_pct")),
            ("Routes scroll: p90 frame ms", ("plan_scroll", "p90")), ("Map pan: janky frames %", ("map_pan", "janky_pct")),
            ("Map pan: p90 frame ms", ("map_pan", "p90")), ("Memory after Nearby (MB PSS)", "nearby_pss_mb"),
            ("Memory after map (MB PSS)", "map_pss_mb")]
    out = ["| Messung | " + " | ".join(r["label"] for r in results) + " |", "|---" * (len(results) + 1) + "|"]
    for name, key in rows:
        vals = []
        for r in results:
            v = r.get(key[0], {}).get(key[1]) if isinstance(key, tuple) else r.get(key)
            vals.append("–" if v is None else str(v))
        out.append(f"| {name} | " + " | ".join(vals) + " |")
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apk", action="append", required=True, help="label=path, repeatable")
    ap.add_argument("--out", default="perf-out")
    ap.add_argument("--server", default="http://127.0.0.1:8765")
    ap.add_argument("--runs", type=int, default=10)
    a = ap.parse_args()
    cfg = json.load(open(os.path.join(C.HERE, "scenes.json"), encoding="utf-8"))
    cfg["package"] = "io.github.elija7580.publit.perf"
    diag = os.path.join(a.out, "diagnostics"); os.makedirs(diag, exist_ok=True)
    dev = C.Device(cfg, diag)
    dev.day = C.dt.datetime.now(C.ZoneInfo("Europe/Berlin")).date()
    dev.setup()
    # Animations on, as on a phone (setup() turns them off for screenshots).
    for k in ("window_animation_scale", "transition_animation_scale", "animator_duration_scale"):
        C.shell(f"settings put global {k} 1", check=False)
    results = []
    for spec in a.apk:
        label, path = spec.split("=", 1)
        C.log("measuring", label, path)
        results.append(measure(dev, path, label, a.server, a.runs, cfg))
        json.dump(results, open(os.path.join(a.out, "perf.json"), "w"), indent=1)
    md = table(results)
    open(os.path.join(a.out, "perf.md"), "w").write(md + "\n")
    print(md)


if __name__ == "__main__":
    main()
