# Trenord → GTFS-Realtime from ViaggiaTreno (prototype)

Trenord (Lombardy regional trains, ~2,400 runs a day) has a static GTFS in Transitous (`Lombardia-Trenord`, from dati.lombardia.it, CC-BY-4.0) but no public real-time feed. Publit therefore shows Trenord with timetable times only. ViaggiaTreno, the RFI/Trenitalia passenger information site, has per-stop actual times for Trenord trains. This service turns those into GTFS-RT TripUpdates that use Trenord's own GTFS `trip_id`s.

**Status: prototype, do not deploy publicly.** See "Access and licence" below.

## How the data lines up

Checked on 2026-11-28:

- Trenord GTFS `stop_id`s are RFI station codes (`S01700` Milano Centrale), the same codes ViaggiaTreno uses. One exception so far: Brescia is `S09999` in the GTFS and `S01717` at RFI (`STOP_ALIASES` in `convert.py`). Como Camerlata (`S09998`) is probably a second one.
- The train number is in `trip_short_name` (`RE_6 - 2625`). Train numbers repeat across the network (train 19 runs from Milano Cadorna and from Chiasso), so the lookup uses number + origin station + service day, which ViaggiaTreno also needs: `andamentoTreno/{origin}/{number}/{midnight Europe/Rome, ms}`.
- Train RE6 2625 Milano Centrale → Verona Porta Nuova: 11 of 11 stops matched (with the Brescia alias), planned times equal the GTFS.
- Ferrovienord lines (Milano Cadorna, Saronno, Malpensa) are in ViaggiaTreno too.
- ViaggiaTreno only answers for the current day. Yesterday's runs return `204` after midnight.

## Endpoints

| Path | Content |
| --- | --- |
| `/trip-updates.pb` | GTFS-RT TripUpdates (protobuf) |
| `/trip-updates.txt` | Same, human-readable |
| `/health` | JSON: active runs, polled, matched, unknown, errors |

Per stop the feed carries actual arrival/departure times once a train has passed. For the next stop it carries the train's current delay, which consumers such as MOTIS propagate downstream. Assumed from observed data and to be checked against a real case: `actualFermataType == 3` and `fermateSoppresse` mean skipped stops, `provvedimento == 1` means the train is cancelled.

## Load

At the morning peak about 440 Trenord runs are on the road. The poller makes one request at a time, at most `MAX_RPS` (default 1/s), and asks each run at most every `POLL_SECONDS` (180). At 1 request/s a run is refreshed every 7 to 8 minutes at peak, about 80,000 requests a day. That is a lot for an undocumented endpoint, which is another reason to ask first.

## Access and licence

- ViaggiaTreno has no published API, no terms for reuse and no licence. RFI's website terms allow saving content for personal, non-commercial use only.
- The endpoint rejects non-browser clients: on 2026-11-28 requests with this service's honest `User-Agent` (and Python's default) got `403`, the same URL with a browser `User-Agent` got data. This service does **not** pretend to be a browser and should not be changed to; working around that block would be evading an access control.
- So it only runs once Trenord or RFI grant access (an allow-listed client, a key, or better, an official GTFS-RT/SIRI feed on the Italian National Access Point, where Trenord already publishes NeTEx). Under the EU MMTIS regulation (2017/1926 as amended by 2024/490) real-time data of rail operators is due on the NAP, which is the argument to make when asking.

## Run and test

```bash
pip install -r requirements.txt
python -m unittest discover -s tests -v
python trenord_gtfsrt.py                        # :8080, needs access (see above)
python coverage_check.py trenord.zip 2026-12-01 # sample one day: matched stops, time agreement
```

## License

Code: MIT (repository license). Timetable: © Trenord, CC-BY-4.0 via dati.lombardia.it. Real-time data: © RFI/Trenitalia/Trenord, no licence granted yet.
