<!--
SPDX-License-Identifier: AGPL-3.0-only
SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
-->
# Google Play: Test-Release per GitHub

Der Workflow **Google Play test release** (`.github/workflows/play-release.yml`) baut Handy- und Uhr-Bundle,
signiert sie mit dem Play-Upload-Key und lädt sie in die geschlossenen Tests hoch: Handy nach „Alpha“,
Uhr nach „Wear Beta“. In die Produktion lädt er nie.

Starten: automatisch mit jedem Tag `android-vX.Y.Z` (zusammen mit dem GitHub-Release), nur den Play-Upload wiederholen mit einem Tag `play-vX.Y.Z-N` (baut den Code von `android-vX.Y.Z`, der Tag darf auf dem neuesten Stand sitzen), oder von Hand unter Actions › „Google Play test release“ › Run workflow, sobald die Datei auch auf `main` liegt.

## Einmalige Einrichtung

### 1. Dienstkonto in Google Cloud (ca. 5 Minuten)
1. https://console.cloud.google.com öffnen, oben ein Projekt wählen oder neu anlegen (z. B. „publit-play“).
2. „APIs & Dienste › Bibliothek“ › **Google Play Android Developer API** › Aktivieren.
3. „IAM & Verwaltung › Dienstkonten“ › Dienstkonto erstellen, Name z. B. `github-play-upload`, keine Rollen nötig.
4. Das Konto öffnen › Schlüssel › Schlüssel hinzufügen › Neuer Schlüssel › **JSON**. Die Datei wird heruntergeladen.
5. Die E-Mail-Adresse des Kontos kopieren (endet auf `iam.gserviceaccount.com`).

### 2. Dienstkonto in der Play Console einladen
1. Play Console › **Nutzer und Berechtigungen** › Neue Nutzer einladen › die E-Mail des Dienstkontos.
2. App-Berechtigungen › Publit hinzufügen › nur **„Apps für Test-Tracks freigeben“** (Release to testing tracks) anhaken.
3. Einladung senden. Kein Produktions-Recht vergeben.

### 3. Secrets in GitHub
GitHub › Publit › Settings › Secrets and variables › Actions › New repository secret:

| Name | Inhalt |
|---|---|
| `PLAY_SERVICE_ACCOUNT_JSON` | der komplette Inhalt der JSON-Datei aus Schritt 1 |
| `PLAY_UPLOAD_KEYSTORE_BASE64` | Ausgabe von `base64 -i ~/.publit/upload-keystore.jks \| pbcopy` |
| `PLAY_UPLOAD_PASSWORD` | das Passwort des Keystores (Schlüsselbund-Eintrag `publit-upload`) |
| `PLAY_UPLOAD_ALIAS` | optional, Standard `upload` |

Die JSON-Datei danach vom Mac löschen.

## Versionen
- Handy: `releaseVersionCode` aus `android/app/build.gradle.kts` (z. B. 1.2.0 → 1002000). Jede Version
  nur einmal hochladen: vorher `versionName` und `releaseVersionCode` erhöhen.
- Uhr: 2000000 + 1300 + Laufnummer des Workflows, wächst also von selbst.
- Release-Notizen: `fastlane/metadata/android/<Sprache>/changelogs/<versionCode>.txt` (höchstens 500 Zeichen).

## Play-Produktanforderungen ab 15.02.2027 (Speicher, DEX)
Quelle: support.google.com/googleplay/android-developer/answer/18852573 (Stand 10.12.2026).
- **DEX-Optimierung** gilt erst ab mehr als 10 MB DEX-Code je Bundle (dann je 25 % Obfuscation, Optimierung,
  Shrinking). Handy und Uhr bauen mit R8 (`isMinifyEnabled`, `isShrinkResources`, `proguard-android-optimize.txt`),
  Klassennamen sind verschleiert. Gemessen am Testbuild vom 10.12.2026: Handy 6,5 MB, Uhr 2,8 MB DEX, also
  nicht betroffen. Keep-Regeln nur für kotlinx.serialization und Tesseract (JNI), keine pauschalen `-keep`.
  Prüfen in der Play Console: App-Bundle-Explorer.
- **Speicher** (P90 anonymes RSS + Swap, Handy/Tablet): Grenzen ab 1 GB (Hintergrund, 4-GB-Geräte) bzw. 2 GB
  (Vordergrund); Bitmaps 200 MB im Hintergrund, 400 MB im Cache-Zustand. Die App gibt beim Verstecken
  (`TRIM_MEMORY_UI_HIDDEN`) den Kachel-Speicher von MapLibre und die Logo-Bitmaps frei; Karten werden beim
  Verlassen eines Screens zerstört. Prüfen: Android Vitals → Übersicht → Speicher.
- 64-Bit-Bibliotheken sind 16-KB-ausgerichtet (Pflicht für Wear OS seit 15.09.2026).
