# Offline routing against the published GTFS schedules

Audit on 26 December 2026. The probes warn and do not hold back a country (decided on 2 January 2027): the remaining invalid answers are limits of file version 1, and last week's file has them as well. The audit builds disposable PUBLITOT v1 copies. All source archives come from the entries in [areas.json](../tools/offline/areas.json). The check uses no live route queries. It neither downloads nor modifies the public release.

## What was measured

For each country the independent Python reader loads the static GTFS archives from the builder's cache and verifies their hashes. It builds its own service calendars and a time-dependent Dijkstra search over individual calls. It does not import the pack builder or read its routing indexes. The harness verifies the candidate checksum, unpacks it and sends the same queries to Swift and Kotlin. Both command-line programs use the production OfflinePack and OfflineRouter. A second check matches every leg and every intermediate call against a consistent raw trip, day, order, passenger rights, line and trip names, arrival and departure. It checks transfers and the original deadline in **unrounded** seconds. Since v1 lacks trip IDs, any complete compatible chain of source trips is sufficient.

The primary outcome compares earliest arrival or latest departure in a single search. The page test also checks each alternative, including slower connections offered for fewer changes. A single invalid journey overrides all other outcomes for its query. It can be on a page even when the first result was correct.

- **Exact** includes the subset **Both empty**. Each measured file has one deliberately expired query.
- **Invalid** counts distinct queries with at least one invalid journey, once across both platforms and both search modes. **Missing** means a raw route exists but the native search returned no route.
- **Slower** includes an earlier departure than necessary for an arrive-by search. **Rounded** means a valid source journey achieved the optimum but its v1 endpoint was one to nine seconds early. A missed deadline or short change is always invalid.
- **Other** includes platform disagreements and results that beat the source optimum. Complete pages are compared again without the normal time limit if a page length differs.
- Times and memory are **Swift / Kotlin** on Linux. Times include stop lookup and routing and exclude startup, loading and JSON output. RSS is the larger of the two peak resident sets for a search batch and a page batch measured by GNU time, including the mapped timetable and runtime. It excludes Python and the builder. The p95 is the nearest-rank 95th percentile, the 19th of 20 ordered page measurements.

## Country results


**12,040 of 12,960 probes agreed exactly (92.90%).** The independent reference found a route for 11,507 probes. There were 1,453 agreed empty responses, 76 queries with invalid journeys, 26 missing connections, 94 worse answers and 724 valid rounding differences. The safety goal of zero invalid journeys was missed. Of the 76 failures, 68 violated a GTFS transfer rule, seven lost transfer time to rounding and one missed an arrival deadline.

Swift and Kotlin returned the same single-search results. Across both platforms the validator checked 24,936 search journeys and 5,656 page journeys. Each platform produced 65 invalid journey instances in searches and 34 on pages. These counts can include the same journey more than once. One of the 720 page samples (Germany) had different lengths under the wall-clock budget. The untimed replay was identical and both timed pages were subsets. The timed UI therefore has no guarantee of identical list length.

