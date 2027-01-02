<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich -->

# Delays reported by riders (concept, issue #431)

**Status: proposal. Nothing is live, and no app contains this.** A tested prototype of the server part exists in the
private server repository. It goes live only after the owner has settled the [decisions](#decisions-for-the-owner) below.

Many operators publish no live times. Riders on such a train know it is late; the people waiting at the next stop do
not. This lets riders say so with two taps, and shows it to others once several riders agree.

"I'm still on board" already exists and stays on the phone. This concept adds only the shared part.

## Rules

1. **The operator always wins.** As soon as there is a live time or a cancellation for a ride, from the timetable
   server or from an operator source the app reads itself, rider reports for it are refused, deleted and hidden. The
   server checks shown rides again every 2 to 4 minutes and hides them after 6 minutes without an answer.
2. **Information only.** A rider report never changes a route, a transfer check, an alarm or a departure time, and it
   never marks a ride as cancelled. It is one extra line, labelled "reported by riders".
3. **Nobody is believed alone.** One report is never shown.
4. **Nothing is sent without a tap.** No automatic reports from location or from "still on board".
5. **No account, no location, no device ID, no free text.**

## Data model

What the app sends:

| Field | Content |
|---|---|
| `tripId` | The ride, as the timetable names it. It starts with the service day, so the day is not a separate field |
| `stopId` | The stop the rider is at or will reach next |
| `delay` | One of 0, 5, 10, 15, 20, 30, 45, 60: the lower bound in minutes. 60 means "60 or more", 0 means "on time" |
| `reason` | Optional: `vehicle`, `track_or_signal`, `traffic`, `weather`, `waiting_for_connection`, `boarding`, `other` |

Unknown fields are refused, so an app cannot send more by mistake. There is deliberately no reason for accidents,
police or medical emergencies: those are about people, and a wrong report would do harm. "On time" is never shown; it
only counts against a reported delay.

What the server keeps, in memory only, for at most 60 minutes per report: ride, delay, reason, time of receipt, a keyed
hash of the sender's network, and whether it was IPv4 or IPv6. The stop is used for the check and then dropped.

## Privacy

- **The stop is a rough location.** The report says "someone is on this ride near this stop". It is not stored and not
  passed on, but it does reach the server, together with the IP address. The privacy text must say so.
- **IP addresses** are needed for the limits and for telling reports apart. They are never written to disk or logged by
  the service. In memory there are only keyed hashes (HMAC) of the address range:
  - for confirmation, with a random key per ride, deleted with the ride. Reports for two rides cannot be linked;
  - for the rate limit, with a random key that is replaced every 10 minutes.
- These hashes are still **pseudonymous personal data** while they exist, because whoever holds the key could test all
  addresses. They are not anonymous, and we should not call them that.
- **Reading reveals no ride.** The app loads the list of all confirmed rides and looks for its own on the phone. The
  server sees that an app asked, not what for. If the list grows too long it can be split by country or feed.
- **The timetable server** (Transitous) receives the trip ID from our server, without anything about the sender.
- **The list shows** the delay, a reason, "3+", "5+" or "10+" riders and a time in 5-minute steps, never single reports.
- A restart deletes everything. There are no backups and no statistics.

### GDPR points the owner must settle

This is a technical view, not legal advice.

1. **Controller and legal basis.** Suggested: legitimate interest (Art. 6(1)(f)) with a short written balancing test.
   Sending needs a deliberate tap, but that tap is not automatically a valid consent.
2. **Privacy policy** and a short notice before the first report: what is sent, the IP address, 60 minutes, who hosts it.
   "No tracking" stays true. "Your data never leaves the phone" would not be, wherever we say something like it.
3. **Store declarations.** Check Apple's privacy label and Google's data safety form before the app part ships.
4. **Hosting.** Data processing agreement with the host; the reverse proxy and firewall must not log these paths.
5. **Record of processing**, and a documented decision whether an impact assessment is needed. Small scope and short
   storage speak against it, but that has to be assessed, not assumed.
6. **Rights of access and deletion.** We cannot find one person's reports. Say so (Art. 11) and point to the expiry.

## Protection against abuse

| Measure | Value in the prototype |
|---|---|
| Independent confirmations | Reports from at least 3 different networks (IPv4 /24, IPv6 /48) with the same or the neighbouring delay. IPv4 and IPv6 are counted apart, because one phone often has both; only the larger number counts |
| Contradiction | The agreeing reports must be at least twice as many as those saying something else within the same 20 minutes. Here every report counts: when in doubt, nothing is shown |
| Same network again | Replaces its earlier report; never counts twice |
| Shown delay | The lower middle of the agreeing reports: rather too little than too much |
| Reason | Only if at least 3 reports and more than half of the agreeing ones name the same |
| Plausibility | The ride and stop must exist, and the vehicle must be able to be there now with that delay (± 15 minutes). Forecasts are refused |
| Maximum delay | The top step counts up to 120 minutes; later reports are refused |
| Rate limit | 12 reports per connection (IPv4 address, IPv6 /64) and 60 per network in 10 minutes |
| Timetable lookups | 30 per minute for new reports and 20 for checking shown rides; answers kept for 2 to 3 minutes. This spares a free service |
| Shown rides | At most 80 at a time, as many as can be checked again in time. A shown ride keeps its place, others wait |
| Memory | Limited number of rides and reports; unconfirmed rides make room first |
| Web pages | Cannot make their visitors send reports (JSON only, no cross-site permission) |

### What anonymous reports cannot prevent

- **A determined person can fake a delay.** Mobile data, home Wi-Fi and a VPN are already three networks. The same
  person can hide a true report by contradicting it. The rules make this tedious, not impossible. That is why a
  report may never influence routing or hide a ride.
- **One phone may be enough.** Mobile providers often hand out an address from another range after reconnecting. We
  have not measured how often; it should be tested with the large providers before a trial.
- **Honest riders are undercounted.** Everyone on the train's Wi-Fi, and often many customers of one mobile provider,
  count as one. Some true delays will not be shown.
- **Few users means few confirmations.** Outside busy lines this will often show nothing. We cannot tell how often
  before trying it.
- **Someone can learn that a ride was just reported.** A very fast answer to a probe suggests that the ride was looked
  up in the last minutes, though not by whom.
- **An attacker with many networks can block new reports** by using up the lookup budget, the table of the rate limiter
  or the 80 places. On a bad day, 80 real rides would fill the places too; more needs our own timetable server. Trip planning is not affected.
- **One train can have several trip IDs** when several feeds contain it. Reports under different IDs do not add up yet.
- **The server cannot see every operator source** the app uses itself. Rule 1 therefore also has to hold in the app.

## API

Base path `/rider-reports`. JSON only, no cookies, no authentication, no CORS.

### `POST /v1/reports`

```json
{ "tripId": "20270102_18:14_at-Example_1.T2.22", "stopId": "at_49:1349", "delay": 10, "reason": "weather" }
```

`202 {"status":"accepted"}`, always the same: the answer does not reveal whether others reported too.
Errors have the form `{"error":"<code>"}`:

| Status | Codes | App |
|---|---|---|
| 400, 413, 415, 422 | `json`, `body`, `too_large`, `content_type`, `unknown_field`, `tripId`, `stopId`, `delay`, `reason` | A bug in the app; do not retry |
| 404 | `unknown_trip` | "This ride can't be reported" |
| 409 | `operator_live`, `cancelled` | Reload the ride; the operator has news |
| 422 | `implausible` | "This doesn't match the timetable" |
| 429 | `slow_down` | Wait for `Retry-After` |
| 503 | `timetable_unavailable`, `full` | "Not possible right now"; no automatic retry |

### `GET /v1/confirmed`

```json
{ "generatedAt": "2027-01-02T17:30:00.000Z",
  "rides": [ { "tripId": "20270102_18:14_at-Example_1.T2.22", "serviceDay": "2027-01-02", "delay": 10,
               "reason": null, "reports": 3, "updatedAt": "2027-01-02T17:25:00.000Z" } ] }
```

`reports` is 3, 5 or 10 and means "at least". Apps ignore unknown fields and unknown reasons. Changes that break this
get a new version in the path.

### When something fails

- **Service down, slow or answering nonsense:** the app shows no rider reports and no error. Everything else works as
  before. A list older than 5 minutes is not shown.
- **Timetable server down:** no new reports are accepted, because they cannot be checked. Shown ones disappear after
  6 minutes, because the operator might have news by then.
- **Restart:** all reports are gone and riders can report again.
- **Turning it off:** stop the service. The app needs no update.

## Follow-up in the apps (not part of this stage)

The same on iPhone and Android, built from the shared blocks in `docs/design/README.md`:

- **Reporting:** in the live trip, next to "still on board", only if the ride has no live times, is running now and has
  a trip ID from the online timetable. A short sheet: delay, optional reason, send. The notice from the GDPR section
  appears before the first report. The app fills in the stop from the timetable, not from the location.
- **Reading:** load the list at most once a minute, only while a ride without live times is on screen. Settings get a
  switch for the whole feature.
- **Showing:** "About 10 min late, reported by 3+ riders" with the time, in a style different from operator live times.
  Never mixed into the departure time. Hidden as soon as any operator source has live data.
- **Keep apart in code:** a separate type, not a field of the real-time model, so that routing, alarms, transfer checks,
  widgets, the watch and delay statistics cannot use it by accident. Tests must prove rule 1 and rule 2.
- **Also needed:** texts in all app languages, VoiceOver and TalkBack labels, `docs/FUNKTIONEN.md`, "What's new".

Crowding, air conditioning, lifts and wrong stop information were also asked for in #431. They need other rules (a
broken lift lasts days, not an hour) and should wait until delays have proven useful.

## Decisions for the owner

| # | Question | Recommendation |
|---|---|---|
| 1 | Do we want this at all, given that it can be faked and may often show nothing? | Yes, as a limited trial in one region with many riders and no live times. Stop it if few reports get confirmed or wrong ones appear |
| 2 | Who settles the GDPR points, and when? | Before any deployment, ideally with legal advice |
| 3 | How many confirmations? | 3 networks, to be reviewed once the test with mobile providers is done. 2 is too easy to fake, 5 would show almost nothing at first |
| 4 | How long are reports kept? | 60 minutes, in memory only |
| 5 | Reason codes as listed, without accidents and police? | Yes |
| 6 | Require app attestation (App Attest, Play Integrity)? | No. It would tie reports to Apple and Google and shut out the Google-free Android app |
| 7 | May our server ask Transitous for each reported ride? | Ask them first; otherwise use our own timetable server |
| 8 | Publish the server code? | Yes, under AGPL like the app, so that the privacy promises can be checked |
| 9 | Where does it run? | One small process in the EU behind the existing reverse proxy, without logs for these paths |
| 10 | On by default? | Showing: yes, with a switch. Reporting: only ever by tapping |
