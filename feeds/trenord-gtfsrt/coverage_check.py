#!/usr/bin/env python3
"""How well does ViaggiaTreno line up with Trenord's GTFS for one service day?

  python coverage_check.py path/to/trenord-gtfs.zip 2026-11-28 --sample 60

Picks a random sample of that day's train runs, asks ViaggiaTreno once per run (1 request/s)
and reports: known to ViaggiaTreno, share of GTFS stops matched, and planned-time agreement.
"""
from __future__ import annotations

import argparse
import datetime as dt
import random
import statistics
import time

from timetable import Timetable
from trenord_gtfsrt import fetch_train, midnight


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("gtfs_zip")
    p.add_argument("day", type=dt.date.fromisoformat)
    p.add_argument("--sample", type=int, default=60)
    args = p.parse_args()

    runs = Timetable.from_zip(open(args.gtfs_zip, "rb").read()).runs_on(args.day)
    sample = random.Random(1).sample(runs, min(args.sample, len(runs)))
    base = midnight(args.day).timestamp()
    known, stop_share, time_diffs, with_actuals = 0, [], [], 0
    for run in sample:
        train = fetch_train(run)
        time.sleep(1)
        if not train:
            print(f"unknown  {run.train_number:>6} from {run.origin}")
            continue
        known += 1
        planned = {s["id"]: s.get("partenza_teorica") or s.get("arrivo_teorico") for s in train.get("fermate") or []}
        matched = [s for s in run.stops if s.stop_id in planned]
        stop_share.append(len(matched) / len(run.stops))
        for s in matched:
            if planned[s.stop_id]:
                time_diffs.append(abs(planned[s.stop_id] / 1000 - base - s.departure_s))
        if any(s.get("partenzaReale") or s.get("arrivoReale") for s in train.get("fermate") or []):
            with_actuals += 1

    print(f"\nruns on {args.day}: {len(runs)}, sampled {len(sample)}")
    print(f"known to ViaggiaTreno: {known}/{len(sample)}")
    print(f"with actual times:     {with_actuals}/{len(sample)}")
    if stop_share:
        print(f"GTFS stops matched:    median {statistics.median(stop_share):.0%}, min {min(stop_share):.0%}")
    if time_diffs:
        within = sum(d <= 60 for d in time_diffs) / len(time_diffs)
        print(f"planned time within 1 min of GTFS: {within:.0%} of {len(time_diffs)} stops")


if __name__ == "__main__":
    main()