| Country | Probes | Exact | Both empty | Invalid | Missing | Slower | Rounded | Other | Search p95 ms | Page p95 ms | Peak RSS MiB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Albania | 360 | 216 | 24 | 2 | 0 | 19 | 123 | 0 | 0.2 / 2.0 | 1.2 / 20.5 | 22.6 / 126.0 |
| Austria | 360 | 355 | 40 | 1 | 0 | 0 | 4 | 0 | 6.2 / 18.0 | 32.1 / 120.1 | 67.1 / 334.2 |
| Belgium | 360 | 351 | 44 | 0 | 0 | 3 | 6 | 0 | 18.8 / 55.3 | 74.7 / 183.9 | 82.5 / 292.8 |
| Bulgaria | 360 | 352 | 29 | 1 | 0 | 1 | 6 | 0 | 1.3 / 6.4 | 5.9 / 62.9 | 25.3 / 252.5 |
| Switzerland | 360 | 359 | 36 | 1 | 0 | 0 | 0 | 0 | 9.8 / 28.6 | 51.3 / 148.3 | 85.8 / 339.3 |
| Cyprus | 360 | 360 | 30 | 0 | 0 | 0 | 0 | 0 | 1.0 / 7.4 | 3.2 / 52.1 | 25.1 / 237.0 |
| Czechia | 360 | 359 | 43 | 0 | 0 | 0 | 1 | 0 | 8.3 / 25.6 | 52.6 / 151.7 | 77.0 / 302.7 |
| Germany | 360 | 348 | 33 | 6 | 0 | 2 | 4 | 0 | 22.1 / 59.9 | 55.1 / 158.9 | 401.4 / 710.4 |
| Denmark | 360 | 350 | 36 | 10 | 0 | 0 | 0 | 0 | 4.2 / 10.5 | 24.2 / 87.5 | 41.1 / 272.1 |
| Estonia | 360 | 359 | 37 | 0 | 0 | 1 | 0 | 0 | 3.0 / 11.5 | 8.9 / 49.8 | 30.9 / 267.5 |
| Spain | 360 | 308 | 48 | 0 | 15 | 4 | 33 | 0 | 8.1 / 22.4 | 59.2 / 266.5 | 124.6 / 389.3 |
| Finland | 360 | 327 | 35 | 0 | 1 | 8 | 24 | 0 | 17.1 / 30.7 | 117.8 / 293.7 | 82.7 / 302.4 |
| France | 360 | 318 | 48 | 5 | 9 | 2 | 26 | 0 | 20.4 / 63.8 | 94.1 / 281.0 | 439.6 / 685.1 |
| United Kingdom | 360 | 346 | 37 | 2 | 0 | 2 | 10 | 0 | 17.4 / 36.5 | 172.3 / 353.0 | 407.7 / 684.7 |
| Greece | 360 | 245 | 22 | 1 | 0 | 9 | 105 | 0 | 0.9 / 5.3 | 4.5 / 24.9 | 24.3 / 217.4 |
| Croatia | 360 | 323 | 26 | 0 | 0 | 1 | 36 | 0 | 1.6 / 9.6 | 8.2 / 87.1 | 25.1 / 237.7 |
| Hungary | 360 | 354 | 42 | 0 | 0 | 0 | 6 | 0 | 4.0 / 7.8 | 13.4 / 73.8 | 31.8 / 260.6 |
| Ireland | 360 | 340 | 32 | 0 | 0 | 1 | 19 | 0 | 5.7 / 16.9 | 32.0 / 88.2 | 55.8 / 285.1 |
| Iceland | 360 | 360 | 56 | 0 | 0 | 0 | 0 | 0 | 0.4 / 4.1 | 1.7 / 28.5 | 22.5 / 125.5 |
| Italy | 360 | 306 | 41 | 0 | 0 | 9 | 45 | 0 | 4.9 / 17.0 | 59.3 / 54.5 | 113.9 / 369.6 |
| Lithuania | 360 | 359 | 31 | 0 | 0 | 0 | 1 | 0 | 2.8 / 9.1 | 15.9 / 118.9 | 28.2 / 260.1 |
| Luxembourg | 360 | 269 | 15 | 23 | 0 | 3 | 65 | 0 | 2.4 / 7.8 | 3.9 / 26.0 | 24.0 / 243.3 |
| Latvia | 360 | 354 | 69 | 0 | 1 | 0 | 5 | 0 | 2.3 / 7.6 | 4.3 / 31.1 | 26.9 / 255.2 |
| Monaco | 360 | 256 | 5 | 1 | 0 | 10 | 93 | 0 | 0.07 / 0.9 | 0.7 / 8.5 | 22.3 / 99.9 |
| Montenegro | 360 | 360 | 2 | 0 | 0 | 0 | 0 | 0 | 0.02 / 0.3 | 0.08 / 4.9 | 22.1 / 91.0 |
| Netherlands | 360 | 317 | 103 | 0 | 0 | 4 | 39 | 0 | 21.4 / 40.0 | 100.3 / 322.7 | 68.8 / 295.9 |
| Norway | 360 | 358 | 36 | 0 | 0 | 1 | 1 | 0 | 5.1 / 14.3 | 57.6 / 185.0 | 66.2 / 340.2 |
| Poland | 360 | 360 | 63 | 0 | 0 | 0 | 0 | 0 | 23.2 / 57.3 | 78.9 / 141.0 | 90.6 / 319.1 |
| Portugal | 360 | 344 | 34 | 0 | 0 | 2 | 14 | 0 | 6.9 / 19.0 | 11.4 / 120.3 | 47.3 / 276.1 |
| Romania | 360 | 360 | 67 | 0 | 0 | 0 | 0 | 0 | 2.0 / 7.2 | 3.4 / 41.7 | 28.4 / 250.4 |
| Serbia | 360 | 360 | 26 | 0 | 0 | 0 | 0 | 0 | 1.3 / 5.8 | 5.4 / 25.9 | 25.3 / 267.6 |
| Sweden | 360 | 337 | 35 | 23 | 0 | 0 | 0 | 0 | 6.3 / 16.3 | 70.6 / 143.4 | 61.5 / 296.4 |
| Slovenia | 360 | 360 | 21 | 0 | 0 | 0 | 0 | 0 | 2.4 / 8.5 | 6.5 / 41.6 | 25.6 / 258.3 |
| Slovakia | 360 | 290 | 16 | 0 | 0 | 12 | 58 | 0 | 1.2 / 6.8 | 4.7 / 44.4 | 23.9 / 206.6 |
| Türkiye | 360 | 360 | 159 | 0 | 0 | 0 | 0 | 0 | 0.05 / 1.2 | 0.2 / 7.4 | 23.8 / 201.2 |
| Ukraine | 360 | 360 | 32 | 0 | 0 | 0 | 0 | 0 | 1.5 / 5.7 | 5.5 / 27.8 | 33.0 / 269.9 |
| **Measured total** | **12960** | **12040** | **1453** | **76** | **26** | **94** | **724** | **0** | — | — | — |

