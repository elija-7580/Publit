# Publit for Android

**One app for local and long-distance public transport across Europe.** The Android version of
[Publit](https://github.com/elija-7580/Publit), in the same repository as the iOS app: free, open source, no ads, no tracking.
Website: [publit.eu](https://publit.eu) · Downloads: [Google Play test](https://play.google.com/apps/testing/io.github.elija7580.publit),
[GitHub Releases](https://github.com/elija-7580/Publit/releases).

![Android 8+](https://img.shields.io/badge/Android-8.0%2B%20(API%2026)-black)
![target 36](https://img.shields.io/badge/targetSdk-36-black)
![Kotlin](https://img.shields.io/badge/Kotlin-Jetpack%20Compose-7F52FF)
[![License: AGPL-3.0-only](https://img.shields.io/badge/license-AGPL--3.0--only-blue)](LICENSE)

## What this is

A native Kotlin + Jetpack Compose app, ported feature by feature from the iOS app (Swift is the reference,
same screens, same design, same 15 languages). Since 06.12.2026 the code lives here in
`android/` (before: repository Publit-Android, branch `native-android`, folder `android-native/`):

| Folder | What |
| --- | --- |
| `app/` | Phone app: `core/` (strings, formatting, geo), `data/` (models, the TransitGraph client, routing logic, boards), `ui/` (screens), `tickets/`, `watch/`, widgets |
| `wear/` | Wear OS app (nearby departures, live trip and map from the phone over Bluetooth LE) |
| `tools/` | Build helpers (strings from the iOS catalog, release notes) |
| Google Wallet signer | Optional signing service for Google Wallet export; server code, kept in the private Publit-core |
| `../fastlane/metadata/android/` | Store texts and screenshots (Google Play) |
| `../ios/Sources/` | The iOS app (reference for every feature) and the shared string catalog `ios/Sources/Shared/Localizable.xcstrings` |

Porting status and architecture rules: [PORTING.md](PORTING.md).

## Google Play services

The phone app may use Google Play services (Play Integrity, the fused location provider). Google Play is the one
release path: `.github/workflows/play-release.yml`. Older notes about a build without Google services are in
[docs/android/ANDROID_OHNE_GOOGLE.md](../docs/android/ANDROID_OHNE_GOOGLE.md) and no longer apply.

## Building

CI builds and tests every pull request that touches `android/` (`.github/workflows/android.yml`).
Locally (JDK 21, Android SDK):

```sh
python3 android/tools/strings.py ios/Sources/Shared/Localizable.xcstrings android/app/src/main/assets/strings
cd android && gradle :app:assembleDebug :app:testDebugUnitTest
```

Release builds take the upload key from the environment (`PUBLIT_UPLOAD_KEYSTORE`, `PUBLIT_UPLOAD_PASSWORD`);
a tag `android-vX.Y.Z` starts `.github/workflows/play-release.yml`, the one release path.
`android/app/publit-test.jks` (password `publit-test`) is a deliberately public **test key** for CI builds
only; it signs nothing that is distributed. Store release steps: [docs/android/PLAY_RELEASE.md](../docs/android/PLAY_RELEASE.md).

## Data and privacy

Publit is a client of two servers only: our map (TransitGraphAPI: routing, stations, boards, live data) and
our business API (SherlaneAPI: accounts, fares, journeys, tickets, the shop). It calls no other server, and the
watch calls none. Map tiles come from [OpenFreeMap](https://openfreemap.org), in our map page. Sources and
credits: the data-sources page of the map. Map data © OpenStreetMap contributors. No ads and no tracking.
Privacy policy: [publit.eu/privacy](https://publit.eu/privacy).

## License

Publit for Android is licensed under the GNU Affero General Public License, version 3 only
(`AGPL-3.0-only`, [LICENSE](../LICENSE), [LICENSING.md](../LICENSING.md)). The name and logo are not licensed
([TRADEMARKS.md](../TRADEMARKS.md)). Parts derived from the earlier iOS app keep their
notice ([upstream/LICENSE](upstream/LICENSE)).
