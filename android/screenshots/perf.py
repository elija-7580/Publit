#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Performance numbers of the Android app on the emulator (android-perf.yml), with the demo data server
(mock_server.py) so every run sees the same departures and routes.

For each APK given (e.g. main and this branch, both "perf" builds: R8, not debuggable):
- cold start (am start -W, TotalTime) as installed without any compiled code ("verify") and after the
  profile was applied ("speed-profile", what a phone has a day after install), 10 runs each, median;
- a separate launch to the first readable stop and destination on the cached Nearby board,
  sampled by screen capture and verified afterwards by OCR, including adb overhead,
- scrolling Nearby, the route list and panning the map: janky frames and frame-time percentiles
  (dumpsys gfxinfo);
- memory (TOTAL PSS) after Nearby and after the map.
The emulator draws in software, so absolute frame times are higher than on a phone: compare the two APKs
of one run, not runs on different machines."""
import argparse, json, os, re, statistics, tempfile, time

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


def first_board(pkg, cfg, runs):
    """Time to a readable board. Keep capture and OCR out of the system first-frame benchmark."""
    expected = next(scene["expect"] for scene in cfg["scenes"] if scene["id"] == "nearby")
    samples = []
    for _ in range(runs):
        C.shell(f"am force-stop {pkg}")
        time.sleep(1)
        with tempfile.TemporaryDirectory() as folder:
            frames = []
            start = time.monotonic()
            C.shell(f"am start -W -n {pkg}/{ACTIVITY}", timeout=60)
            # Finish capturing before OCR to keep recognition time out of the estimates.
            # The timestamp after each capture is an upper bound for that sampled frame.
            while not frames or time.monotonic() - start < 8:
                _, png = C.screencap()
                elapsed = round(1000 * (time.monotonic() - start))
                path = os.path.join(folder, f"{len(frames)}.png")
                with open(path, "wb") as file:
                    file.write(png)
                frames.append((elapsed, path))
                time.sleep(0.12)
            result = None
            for elapsed, path in frames:
                text = C.sh(["tesseract", path, "stdout", "-l", "eng", "--psm", "11"])
                missing, forbidden = C.check_text(text, expected, cfg["forbid"])
                if not missing and not forbidden:
                    result = elapsed
                    break
            samples.append(result)
    return samples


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

    # Profiled process restarts with a previously populated board, in both APKs.
    r["board_all"] = first_board(pkg, cfg, min(3, runs))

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


def combine(runs):
    """One column per APK from several rounds: start times pooled (median), the rest averaged."""
    out = {"label": runs[0]["label"], "apk": runs[0]["apk"], "apk_mb": runs[0]["apk_mb"]}
    for key in ("start_verify", "start_profile"):
        pooled = [t for r in runs for t in r.get(key + "_all", [])]
        out[key + "_all"] = pooled
        out[key + "_ms"] = statistics.median(pooled) if pooled else None
    boards = [t for r in runs for t in r.get("board_all", [])]
    valid = [t for t in boards if t is not None]
    out["board_samples"] = f"{len(valid)}/{len(boards)}"
    out["board_ms"] = statistics.median(valid) if valid and len(valid) == len(boards) else None
    for key in ("nearby_pss_mb", "map_pss_mb"):
        vals = [r[key] for r in runs if r.get(key) is not None]
        out[key] = round(statistics.mean(vals)) if vals else None
    for key in ("nearby_scroll", "plan_scroll", "map_pan"):
        merged = {}
        for field in ("janky_pct", "p90", "p99"):
            vals = [r[key][field] for r in runs if r.get(key, {}).get(field) is not None]
            merged[field] = round(statistics.mean(vals), 1) if vals else None
        out[key] = merged
    return out


def table(results):
    rows = [("APK size (MB)", "apk_mb"), ("Cold start, no compiled code (ms, median)", "start_verify_ms"),
            ("Cold start, with profile (ms, median)", "start_profile_ms"),
            ("Restart to readable board (ms, sampled median incl. adb)", "board_ms"),
            ("Readable boards detected / attempts", "board_samples"),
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
    ap.add_argument("--rounds", type=int, default=2, help="each APK measured this many times, in A B B A order")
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
    specs = [s.split("=", 1) for s in a.apk]
    # A B B A …: the emulator settles over the run, so neither APK always gets the fresh or the warm one.
    order = []
    for r in range(a.rounds):
        order += specs if r % 2 == 0 else list(reversed(specs))
    runs = []
    for label, path in order:
        C.log("measuring", label, path)
        runs.append(measure(dev, path, label, a.server, a.runs, cfg))
        json.dump(runs, open(os.path.join(a.out, "perf.json"), "w"), indent=1)
    results = [combine([r for r in runs if r["label"] == label]) for label, _ in specs]
    md = table(results)
    open(os.path.join(a.out, "perf.md"), "w").write(md + "\n")
    print(md)


if __name__ == "__main__":
    main()
