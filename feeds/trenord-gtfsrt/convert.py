"""ViaggiaTreno `andamentoTreno` JSON + a Trenord GTFS run -> one GTFS-RT TripUpdate.

Field meanings below are taken from observed responses (Nov 2026), not from documentation,
because ViaggiaTreno has none:
- per stop: `arrivo_teorico` / `partenza_teorica` (planned, epoch ms), `arrivoReale` /
  `partenzaReale` (actual, epoch ms, null until the train has passed), `id` (RFI code `S01700`).
- per train: `ritardo` (current delay in minutes), `nonPartito`, `fermateSoppresse` (list).
- Assumptions: `actualFermataType == 3` and stops in `fermateSoppresse` are skipped stops;
  `provvedimento == 1` means the whole train is cancelled. Check these against a real
  cancellation before relying on them.
"""
from __future__ import annotations

from google.transit import gtfs_realtime_pb2 as rt

from timetable import Run

# RFI station code (ViaggiaTreno) -> Trenord GTFS stop_id where the two differ.
# Brescia: seen on train 2625 on 2026-11-28. Como Camerlata (GTFS S09998) is likely another one.
STOP_ALIASES = {"S01717": "S09999"}
SKIPPED_STOP_TYPE = 3
TRAIN_CANCELLED = 1
SRT = rt.TripUpdate.StopTimeUpdate


def _seconds(ms) -> int | None:
    return int(ms) // 1000 if ms else None


def _set_event(event: rt.TripUpdate.StopTimeEvent, planned_ms, actual_ms) -> bool:
    actual, planned = _seconds(actual_ms), _seconds(planned_ms)
    if actual is None:
        return False
    event.time = actual
    if planned is not None:
        event.delay = actual - planned
    return True


def _match_sequences(run: Run, stops: list[dict]) -> list[tuple[dict, int]]:
    """Pair ViaggiaTreno stops with GTFS stop_sequence, in order (a station may appear twice)."""
    pairs, cursor = [], 0
    for stop in stops:
        gtfs_id = STOP_ALIASES.get(stop.get("id"), stop.get("id"))
        for i in range(cursor, len(run.stops)):
            if run.stops[i].stop_id == gtfs_id:
                pairs.append(({**stop, "id": gtfs_id}, run.stops[i].stop_sequence))
                cursor = i + 1
                break
    return pairs


def _add_observed_stops(tu: rt.TripUpdate, pairs, skipped: set[str]) -> dict | None:
    """Stop updates for stops already passed or skipped; returns the first upcoming stop."""
    upcoming = None
    for stop, sequence in pairs:
        is_skipped = stop.get("actualFermataType") == SKIPPED_STOP_TYPE or stop.get("id") in skipped
        stu = SRT(stop_sequence=sequence, stop_id=stop["id"])
        if is_skipped:
            stu.schedule_relationship = SRT.SKIPPED
            tu.stop_time_update.append(stu)
            continue
        has_arr = _set_event(stu.arrival, stop.get("arrivo_teorico"), stop.get("arrivoReale"))
        has_dep = _set_event(stu.departure, stop.get("partenza_teorica"), stop.get("partenzaReale"))
        if not has_arr:
            stu.ClearField("arrival")
        if not has_dep:
            stu.ClearField("departure")
        if has_arr or has_dep:
            tu.stop_time_update.append(stu)
        elif upcoming is None:
            upcoming = {"stop": stop, "sequence": sequence}
    return upcoming


def trip_update(run: Run, train: dict, now: int) -> rt.FeedEntity | None:
    """None when ViaggiaTreno has nothing useful yet (train not departed, no delay)."""
    entity = rt.FeedEntity(id=f"{run.trip_id}:{run.service_date:%Y%m%d}")
    tu = entity.trip_update
    tu.trip.trip_id = run.trip_id
    tu.trip.start_date = run.service_date.strftime("%Y%m%d")
    tu.timestamp = _seconds(train.get("oraUltimoRilevamento")) or now

    if train.get("provvedimento") == TRAIN_CANCELLED:
        tu.trip.schedule_relationship = rt.TripDescriptor.CANCELED
        return entity

    pairs = _match_sequences(run, train.get("fermate") or [])
    skipped = {STOP_ALIASES.get(str(s), str(s)) for s in train.get("fermateSoppresse") or []}
    upcoming = _add_observed_stops(tu, pairs, skipped)

    # Forecast for the next stop from the train-level delay; consumers propagate it downstream.
    delay_min = train.get("ritardo")
    if upcoming is not None and isinstance(delay_min, int) and not train.get("nonPartito"):
        stu = tu.stop_time_update.add(stop_sequence=upcoming["sequence"], stop_id=upcoming["stop"]["id"])
        stu.arrival.delay = delay_min * 60
        stu.departure.delay = delay_min * 60

    tu.stop_time_update.sort(key=lambda s: s.stop_sequence)
    return entity if tu.stop_time_update else None
