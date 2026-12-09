# Publit for Android

**One app for local and long-distance public transport across Europe.** The Android version of
[Publit](https://github.com/elija-7580/Publit), in the same repository as the iOS app: free, open source, no ads, no tracking.
Website: [publit.eu](https://publit.eu) · Downloads: [Google Play test](https://play.google.com/apps/testing/io.github.elija7580.publit),
[GitHub Releases](https://github.com/elija-7580/Publit/releases) (also for Obtainium).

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
| `app/` | Phone app: `core/` (strings, formatting, geo), `data/` (models, map API client, routing logic), `ui/` (screens), `tickets/`, `watch/`, widgets |
| `wear/` | Wear OS app (nearby departures, live trip and map from the phone over Bluetooth LE) |
| `tools/` | Build helpers (strings from the iOS catalog, release notes, FOSS check) |
| `../fastlane/metadata/android/` | Store texts and screenshots (repository root, where F-Droid looks) |
| `fdroid/` | F-Droid build recipe (draft) |
| `../Sources/` | The iOS app (reference for every feature) and the shared string catalog `Sources/Shared/Localizable.xcstrings` |

Porting status and architecture rules: [PORTING.md](PORTING.md).

## One build without Google services

The phone app is a single build without any Google library: platform location, Tesseract and ZXing for tickets,
support only via publit.eu (no Play Billing), the trip under way goes to the watch over Bluetooth LE.
CI fails if a Google service library or class gets in (`android/tools/check-foss-apk.sh`).
The same build goes to Google Play, GitHub Releases and F-Droid. The Wear OS app still uses Google Play services.
Details (German): [docs/android/ANDROID_OHNE_GOOGLE.md](../docs/android/ANDROID_OHNE_GOOGLE.md).

## Building

CI builds and tests every pull request that touches `android/` (`.github/workflows/android.yml`).
Locally (JDK 21 or newer, Android SDK; Gradle 9.9.3, Android Gradle plugin 9.5.3, Kotlin 2.5.0 since 09.12.2026):

```sh
python3 android/tools/strings.py Sources/Shared/Localizable.xcstrings android/app/src/main/assets/strings
cd android && gradle :app:assembleDebug :app:testDebugUnitTest
```

Release builds take the upload key from the environment (`PUBLIT_UPLOAD_KEYSTORE`, `PUBLIT_UPLOAD_PASSWORD`);
a tag `android-vX.Y.Z` publishes the signed APK through `.github/workflows/android-foss-release.yml`.
`android/app/publit-test.jks` (password `publit-test`) is a deliberately public **test key** for CI builds
only; it signs nothing that is distributed. Store release steps: [docs/android/PLAY_RELEASE.md](../docs/android/PLAY_RELEASE.md).

## Data and privacy

The app calls only the map API (TransitGraph, `MAP_BASE_URL`: stations, departures, search, routing, live vehicles,
sharing) and [OpenFreeMap](https://openfreemap.org) for the base map tiles; any other link opens in the browser only
when you tap it. Map data © OpenStreetMap contributors. No tracking. Privacy policy:
[publit.eu/privacy](https://publit.eu/privacy).

## License

Publit for Android is licensed under the GNU Affero General Public License, version 3 only
(`AGPL-3.0-only`, [LICENSE](../LICENSE), [LICENSING.md](../LICENSING.md)). The name and logo are not licensed
([TRADEMARKS.md](../TRADEMARKS.md)). Parts derived from the earlier iOS app keep their
notice ([upstream/LICENSE](upstream/LICENSE)).