The table uses the **latest completed measurement per area** for the 92 days starting 25 December 2026. All runs used the same seed and the first 20 page indices per area. Each row represents 360 probes shared by both platforms. Additional reruns do not inflate the totals.

| Run | Included in the table |
|---|---|
| [Initial pilot](https://github.com/elija-7580/Publit/actions/runs/51935811147) | No rows. Austria, Switzerland and Slovenia agreed exactly on 895 of 900 probes. Two invalid transfers and three rounding differences were found. |
| [First 36 areas](https://github.com/elija-7580/Publit/actions/runs/51939533377) | Baseline only. 11,852 exact, 75 invalid, 224 missing, 102 slower and 707 rounded. |
| [Second 36 areas](https://github.com/elija-7580/Publit/actions/runs/51945562232) | 28 rows from `15fd25c`. Changed stop-ID matching reduced missing routes to 83 across all 36 areas. |
| [Targeted network checks](https://github.com/elija-7580/Publit/actions/runs/51953243651) | Belgium, Estonia, Finland, France and Latvia from `5a83a09`. Tests covered whole-feed deduplication and the walking limit. |
| [Long service days](https://github.com/elija-7580/Publit/actions/runs/51956286183) | Spain from `452c152`. Also tested Germany and the UK. These files had observed service spans exceeding two days. |
| [Final-round pruning](https://github.com/elija-7580/Publit/actions/runs/51959221784) | Germany and the UK from `367a28a` after restricting the last ride to patterns that serve a target. |

The full matrix was not repeated after the final service-span and search pruning changes. The table therefore records the tested revisions, with no claim that all 36 rows ran on one commit. Rebuilds can retrieve newer provider files. Changes in totals are comparisons of observations. Known failure classes have separate small regression cases.

On the [first full run](https://github.com/elija-7580/Publit/actions/runs/51939533377), 224 probes were missing. Preserving distinct raw stop IDs brought this down to 83. Keeping partially overlapping networks and accounting for longer service-day spill brought it down to 26. Finland went from 97 to one missing, the UK from 32 to zero, France from 53 to nine, and Germany from 20 to zero. A larger search space also exposed an additional invalid change in Germany, with 90 seconds available for a 120-second rule. The gate checks the validity of individual journeys regardless of aggregate accuracy.

## German runtime and memory

After the long-service fix, one Kotlin page took 3.066 seconds. Restricting the final round to patterns serving a target preserved the outcomes in the two rechecked countries. The table shows observations on separate Linux runners, so the change in time also reflects runner variation.

| German measurement | Swift before | Swift after | Kotlin before | Kotlin after |
|---|---:|---:|---:|---:|
| Search p95, ms | 73.8 | 22.1 | 142.9 | 59.9 |
| Page p95, ms | 117.9 | 55.1 | 245.5 | 158.9 |
| Slowest of 20 pages, s | 2.279 | 1.358 | 3.066 | 1.534 |
| Peak RSS, MiB | 401.3 | 401.4 | 695.1 | 710.4 |

None of the latest measured pages exceeded three seconds on Linux. For an **illustrative older-phone estimate**, multiplying elapsed time by three gives a German page p95 of about 0.17 / 0.48 seconds and worst samples of 4.07 / 4.60 seconds. This is a sensitivity calculation without device calibration. It shows why the time budget can still be exceeded. JVM RSS includes runtime heap and mapped pages. It cannot predict an Android or iOS memory limit. In the follow-up builds Germany was 49.7 MB compressed and 201.8 MB uncompressed. France was larger uncompressed at 222.0 MB. Keeping additional trips also increased Finland from 28.1 to 34.7 MB uncompressed.

## What the discrepancies mean

Each row below partitions the **Invalid**, **Missing** and **Slower** columns. It omits agreements and harmless endpoint rounding. A missing exact ID is reported directly. For other missing or worse answers, the checker changes only the clock precision, the neighbour limit, or both in a diagnostic copy of the raw graph. Reproducing a result this way shows that the constraint is sufficient to explain it. Validation always uses the original GTFS graph.

- **Minimum or ban** covers a transfer which no matching source trip pair permits. Austria offered 330 seconds for a walk requiring 480. Switzerland offered 120 instead of 360. Sweden included a change at the same stop with 420 seconds available and 1,200 required.
- **Unsafe rounding** covers short changes and missed arrival deadlines. **Quantization** counts missing or slower optima reproduced with the v1 clock. A trip's first departure remains exact. Its relative times are stored in complete ten-second units.
- **Missing ID** covers feed-specific stop identifiers absent from the candidate. A completely redundant feed can still lose its identifier. **Walk cap** covers losses reproduced by the limited transfer graph. The two **Open** columns are residuals.
- **Release decision.** v1 does not encode arbitrary minimum change times, prohibitions, or exact second offsets. A global safety margin would hide legitimate changes and still miss longer operator rules. No format change was made. A parallel version would need to retain v1 availability for installed applications.

| Country | Minimum or ban | Unsafe rounding | Missing ID | Quantization | Walk cap | Cap + quantization | Open missing | Open slower |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Albania | 0 | 2 | 0 | 19 | 0 | 0 | 0 | 0 |
| Austria | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Belgium | 0 | 0 | 0 | 1 | 2 | 0 | 0 | 0 |
| Bulgaria | 1 | 0 | 0 | 1 | 0 | 0 | 0 | 0 |
| Switzerland | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Germany | 6 | 0 | 0 | 2 | 0 | 0 | 0 | 0 |
| Denmark | 10 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Estonia | 0 | 0 | 0 | 0 | 1 | 0 | 0 | 0 |
| Spain | 0 | 0 | 15 | 4 | 0 | 0 | 0 | 0 |
| Finland | 0 | 0 | 0 | 6 | 3 | 0 | 0 | 0 |
| France | 5 | 0 | 9 | 2 | 0 | 0 | 0 | 0 |
| United Kingdom | 0 | 2 | 0 | 1 | 1 | 0 | 0 | 0 |
| Greece | 0 | 1 | 0 | 9 | 0 | 0 | 0 | 0 |
| Croatia | 0 | 0 | 0 | 1 | 0 | 0 | 0 | 0 |
| Ireland | 0 | 0 | 0 | 1 | 0 | 0 | 0 | 0 |
| Italy | 0 | 0 | 0 | 9 | 0 | 0 | 0 | 0 |
| Luxembourg | 21 | 2 | 0 | 3 | 0 | 0 | 0 | 0 |
| Latvia | 0 | 0 | 0 | 0 | 1 | 0 | 0 | 0 |
| Monaco | 0 | 1 | 0 | 10 | 0 | 0 | 0 | 0 |
| Netherlands | 0 | 0 | 0 | 4 | 0 | 0 | 0 | 0 |
| Norway | 0 | 0 | 0 | 1 | 0 | 0 | 0 | 0 |
| Portugal | 0 | 0 | 0 | 2 | 0 | 0 | 0 | 0 |
| Sweden | 23 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Slovakia | 0 | 0 | 0 | 12 | 0 | 0 | 0 | 0 |
| **Total** | **68** | **8** | **24** | **88** | **8** | **0** | **0** | **0** |

The 24 absent IDs were in Spain (15) and France (9). The transfer cap accounted for one missing route each in Finland and Latvia and six slower answers. The remaining 88 slower answers were reproduced by changing clock precision alone.

## Changes exercised

- Both routers now consider overlapping operating days, 48-, 72- and 120-hour calls and overtaking between days. They handle a tied boarding time, a gap in service and the last overnight journey before expiry. The searches reserve the same 60-second minimum inter-stop walk as the itinerary renderer. Refresh rejects a broken chain, an inactive service or an unusable boarding or exit.
- The builder computes agency offsets on each date, separates service masks at offset changes, handles exact frequencies and excludes unscheduled templates and phone-only pickup or drop-off. It rejects ambiguous sequences and backwards times. Untimed intermediate calls are through-only.
- Transfer edges cross the old grid boundary and work in both directions. Duplicate detection checks intermediate calls, raw stop identity, times, service dates and passenger rights. Only an entirely redundant feed covered by a single retained provider can disappear. A regional and national label can still identify one train.
- The routers derive previous service days from the latest arrival in the file. They reuse labels, skip boardings which cannot improve the answer, restrict the final round to services calling at a target and reserve time for the estimated cost of a new list iteration. The budget is checked between complete iterations. The first expensive iteration can still overrun.
- The original binary fixture stays unchanged. Regression checks cover both production readers and routers on 30 hand-calculated routes in two packs. All 12 builder tests and 9 validation tests passed. Negative controls include a change with only 119 of 120 seconds available, a seven-second late arrival and identical wrong answers on both platforms.

## Clock change and holiday follow-up

The main window ends before the spring clock change. A [separate run](https://github.com/elija-7580/Publit/actions/runs/51946030131) used the same raw-source approach for 22 March to 4 April 2027, including Easter Monday. It selected 74 probes for the clock change day and 69 for calendar exceptions. There were 1,079 exact results including 95 empty pairs and one valid rounding difference in Austria. No invalid, missing or slower journey was observed. This run used the earlier builder at `d1b4af9` and sampled pages across the batch. It is separate from the totals above.

| Country | Probes | Exact | Both empty | Invalid | Missing | Slower | Rounded | Other | Search p95 ms | Page p95 ms | Peak RSS MiB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Austria | 360 | 359 | 35 | 0 | 0 | 0 | 1 | 0 | 4.8 / 13.7 | 46.8 / 206.9 | 61.6 / 299.3 |
| Switzerland | 360 | 360 | 33 | 0 | 0 | 0 | 0 | 0 | 10.4 / 33.1 | 60.3 / 316.0 | 73.8 / 296.3 |
| Slovenia | 360 | 360 | 27 | 0 | 0 | 0 | 0 | 0 | 3.4 / 16.7 | 17.7 / 82.6 | 25.4 / 262.1 |
| **Measured total** | **1080** | **1079** | **95** | **0** | **0** | **0** | **1** | **0** | — | — | — |

## Unavailable inputs

All 36 areas yielded results. The following configured inputs were unavailable or rejected in the main window. The independent reader checked only the inputs actually used by each successful build.

- Switzerland lacked `ch_opentransportdataswiss26`. The 2027 edition was present.
- France had two download failures, `fr_arrets-horaires-et-parcours-theoriques-des-bus-du-reseau-des-own` and `fr_navettes-stations-hiver-2025-2026-reseau-vai-own`. The runner could not resolve the time zone supplied by `fr_agence-agglobus--83304`. The CSV reader rejected `fr_tiva-urbain-reseau-urbain-a-vire-intercom-de-la-vire-au-noir-own`.
- Romania had no match for `ro_Alba-Iulia-Velocity`, `ro_BikeCity-Campia-Turzii`, `ro_Dej-Velo-City`, `ro_Hunedoara-public-bike-system`, `ro_Moinesti-public-bike-system`, `ro_Sibiu-BikeCity-gbfs-sibiu-bikecity`, `ro_Slatina-Velo-City`, `ro_Slobozia-Bike-City`, `ro_Sântana-Velo`, `ro_Targu-Mures` or `ro_Topoloveni-Bike`.

The raw reader recorded 48 feed instances without service in the window, 3,043 inexact or invalid frequency windows, 381 trips without enough timed endpoints and 19 incomplete or nonmonotone trips. These counts are summed across area builds and can include a feed more than once. None of the 36 configured areas used the NeTEx or CIF converter on this revision.

## Scope and reproducibility

Use the [local commands](offline-timetables.md#independent-checks-on-linux) or run **Offline oracle** with a list of areas. Use seed `20261226`, 360 probes and 20 page samples per country. Use `--first-pages` with `compare.py` for the table’s original page indices. The current default spreads page probes across the entire batch. The same seed requires the same archives, order, service dates and sampler to recreate an individual probe. The jobs retain aggregate JSON and discrepancy indices for 14 days. They do not upload source archives. An updated feed can change both the probes and the answers.

- The stratified test mix does not estimate passenger error rates. Urban and rural use stop activity as a proxy, long distance uses at least 80 km between endpoints. The generator samples loops, repeated stops, restricted calls, overnight service, last departures, calendar exceptions, changes, arbitrary pairs and expired files where available. Categories describe the selection process. A blocked or transfer probe can have a different valid alternative.
- Border probes use different stop time zones on an international route in one file. This misses same-zone borders. The hand-checked fixture also covers England to France, UTC agency time, a clock change, Easter Monday, 48-hour calls and the final overnight service. The apps cannot combine two separate downloads into one itinerary.
- These tests use **exact feed-qualified stop IDs**. Passenger searches may recover additional matches through nearby stops and parent stations. A missing ID measures information loss in the file. A search by town name might still work. There is no street graph or physical verification of walking routes.
- The search comparison covers service dates from at least two days before to one day after the local query date, bounded by the file. Production list searches may try further days after a gap. The follow-up reference derives a longer lookback for longer trips. The apps cache the span from each pattern’s last arrival.
- The reference considers all eligible walking pairs within 500 m and siblings within 2 km. The file limits ordinary neighbours to the nearest 24 in either direction. The reference accounts for unconditional stop and parent rules. With trip- or route-specific exceptions the optimum can be optimistic. The separate journey check applies those rules to the actual vehicle pair. No assertion here establishes optimality for every possible query.
- Twenty entries in `areas.json` are already classified as partial. National coverage means the configured scheduled services available on the test dates. Unscheduled headways, ambiguous times, live disruptions, address access, UI, device memory pressure and physical phone performance are outside this experiment.

## Publication check

The [weekly workflow](../.github/workflows/offline-timetables.yml) runs the fixture, building and validation tests and compiles both runners once. A failure there stops publication. It then checks 32 queries and five pages on each new candidate against the input archives. Invalid journeys, platform disagreement, a better-than-reference result, an empty page despite a search hit, no useful coverage and execution errors give a warning in the run, and the report is kept for seven days. The country is published anyway. A country whose build fails keeps last week's edition. Publication only runs on main. A small sample may miss a rare error. Missing and slower routes are reported separately and give no warning by themselves.

The [standalone workflow](../.github/workflows/offline-oracle.yml) is read-only. No publishing job was run for these measurements.

### Probe coverage in the main window

The 12,960 probes included 5,397 arrive-by requests. The following selection labels partition the batch.

| Urban | Rural | Long | Border | After midnight (24+) | Night | Restricted call | Repeated stop |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1,013 | 991 | 988 | 815 | 1,006 | 1,049 | 818 | 967 |

| Walk | Same stop | Exception | Last departure | Last train | Random | Arbitrary pair | Expired |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 844 | 164 | 952 | 1,035 | 119 | 1,084 | 1,079 | 36 |
