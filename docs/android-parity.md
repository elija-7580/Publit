<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich -->

# Android und iOS im Vergleich

Ausgangsvergleich vom 26.12.2026 auf [28fca84](https://github.com/elija-7580/Publit/tree/28fca84e328ad04c4d09926747524b8f482e0b10). Die Entwürfe bauen jetzt auf [98ba79f](https://github.com/elija-7580/Publit/tree/98ba79f4a780822ed7bce13d50bbf14cf83c62a3) auf. Der Nachtrag zu #486 betrifft Zeile 377. Die übrigen Zeilennummern sind unverändert. Die stabilen Nummern bezeichnen Zeilen in [FUNKTIONEN.md](https://github.com/elija-7580/Publit/blob/98ba79f4a780822ed7bce13d50bbf14cf83c62a3/docs/FUNKTIONEN.md). 443 inhaltliche Zeilen in 26 Kapiteln, einschließlich Unterpunkten, Fließtext und mehrfach beschriebenen Einstellungen. Der Anhang ordnet weitere 101 View-Gruppen zu. [FUNKTIONEN-INVENTAR.md](FUNKTIONEN-INVENTAR.md) ist der Index zur Swift-Seite. Dateinamen sind als Suchbegriffe für `git ls-files` angegeben. Bei „fehlt“ steht rechts der naheliegende Einstieg oder der vorhandene Teil.

**Lesart.** „gleich“ gilt nur für den bezeichneten, auf beiden Seiten geprüften Umfang. „teilweise“ bezeichnet eine Abweichung oder eine benannte offene Prüfung, etwa Fehlerpfade, Screenreader oder XL-Schrift. Ein solcher Eintrag ist kein Nachweis eines Fehlers. „fehlt“ bezeichnet ein nicht vorhandenes Verhalten. „auf Android nicht möglich“ bezeichnet eine konkrete Plattformfunktion. T = geschätzte Personentage einschließlich Tests, bei Prüfpunkten nur die Prüfung. 0 T = bewusste Projektvorgabe. Überlappende Aufwände nicht addieren.

Von den 443 Zeilen sind 4 als „gleich“, 382 als „teilweise“, 53 als „fehlt“ und 4 als „auf Android nicht möglich“ eingestuft. Die Zahlen zählen Beschreibungen, keine voneinander unabhängigen Fehler.

## Reihenfolge

1. **Falsche Angaben und Sackgassen.** Richtige Station, gespeicherte Route, Abfahrt und Umstieg, Datenalter, Fahrtenwechsel, sichtbare aktive Fahrt, sichere Alternativen, Tickets und Alarme.
2. **Live-Fahrt.** Abfahrt verfolgen (#458), Ortung und Karte, Etappen und Panel, Ein- und Umstieg, Sprachhinweise und Direktaktionen. Die ältere StageStrip gehört nicht mehr zum iOS-Ablauf.
3. **Planen.** Halte-IDs, Suche, Filter, Abschnittsplaner, Bedienung im Detail.
4. **Abfahrten.** Gleisübersicht und Kartenpunkte, Linien und Stationsdetails.
5. **Gespeichertes und Tickets.** Eigene Fahrpläne, Import, Konto und Testkauf.
6. **Widgets, Uhr und Systemintegration.** Komplikationen, Synchronisierung, Kurzbefehle und automatische Erkennung.
7. **Feinschliff.** Breite Fenster, Tour, Einstellungen, Bewegungen und noch offene Bedienprüfungen.

## Stand nach den ersten beiden Stufen

Im [Ausgangsvergleich](https://github.com/elija-7580/Publit/blob/7fbfc7d7eea12488d1b393acb9b75ae08876ad1e/docs/android-parity.md) sind die ursprünglichen Stufen nachvollziehbar. Die letzte Spalte unten zeigt jeweils nur die **verbleibende** Arbeit. Ein bestandener Logiktest lässt die Bedienung auf dem Gerät offen. Deshalb bleiben diese Zeilen bis zur betreffenden Prüfung auf „teilweise“.

| Reihenfolge | Ursprüngliche Zeilen | Umgesetzter Umfang |
|---|---|---|
| Stufe 1 · Reiseinformation | 146, 185, 207, 208, 278, 293, 296, 312, 341, 342, 344, 352, 355, 360, 372, 374, 375, 386, 412, 447, 532, 545, 601 | Nachbarhalte, Zeit und Anschlüsse, Routenzusammenbau, richtige aktive Fahrt, Alarme, Live-Daten, Tickets und Standort. |
| Stufe 2 · Live-Fahrt | 173, 358, 359, 361–365, 367, 369–371, 377–379 | Abfahrt einzeln verfolgen, Ortung, Kacheln und Panel, Umstieg und Ersatzwege, Ansagen und Direktaktionen. |
| Stufe 3 und 4 · Ausgewählte Ergänzungen | 47, 121, 147, 150, 152–154, 191, 202, 204, 207, 220, 245, 482, 565 | Haltestellen-IDs und Suchzeit, Gleise, Kartenbedienung und Planen ab der Station. Weitere Aufgaben siehe Tabelle. |

**Reihenfolge der Entwürfe.** [#492](https://github.com/elija-7580/Publit/pull/492) enthält die Matrix und die ersten Korrekturen. [#494](https://github.com/elija-7580/Publit/pull/494) baut darauf auf und vervollständigt die Änderungen im Guide. [#496](https://github.com/elija-7580/Publit/pull/496) enthält den Gesamtstand mit ergänzenden Korrekturen für Abfahrten, Karte und Planung. Die Prüfergebnisse der einzelnen Zweige überschneiden sich.

**Bestehende Daten.** Bei zusammengesetzten Fahrten ohne gespeicherte Quellabschnitte lässt sich ein zuverlässiger Live-Abgleich nicht nachholen. Der ursprüngliche Zeitplan bleibt erhalten. Bei neu gebauten Fahrten prüft RouteBuilder vor der Übernahme die Abschnitte und die Übereinstimmung der Fahrten. Zusatzsuchen des Guides laufen im vorhandenen PlanBudget. Für das Widget wird keine zusätzliche Hintergrundberechtigung angefordert.

## Prüfstand

Die Matrix beruht auf dem Code. Jede der 38 priorisierten Zeilen nennt mindestens eine Android-Testklasse. Die Datentests verwenden lokale Beispiele und aufgezeichnete Antworten. Für den Bildschirmvergleich dient die München-Demo. Der [erneute Gerätelauf für #492](https://github.com/elija-7580/Publit/actions/runs/51942699203) ist separat verlinkt, die Tabelle nennt nur abgeschlossene Läufe.

| Stand | Ausgeführte Prüfung | Ergebnis |
|---|---|---|
| [Gesamtstand 9f55c91](https://github.com/elija-7580/Publit/actions/runs/51942760301/job/160596840380) | Gradle 8.14.3, Temurin 17, `gradle --no-daemon -Ppublit.unsigned=true :app:testReleaseUnitTest :wear:compileReleaseKotlin` in `android/` | 788 Tests bestanden, keine Fehler, keine ausgelassen. Wear-Kompilierung aus dem Gradle-Cache. Katalog neu erzeugt, 24 Sprachen. |
| Alle drei Entwürfe auf 98ba79f | Ergänzender Kotlin-Lauf mit JVM-Ziel 17. Zwei Testklassen mit lokalen Server-Sockets sind in dieser Zahl ausgenommen. | 711, 757 und 776 Tests. Der vollständige Gradle-Lauf oben enthält auch die beiden Klassen. |
| [#492 auf 5524719](https://github.com/elija-7580/Publit/actions/runs/51942699177) | Release-Build für Handy und Uhr, Prüfung der Handy-Abhängigkeiten und beider ARM-APKs | Erfolgreich, keine Google-Dienste im Handy-Paket gefunden. |
| [Gerätelauf vor dem Abgleich](https://github.com/elija-7580/Publit/actions/runs/51937138230) | Android 15 auf GitHub, Ticket aus Bild und PDF, andere gespeicherte Fahrt löschen, zehn Demoansichten und 2.500 Zufallseingaben | Drei Instrumentierungstests bestanden, kein Absturz oder Hänger gemeldet. |

**Sichtvergleich in Hell und Dunkel**

Der [Bildlauf von android-ui-audit.yml](https://github.com/elija-7580/Publit/actions/runs/51938454516) auf 02eda89 lieferte 176 Bilder. Davon wurden 18 verkleinerte Aufnahmen einzeln angesehen. Zum Vergleich dienen die [iPhone-Originale](appstore/raw/iphone/de/) 01 bis 04, 06 und 10 aus dem Repository. Die Demos verwenden unterschiedliche Zeiten, Linienziele und Echtzeitstände. Die Bilder belegen die Darstellung, keine Übereinstimmung der Fahrplandaten.

| Android-Aufnahmen | Beobachtung |
|---|---|
| Live-Fahrt, 6 Bilder · DE und EN, dazu DE mit aufgeklapptem Panel | Die U6 hat einen sichtbaren Fortschritt, die gefahrene Strecke ist blasser. Unter „Fahrplanzeiten · keine Live-Daten“ bleiben nächster Halt, Nordfriedhof und 09:44 lesbar. Das iPhone zeigt bei frischen Daten einen grünen Status. Der deutsche Richtungstext ist in der kompakten Android-Kachel gekürzt und im Panel vollständig. Siehe 355 und 369. |
| In der Nähe und Station, 4 Bilder · DE, Station hell auf EN | Marker und Steigfilter 51 und 52 sind erkennbar. Im iPhone-Bild 01 sind mehr Straßennamen und Abfahrten sichtbar. Die Android-Demo zeigt zusätzlich den Hinweis zum Fahrplanwechsel. Der deutsche helle Lauf erreichte die Station nicht. Die aktivierte Gruppierung nach Gleis ist in dieser Auswahl nicht abgebildet. |
| Planen und Routendetail, 4 Bilder · DE | Die Android-Liste zeigt die Empfehlung und die erste Fahrt. Die Zusammenfassung der Routenoptionen endet nach „Al…“. Die Karte zeigt die Route, aber im dunklen Stil deutlich weniger Umgebungsdetails als iPhone 06. Umstieg, Puffer und Start lassen sich ablesen. Siehe 226 und 292. |
| Tickets und Gespeichertes, 4 Bilder · DE | Im Leerzustand bleiben Ticketimport, Zuhause, Arbeit und Pendelstrecke in beiden Farbschemata sichtbar. Der Kauf trägt den Hinweis „Kommt bald“. Für diese beiden Leerzustände lag kein identisches iPhone-Bild vor. |

Der Bildlauf umfasst bereits den Guide und die erste Gleisübersicht. Er liegt vor den späteren Änderungen an der Stationsnavigation, der Suchzeit und dem erneuten Zentrieren sowie vor dem Abgleich mit #486. Diese Änderungen sind auf 9f55c91 per Test geprüft. Eine erneute Sichtprüfung dieser Pfade einschließlich aktivierter Gleisgruppierung bleibt offen (Stufe 7, 0,5 T).

**Prüfungen auf echter Hardware**

- Handy auf der Strecke, im Bahnhof und im Tunnel. GPS, Kompass und Haltezählung mit und ohne Empfang vergleichen. Bei „geschätzt“ darf der Zeitalarm nicht verloren gehen.
- Benachrichtigungen zulassen und sperren. Zwei Abfahrten parallel verfolgen, eine beenden und die andere mit gesperrtem Display, Doze und Neustart kontrollieren.
- TalkBack während der Navigation aktivieren und deaktivieren, über Bluetooth Musik und Ansagen wechseln, große Schrift und Hochkontrast prüfen.
- Widget mit Berechtigung nur bei Nutzung, abgeschalteter Ortung und älterem Standort auf unterschiedlichen Launchern öffnen. Die Rückfallposition darf keine Entfernungen vortäuschen.
- BLE-Übertragung zur Uhr bei Verbindungsabbruch und Wiederverbindung, Tickets am Lesegerät sowie tatsächliche Alarmzustellung prüfen.

**Hinweise für iOS.** Siehe 146 für Meldungen von Nachbarhalten, 314 für die letzte Fußetappe, 367 für mögliche Hinweise bei Durchbindungen sowie 434 und 436 für die Prüfung von Angebot und Ticketleerzustand. Beim wiederholten Halt verwendet `TripView.swift` den kleinsten Treffer und beim Wiedererkennen nur die Fahrt-ID (173). Das kann eine frühere Durchfahrt wählen. Keine Swift-Änderungen. Die Beschreibung des Nearby-Umschalters (119) stimmt mit beiden Implementierungen nicht mehr überein.

## 1. Grundprinzipien

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 40 | Lokale Nutzung | `PublitApp.swift` | `PublitApplication.kt` | teilweise | AccountStore optional, TripStore und PassStore lokal. Andere Sync- und Dateischutzmodelle, siehe 433/619. | 7 · 1 T |
| 41 | Fahrplanauskunft | `TransitousClient.swift` | `TransitousClient.kt` | teilweise | MOTIS und User-Agent auf beiden Seiten. Kotlin withRetry bzw. Offline-Antwort statt ServerFailover. | 3 · 2 T |
| 42 | Zusatzquellen | `LiveSourceAdapters.swift` | `LiveSourceAdapters.kt` | teilweise | Optionale Betreiberadapter, Abdeckung siehe 598. Ausfall einzelner Anbieter noch abzugleichen. | 4 · 1 T |
| 43 | Optionale Google-Karte und Suche | `PublitApp.swift` | `PublitMap.kt` | teilweise | Android rendert mit MapLibre. Kein Google-SDK in der Handy-App gemäß Projektvorgabe. | 7 · 0 T |
| 44 | Ortsgenauigkeit | `TransitousClient.swift` | `Geo.kt` | teilweise | Kotlin LatLon.apiValue mit fünf Nachkommastellen für Routen. Suchgewichtung separat, siehe 252. | 3 · 0,5 T |
| 45 | Darstellung und Bedienung | `Design.swift` | `Theme.kt` | teilweise | PublitTheme setzt hell/dunkel und 13/15/17 sp. Gestapelte Zeilen und Touch-Ziele bei XL nicht überall gesichert. | 7 · 2 T |
| 46 | Linie statt Zugnummer | `ModeStyle.swift` | `TransitModels.kt` | teilweise | RouteStyled.lineName nutzt railLine vor routeShortName. Swift prüft zusätzlich railModes. Feedvarianten prüfen. | 4 · 0,5 T |
| 47 | Halt als Endpunkt | `TransitousClient.swift` | `TransitousClient.kt`, `PlanViewModel.kt`, `PlanScreen.kt`, `GuideSearch.kt` | teilweise | Wie PlanStops.forFirstMile übergibt PlanState.page Start- und Zielhalt, Vias und Cursor. Bei Auto und Rad entfällt die Start-ID. PlanStopIdsTest übernimmt Krems und Zwischenhalte a,b aus Swift. GuideSearchTest prüft Ersatzverbindungen. Gespeicherte Verbindungspaare und Kartenpins haben bislang nur Koordinaten. | 3 · 0,5 T |
| 48 | Ink & Dot | `Design.swift` | `SharedComponents.kt` | teilweise | InkButton und SoftButton vorhanden, einzelne Material-Tasten etwa im Onboarding. Siehe 625. | 7 · 1 T |
| 49 | Sprachen und Plurale | `L10n.swift` | `L10n.kt` | teilweise | strings.py erzeugt 24 Tabellen. languageTags und javaFormat ersetzen Foundation, andere Apple-Kataloge bleiben separat. | 7 · 1 T |
| 50 | Strom und Temperatur | `Energy.swift` | `ui/LiveTrip.kt`, `SavedTripScreen.kt` | teilweise | Energy.interval verdoppelt bei Hitze oder Sparmodus. OpenTripRefresh übernimmt beides, die Anzeigeuhr beachtet nur isPowerSaveMode. Hintergrundlast prüfen. | 7 · 1 T |

## 2. App-Start, Onboarding, Navigation

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 55 | Startanimation | `PublitApp.swift` | `PublitApp.kt` | teilweise | Swift 0,7–2 s, überspringt bei Task. Kotlin LaunchSplash 900 ms nach Daten, maximal 2500 ms. | 7 · 0,5 T |
| 58 | Erste Seite | `OnboardingView.swift` | `SettingsScreen.kt` | teilweise | OnboardingScreen mit Skip und Next. Swift TabView lässt auch blättern, Kotlin step per Taste. | 7 · 0,5 T |
| 59 | Tourangebot | `OnboardingView.swift` | `SettingsScreen.kt` | teilweise | Beide zeigen A quick tour und Show me around. Compose setzt onTour, Seitenwechsel per Taste. | 7 · 0,25 T |
| 60 | Überspringen | `OnboardingView.swift` | `PublitApp.kt` | teilweise | finish(false) bzw. onSkip speichern onboardingDone und starten Standortabfrage, Ablehnung auf Gerät prüfen. | 7 · 0,25 T |
| 63 | Tourablauf | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | steps(showsTickets) filtert Tickets, go wechselt Tabs. Spotlight mit Blockflächen statt UIKit-Probe, Fokus offen. | 7 · 0,5 T |
| 64 | Tour Standort | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | location zuerst, TourOverlay erhält needsLocation und onAskLocation. Entzug zur Laufzeit prüfen. | 7 · 0,25 T |
| 65 | Tour Schnellsuche | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | whereTo zielt auf WHERE_TO in Nearby. Öffnen unter dem Overlay und Fokus prüfen. | 7 · 0,25 T |
| 66 | Tour Abfahrten | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | departures markiert DEPARTURES. Ziel fehlt ohne Daten, Ersatztext und Scrollziel prüfen. | 7 · 0,25 T |
| 67 | Tour Karte | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | map markiert STATION_MAP. Swift sucht stationMapKey, Kotlin misst Compose-Ziel. Ausgeblendete Karte prüfen. | 7 · 0,25 T |
| 68 | Tour Plan | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | plan wechselt zu PLAN_ENDPOINTS. Tastatur und Rückkehr nach Ortssuche offen. | 7 · 0,25 T |
| 69 | Tour Fahrt | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | live ohne Tabwechsel, GetOffMini wechselt alle 1300 ms. Reduzierte Bewegung prüfen. | 7 · 0,25 T |
| 70 | Tour Tickets | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | tickets nur bei showsTickets. addTicket bzw. ADD_TICKET, Fokus nach dem Import prüfen. | 7 · 0,25 T |
| 71 | Tour Zuhause und Arbeit | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | homeWork bzw. HOME_WORK auf Saved. Swift zusätzlich homeWorkEnd, Umbruch bei großer Schrift prüfen. | 7 · 0,25 T |
| 72 | Tour Ende | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | done springt auf Nearby. TourCard und Abschluss mit Screenreader prüfen. | 7 · 0,25 T |
| 73 | Tour Sichtbarkeit | `GuidedTour.swift` | `GuidedTour.kt` | teilweise | reveal und remeasure gegenüber tourTarget und report. Scrollen bei kleiner Höhe nicht visuell bestätigt. | 7 · 0,5 T |
| 75 | Tour schließen | `PublitApp.swift` | `PublitApp.kt` | teilweise | onEnd setzt tourDone und fragt ggf. Standort. SettingsScreen startet erneut, Rückkehrfokus prüfen. | 7 · 0,25 T |
| 78 | Neues nach Update | `WhatsNew.swift` | `WhatsNewSheet.kt` | teilweise | freshInstall schließt Erststart aus. Kotlin onStart prüft versionCode und Story-Version, Swift Buildbereiche. | 7 · 0,5 T |
| 80 | Interaktive Story | `ReleaseStoryView.swift` | `ReleaseStoryScreen.kt` | teilweise | Seiten und Demokarten mit StoryHeader, Swift StoryFooter gegenüber StoryKeys. Bewegung und Fokus prüfen. | 7 · 0,5 T |
| 81 | Auswahl 1.3 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | Buildfenster 127–179 gegenüber forVersion über Major und Minor. | 7 · 0,25 T |
| 82 | Intro 1.3 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | Beide The stable update und Made for every day. Anzeige orientiert sich an verschiedenen Versionsfeldern. | 7 · 0,25 T |
| 83 | Karten 1.3 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | Commute, Reroute, Statistics und OnBoard als Demos. Animationen nicht verglichen. | 7 · 0,5 T |
| 84 | Änderungen 1.3 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | alsoNew und fixes vorhanden, Android lässt CarPlay und iCloud aus. | 7 · 0,25 T |
| 85 | Community 1.3 | `ReleaseStoryView.swift` | `ReleaseStoryScreen.kt` | teilweise | Abschluss zur Community, Unterstützung per Web statt StoreKit. | 7 · 0,25 T |
| 87 | Auswahl 1.2 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | Swift 86–126, Android 1.2.x per forVersion. | 7 · 0,25 T |
| 88 | Intro 1.2 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | The big update und Europe, at a glance. Unterschiedliche Auslieferung wie 87. | 7 · 0,25 T |
| 89 | Karten 1.2 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | Android Europe, LiveGlance, Boarding und CyclingSpeed, keine fünfte Apple-Karte. | 7 · 0,5 T |
| 90 | Änderungen 1.2 | `ReleaseStory.swift` | `ReleaseStory.kt` | teilweise | Listen an verfügbare Android-Funktionen angepasst. Historische Inhalte prüfen. | 7 · 0,25 T |
| 91 | Community 1.2 | `ReleaseStoryView.swift` | `ReleaseStoryScreen.kt` | teilweise | Gemeinsamer Abschluss je App wie 85. | 7 · 0,25 T |
| 93 | Archiv 0.1.1 | `ReleaseStory.swift` | `ReleaseStory.kt` | fehlt | all führt nur 1.3 und 1.2. Kein Android-Buildfenster für 66–85. | 7 · 0,25 T |
| 94 | Intro 0.1.1 | `ReleaseStory.swift` | `ReleaseStory.kt` | fehlt | Kein Eintrag für The first update in all. | 7 · 0,25 T |
| 95 | Karten 0.1.1 | `ReleaseStory.swift` | `ReleaseStory.kt` | fehlt | Demos teilweise definiert, keine Story mit den sechs alten Karten. | 7 · 1 T |
| 96 | Korrekturen 0.1.1 | `ReleaseStory.swift` | `ReleaseStory.kt` | fehlt | Kein alter fixes-Block mit 32 bugs fixed. | 7 · 0,25 T |
| 97 | Community 0.1.1 | `ReleaseStoryView.swift` | `ReleaseStoryScreen.kt` | fehlt | Community der neuen Stories vorhanden, kein Einstieg über 0.1.1. | 7 · 0,25 T |
| 98 | Reduzierte Bewegung | `ReleaseStoryDemos.swift` | `ReleaseStoryDemos.kt` | teilweise | Beide haben eigene Demos. Endzustände der zeitgesteuerten Demos bei Animationsfaktor null prüfen. | 7 · 1 T |
| 103 | Nearby-Tab | `PublitApp.swift` | `PublitApp.kt` | teilweise | RootTab.nearby und nearbyNav mit Abfahrten. Android hat keine WideMapScreen-Variante. | 7 · 0,5 T |
| 104 | Plan-Tab | `PublitApp.swift` | `PublitApp.kt` | teilweise | RootTab.plan und planNav mit PlanScreen. Kein geteiltes Kartenlayout. | 7 · 0,5 T |
| 105 | Tickets-Tab | `PublitApp.swift` | `PublitApp.kt` | teilweise | Optionale Wallet mit eigenem ticketsNav. Kein WideSplitScreen. | 7 · 0,5 T |
| 106 | Saved-Tab | `PublitApp.swift` | `PublitApp.kt` | teilweise | favorites bzw. savedNav. Eigener Stack, keine Listendetailspalte. | 7 · 0,5 T |
| 108 | Tabs einstellen | `PublitApp.swift` | `PublitApp.kt` | teilweise | showsTicketsTab und TAB_TICKETS_KEY, bei externer Öffnung temporär sichtbar. TalkBack-Reihenfolge prüfen. | 7 · 0,25 T |
| 110 | Startseite | `PublitApp.swift` | `SettingsScreen.kt` | teilweise | Swift startStop, Android START_TAB_KEY mit Nearby und Plan, kein gespeicherter Halt beim Start. | 4 · 0,5 T |
| 111 | Leiste über Tabs | `LiveTripBar.swift` | `PublitApp.kt` | teilweise | Swift safeAreaPadding, Compose bottomBar, auf savedtrip ausgeblendet. Auswahl siehe 352. | 7 · 0,5 T |
| 112 | Globale Aufrufe | `PublitApp.swift` | `PublitApp.kt` | teilweise | sharedRoute und pendingPass gelangen in NavController. sharedTimetableFile und AutoRideDetector fehlen. | 5 · 1 T |
| 113 | Startaufgaben | `PublitApp.swift` | `PublitApplication.kt` | teilweise | cache.prune bzw. pruneDisk und Atlas im Hintergrund. Kein Start von iCloud und AutoRideDetector. | 7 · 0,5 T |

## 3. Tab „In der Nähe“ (Nearby)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 117 | Kartenkopf und Standort | `NearbyMap.swift` | `NearbyMap.kt` | teilweise | NearbyMapLayout zeigt 8 Stationen und rahmt 6. Anders als beim iOS-Kartenkopf bleibt ein BottomSheet vor der Karte, ohne Richtungskegel am Punkt. | 7 · 1,5 T |
| 118 | Weit ziehen und öffnen | `NearbyView.swift` | `NearbyMap.kt` | teilweise | Bei iOS steuert pullToExpand die Öffnung. Compose nutzt Haptik am Zielzustand Hidden und öffnet nach dem Einrasten, ohne Zoomübergang. | 7 · 0,5 T |
| 119 | Abfahrten oder Linien in Nearby | `NearbyView.swift` | `PublitApp.kt` | teilweise | Die Doku ist veraltet. Beide Listen zeigen die ersten 5 Abfahrten je Gruppe. Die Auswahl gibt es bei StopDeparturesView bzw. StopScreen, in Nearby selbst bei keiner der beiden. | 4 · 0,25 T |
| 120 | Stationen und Straßenhalte | `NearbyView.swift` | `NearbyViewModel.kt` | teilweise | load erweitert den Radius über Reach.nearbyRadii, StopGrouping und far trennen Halte und melden weite Wege. Anzeige bei fehlender Distanz und TalkBack ungeprüft. | 4 · 0,25 T |
| 121 | Ziel, Zeit und nächster Halt | `DepartureRow.swift` | `Components.kt`, `TransitModels.kt` | teilweise | Wie DepartureRow zeigt departureDetailText den nächsten abweichenden Halt. Plattformdaten enthalten höchstens drei Folgenamen. PlatformGroupingTest prüft Prag und alte Tafeln. Entfernungsanzeige „Here“ bleibt offen. | 4 · 0,25 T |
| 122 | Eigene GTFS-Zeiten in Nearby | `NearbyView.swift` | `NearbyViewModel.kt` | fehlt | Swift ergänzt OwnTimetableStore.departures vor dem Gruppieren. Kotlin gruppiert die API-Antwort ohne lokale Importfahrpläne. | 4 · 2 T |
| 123 | Linien nach Richtung | `NearbyView.swift` | `StopScreen.kt` | teilweise | LineAtStopRow und LineRow stehen auf der Stationstafel. byDirection liefert in Compose Zeiten, die zusätzliche Zeile mit nächstem Halt und Steig fehlt. | 4 · 0,5 T |
| 124 | Haltestelle ausblenden | `NearbyPrefs.swift` | `NearbyPrefs.kt` | teilweise | isSame nutzt Gruppen-ID, Halt-IDs oder Namen im 60-m-Radius. Wiederherstellung und Ausgabe des leeren Einstellungsbereichs unter TalkBack offen. | 7 · 0,25 T |
| 125 | Linie ausblenden | `NearbyPrefs.swift` | `PublitApp.kt` | teilweise | Beide speichern grobe Position und prüfen 30 km. nearbyBoard bietet im Stationsmenü nur die ersten sechs Linien an, Swift pro Abfahrtszeile. | 4 · 0,5 T |
| 126 | Erreichbare Abfahrt zuerst | `NearbyPrefs.swift` | `NearbyPrefs.kt` | teilweise | nextCatchable und bySoonest rechnen die Gehzeit ab 50 m ein, sortieren nach Minute und Distanz. nearestId bleibt separat. Chip und Fokus mit TalkBack prüfen. | 7 · 0,25 T |
| 127 | Verkehrsart zurückstellen | `NearbyPrefs.swift` | `NearbyPrefs.kt` | teilweise | split belässt Mischstationen oben und verhindert eine leere Hauptliste. Das Android-Kontextmenü in nearbyBoard nimmt OTHER aus. | 7 · 0,25 T |
| 128 | Haltestelle einklappen | `NearbyPrefs.swift` | `PublitApp.kt` | teilweise | togglingFold merkt 200 IDs. Compose zeigt den Pfeil mit dynamischer Beschreibung, die zweite Aktion im Kontextmenü und iCloud-Sync fehlen. | 7 · 0,25 T |
| 129 | Ortspräfix ausblenden | `CityPrefix.swift` | `CityPrefix.kt` | teilweise | dominant verlangt mindestens zwei Namen und eine strikte Mehrheit, short schützt generische Reste. Unterschiede bei Unicode-Längen und auf der Uhr prüfen. | 7 · 0,25 T |
| 130 | Verkehrsmittel filtern | `TransitFilter.swift` | `ModeStyle.kt` | teilweise | apiModes verzichtet beidseits auf RAIL und METRO als Sammelparameter. Show all modes ist verdrahtet, das Symbol für OTHER ist auf Android CABLE_CAR. | 7 · 0,25 T |
| 131 | Schnellziele, Fahrt und Kalender | `NearbyView.swift` | `PublitApp.kt` | teilweise | goSection und nearbyBoard verlinken nächste Fahrt und CalendarTrips.next. Swift hat activeTripSection bei fehlendem Leistenplatz, Compose nur die globale Leiste. | 4 · 0,5 T |
| 132 | Bereits an Bord | `AboardView.swift` | `AboardScreen.kt` | teilweise | Beide suchen kurz nach frischem Fix und rufen Aboard.load mit 150–400 m Radius auf. Swift übergibt bei passender Qualität course, Android lässt die Gegenrichtung im Vorschlag. | 4 · 0,75 T |
| 133 | Störungen bündeln | `ServiceAlertsView.swift` | `Alerts.kt` | teilweise | Alert.folded und Alerts.folded kürzen ab vier auf zwei. In TripScreen läuft stattdessen eine eigene forEach-Liste. Beide Nearby-Listen haben keinen separaten Alerts-Abschnitt. | 4 · 0,5 T |
| 134 | Pendelkarte | `NearbyView.swift` | `PublitApp.kt` | teilweise | CommuteSchedule.card begrenzt auf bestehende Verbindungen. Beide übergeben auch die Abfahrtssuche. Compose platziert CommuteTodayCard vor dem Offline-Hinweis. Statusfarben prüfen. | 7 · 0,25 T |
| 135 | Publit-Hinweise | `PublitNotices.swift` | `PublitNotices.kt` | teilweise | current wählt nach Wiener Datum, Region und dismiss, refreshIfNeeded begrenzt den Abruf. Kotlin speichert in filesDir, Swift in Caches. Ansage des Schließens offen. | 7 · 0,25 T |
| 136 | Warnung zur Abdeckung | `CoverageBanner.swift` | `CoverageBanner.kt` | teilweise | CoverageGuide.notice liefert den Hinweis, CoverageBanner zeichnet Warnzeichen und Kartenaktion. Umbruch, Fokus und dunkle Farben noch visuell prüfen. | 7 · 0,25 T |
| 137 | Stationskarte und Einstellungen | `NearbyView.swift` | `PublitApp.kt` | teilweise | Swift öffnet showMap und withSettingsButton. NearbyScreen übergibt onOpenMap und onSettings mit benannten Icons, in NearbyMapLayout in anderer Reihenfolge. | 7 · 0,25 T |
| 138 | Haltestellen direkt suchen | `NearbyStopSearch.swift` | `NearbyStopSearch.kt` | teilweise | open findet bei Adressen den nächsten Halt und meldet Fehlschläge. In Compose fehlt die Wischaktion saveHit zum Speichern des Treffers. | 4 · 0,5 T |
| 139 | Linienname suchen | `LineCatalog.swift` | `LineSearch.kt` | teilweise | byName priorisiert genaue Treffer und begrenzt auf vier. Android öffnet LineDetailScreen, Abgleich mit ausgeblendeten Linien und Suchfeld ohne freigegebenen Standort offen. | 4 · 0,25 T |
| 140 | Fehler, leere Liste und Offline | `NearbyView.swift` | `PublitApp.kt` | teilweise | Status trennt Refresh-Fehler, Filter und leeren 5-km-Radius. Im letzten Fall fehlt die Aktion zur Stationskarte innerhalb des EmptyState. | 4 · 0,25 T |
| 141 | Aktualisieren | `NearbyView.swift` | `PublitApp.kt` | teilweise | Swift hat refreshable und refreshEnabled. NearbyViewModel lädt aktiv im Vordergrund, PullToRefreshBox wird nur im Layout ohne NearbyMapLayout eingesetzt. | 4 · 0,5 T |

## 4. Abfahrtstafel einer Haltestelle

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 145 | Einstiege zur Station | `NearbyView.swift` | `PublitApp.kt` | teilweise | StopDeparturesView und StopScreen erhalten Gruppen-ID oder Einzelhalt. nav.navigate verbindet Nearby, Karte und Gespeichertes. Siri-Einstieg entfällt, externe Links siehe 564. | 4 · 0,5 T |
| 146 | Station von Nachbarhalten trennen | `NearbyView.swift` | `StopScreen.kt`, `StopGrouping.kt` | teilweise | StopGrouping.sameStation filtert vor LiveOverlay nach Eltern-/Halt-ID oder Wortpräfix. Kein Treffer behält Rohantwort, exakter Halt unverändert. TripStopDeparturesTest trennt Marienplatz und Viktualienmarkt. iOS bezieht Meldungen weiterhin aus der gesamten Umgebung. | 7 · 0,25 T |
| 147 | Aktionen der Station | `NearbyView.swift` | `StopScreen.kt`, `PlanViewModel.kt`, `PublitApp.kt` | teilweise | Wie StopDeparturesView öffnet StopScreen über zwei SoftButtons das Planformular ab oder bis zum Halt. PlanResetTest prüft Identität und Gegenstation. Speichern und Teilen sind direkt erreichbar, Linie speichern erfordert noch die Linienansicht. | 4 · 0,25 T |
| 148 | Abfahrt öffnet Fahrzeug | `NearbyView.swift` | `PublitApp.kt` | teilweise | NavigationLink mit TripTarget entspricht onOpenTrip und nav.navigate zur Fahrt. Android merkt das Ziel im Arbeitsspeicher, Wiederherstellung nach Prozessende prüfen. | 7 · 0,25 T |
| 149 | Karte über der Tafel | `NearbyView.swift` | `StopScreen.kt` | teilweise | StopMap zeigt Markierungen und eigene Position. MapHero baut PublitMap mit festem Around von 600 m, ohne eigenen Standort und ohne Wahl per Marke. | 4 · 0,5 T |
| 150 | Umschalter der Tafel | `NearbyView.swift` | `StopScreen.kt`, `PlatformGrouping.kt` | teilweise | Wie modeOptions zeigt BevelSegmented bei aktivierter Gleisgruppierung eine dritte Wahl. PlatformGroupingTest prüft die Initialwahl auch für einzelne Halte. Lange Beschriftungen prüfen. | 7 · 0,25 T |
| 151 | Eigene Fahrpläne an der Station | `NearbyView.swift` | `StopScreen.kt` | fehlt | Swift lädt OwnTimetables.atStation und überspringt bei own: die Serveranfrage. StopScreen ruft client.departures für jede ID auf. | 4 · 1 T |
| 152 | Gleismarken und Zusammenfassung | `StationGuide.swift` | `StopScreen.kt`, `PlatformGrouping.kt` | teilweise | Wie PlatformSummaryRow zeigt PlatformHeader bis zu acht Linien und zwei Richtungen. MapHero zentriert den gewählten Steig. PlatformGroupingTest prüft Linie 17 in Prag. Kartenbeschriftung auf Gerät prüfen. | 7 · 0,25 T |
| 153 | Einen Steig filtern | `StationGuide.swift` | `PlatformGrouping.kt`, `StopScreen.kt` | teilweise | Wie PlatformChoice teilen Karte und Chips die Auswahl. Fehlt das Gleis, gilt wieder die gesamte Tafel. Android teilt neben dem Stationslink nur die angezeigten Abfahrten, für Linien die ganze Station. PlatformGroupingTest prüft Karlsplatz, Gleis 2 und Rückfall. TalkBack und Teilen am Gerät prüfen. | 7 · 0,25 T |
| 154 | Tafel je Gleis | `NearbyView.swift` | `StopScreen.kt`, `PlatformGrouping.kt`, `TransitousClient.kt`, `TransitModels.kt` | teilweise | Wie PlatformHeaderRow gruppiert StopScreen auf Wunsch nach Gleis. UpcomingStopsSerializer übernimmt drei Halte aus der bestehenden Abfrage. PlatformGroupingTest prüft A und B an der Staroměstská, Sortierung, fehlende Daten und Richtungen. Große Schrift prüfen. | 7 · 0,25 T |
| 155 | Bahnhofsplan | `StationPlanView.swift` | `StationPlanSheet.kt` | teilweise | Beide bieten Ebenen, stufenfreien Weg sowie leeren und fehlgeschlagenen Abruf mit Wiederholen. Swift prüft vorab osmLookups und bietet Aktivieren an. In Compose fehlt diese Sperre. | 4 · 0,5 T |
| 156 | In OSM bearbeiten | `Geo.swift` | `ShareLinks.kt` | teilweise | OSMEdit.url und osmEdit bilden Zoom 19 mit sechs Nachkommastellen. StopScreen öffnet ACTION_VIEW über klickbaren Text, ohne das Stiftsymbol des Swift-Links. | 7 · 0,25 T |
| 157 | Stationsfotos | `StopPhotosSection.swift` | `StopScreen.kt` | fehlt | StopPhotosSection.load holt lizenzgeprüfte Commons-Bilder. Auf der Compose-Tafel endet die Liste beim OSM-Link. Kein Fotolader oder Schalter. | 4 · 2 T |

## 5. Linien, Linien-Detail und Fahrplan

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 161 | Eigenständige Linienliste | `LinesView.swift` | `PublitApp.kt` | teilweise | LinesView enthält Saved lines und sortierte LineRefs, ist in der aktuellen iOS-Navigation nicht als eigener Aufruf auffindbar. Android bietet Suchtreffer und gespeicherte Linien getrennt. | 4 · 0,75 T |
| 162 | Suche nach Linie, Ziel und Station | `LineCatalog.swift` | `LineSearch.kt` | teilweise | LineCatalog.search durchsucht auch Zielnamen. LineSearch.byName begrenzt auf Namenspräfixe. Stationssuche steht getrennt darunter. | 4 · 0,5 T |
| 163 | Leere Liniensuche | `LinesView.swift` | `NearbyStopSearch.kt` | teilweise | LinesView trennt Standort-, Filter- und Suchleere. NearbyStopSearch zeigt einen Fehler bei erfolgloser Ort-zu-Halt-Suche, keine gesonderten leeren Linienzustände. | 4 · 0,25 T |
| 164 | Linienverlauf und Richtungen | `LinesView.swift` | `LineDetail.kt` | teilweise | Beide verwenden eine Beispielfahrt, Fahrzeugschätzung und Halte mit Fahrplanaktion. LineDetailScreen begrenzt die Richtungswahl auf vier Einträge. | 4 · 0,5 T |
| 165 | Tagesfahrplan | `LinesView.swift` | `LineDetail.kt` | teilweise | LineTimetable.build und LineTimetableScreen gruppieren Planzeiten in Ortszeit. Android fragt 300 Abfahrten ohne Moduseinschränkung ab und hat unbeschriftete Tagespfeile statt DatePicker. | 4 · 0,5 T |

## 6. Fahrt eines Fahrzeugs (`TripView`, `LineDeparturesView`)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 169 | Halte als Linie | `TripView.swift` | `TripScreen.kt` | teilweise | StopTimeRow zeichnet DiagramRow, StopDwell, Gleis und laufende Position. Swift markiert auch exitName, in TripTarget fehlt der Ausstieg. | 4 · 0,5 T |
| 170 | Fahrtkarte mit Status | `TripView.swift` | `TripScreen.kt` | teilweise | Beide schätzen TripProgress.position entlang der Geometrie, zeigen Zwischenhalte und Fahrplanhinweis. Die Android-Karte nutzt Fit, die eigene Position und Vollbild-Bedienung prüfen. | 7 · 0,25 T |
| 171 | Fahrzeug verfolgen | `VehicleTrackingView.swift` | `VehicleTracking.kt` | teilweise | Beide nutzen VehiclePositionSource.estimate und RideLead. Android leitet die Geschwindigkeit aus zwei Fixes ab und beendet Folgen erst bei größerer Kameraverschiebung. | 4 · 0,5 T |
| 172 | Aktionen und Aussteigerinnerung je Halt | `TripView.swift` | `TripScreen.kt` | teilweise | remindToGetOff erlaubt nicht passierte Folgehalte und meldet das Ergebnis per Sprachausgabe. Android plant bei jedem Refresh erneut, Swift erst ab 60 s Änderung. Gleichnamige Halte sind mehrdeutig. | 4 · 0,5 T |
| 173 | Abfahrt auf dem Sperrbildschirm verfolgen | `TripView.swift` | `TripScreen.kt`, `OnBoardPlan.kt`, `DepartureFollow.kt`, `DepartureNotifications.kt` | teilweise | OnBoardPlan.follow und TripScreen wählen die Ausstiegsstation wie in Swift. DepartureNotifications führt eine eigene Meldung je Fahrt ab <8 h bis Ankunft +3 min, ohne Fahrtstart. OnBoardPlanTest prüft Schleifen, Neustart, Parallellauf und Takt. Android Live Updates und Doze auf Gerät prüfen. | 7 · 0,25 T |
| 174 | Vom Fahrzeug weiterplanen | `OnBoardPlan.swift` | `OnBoardPlan.kt` | teilweise | position, route und routes erhalten die laufende Fahrt und filtern dominierte Ergebnisse. Kotlin kodiert den Abschnitt als Ref statt ride-ID. Verknüpfung mit der neuen Verfolgung prüfen. | 3 · 0,5 T |
| 175 | Weitere Abfahrten der Linie | `TripView.swift` | `LineDetail.kt` | teilweise | LineDeparturesView lädt eigene Abfahrten. Compose integriert sie in LineDetailScreen, begrenzt auf zwölf in der gewählten Richtung. | 4 · 0,5 T |
| 176 | Von der Fahrt zum Linienfahrplan | `TripView.swift` | `TripScreen.kt` | fehlt | Swift verlinkt LineDetailView am ersten passenden Halt. Android bietet Linie speichern, aber keinen Sprung zum vorhandenen LineDetailScreen. | 4 · 0,5 T |
| 177 | Gesamtes Fahrzeug aus einer Etappe | `TripView.swift` | `PublitApp.kt` | teilweise | Swift übernimmt exitName und betont beide Halte. openTrip erhält aus Tafel oder Linie nur die Einstiegsstation. Die Etappenverknüpfung fehlt. | 4 · 0,75 T |
| 178 | Live-Zeiten aller Halte | `TripLive.swift` | `TripLive.kt` | teilweise | hasLive und merge berücksichtigen Haltgründe, Gleis und Quellpriorität. TripScreen und VehicleTrackingScreen übernehmen die geöffnete Abfahrt. Kartenansicht mit derselben Korrektur prüfen. | 4 · 0,5 T |

## 7. Stationskarte / Karte

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 182 | Getrennte Stationen nach Zoom | `MapStations.swift` | `MapStations.kt` | teilweise | MapStation.separation unterscheidet Straßenhalte unter 0,014° und alle Steige unter 0,004°. Android kennt nur separatePoles. | 4 · 0,5 T |
| 183 | Orts- und Kategoriesuche | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | Swift nutzt applePlaces und Kategorien, Compose geocode und PlaceCategories mit „Search this area“. Treffer, Leere und Anbieter unterscheiden sich. | 4 · 0,5 T |
| 184 | Zurück zu Nearby | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | Die Kapsel schließt über onBack ohne Auswahl, Pin oder Ebenen. Swift prüft zusätzlich Einstieg und breite Ansicht. Android zeigt die Taste auch bei externem Kartenaufruf. | 7 · 0,25 T |
| 185 | Kein Sprung zwischen Endstationen | `LiveMap.swift` | `LiveMap.kt` | teilweise | isTerminusJump prüft dieselbe Fahrt mit echter Geometrie, höchstens zwei Punkte und mehr als 2,5 km. ShapelessLinesTest übernimmt map_trips und prüft Linie, Fahrzeug und Ausnahmen. Zoom prüfen. | 7 · 0,25 T |
| 186 | Fehlerhafte Streckenformen | `LiveMap.swift` | `LiveMap.kt` | teilweise | trackPoints ersetzt unplausible Umwege erst bei Verhältnis über 2,5, Mehrweg über 1 km, Ausreißer und zu hoher Geschwindigkeit. shapeKey fasst gerade Gegenrichtungen zusammen. Rundungsgrenzen prüfen. | 7 · 0,25 T |
| 187 | Animierte Fahrzeugposition | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | tick mit glide arbeitet auf iOS mit 2 oder 4 s. Android setzt frameMillis auf 500 oder 2000 ms. Akkulast und Sprünge nach Pause messen. | 7 · 0,5 T |
| 188 | Fernzüge trotz langer Gesamtfahrt | `LiveMap.swift` | `LiveMap.kt` | teilweise | Beide prüfen bei höchstens zwei Stützpunkten die Entfernung der Halte gegen 200 km statt die Länge der Fahrt. Abgleich ungültiger Koordinaten offen. | 7 · 0,25 T |
| 189 | Stadt-, Regional- und Europakarte | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | Beide staffeln den Serverzoom nach Detail, Stadt und Übersicht mit 14, 10, 8 und 6 und blenden das Bahnnetz ein. Wiederverwendung des Ausschnitts und Stationscache unterscheiden sich. | 4 · 0,5 T |
| 190 | Stadtlinien und Knoten | `LiveMap.swift` | `LiveMap.kt` | teilweise | lineWidth, lineAlpha und hubs staffeln Striche und Beschriftung nach Zoom. MapLibre-Kontrast und Überschneidungen bei dunkler Karte prüfen. | 7 · 0,5 T |
| 191 | Kartenebenen | `StationMapView.swift` | `StationMapScreen.kt`, `PublitMap.kt` | teilweise | Beide schalten Stationen, Linien, Fahrzeuge, Sharing und Netz. MapAppearanceTest prüft den Wechsel der drei Basisstile im Stand bei Tag und Nacht. Separate Schalter für Gebäude, Verkehr und Fahrzeugbilder fehlen. | 4 · 1 T |
| 192 | Fahrzeugbilder | `VehicleIconArt.swift` | `StationMapScreen.kt` | fehlt | Swift schaltet per vehicleIcons auf eigene Illustrationen. vehicleDots zeichnet nur Punkte oder Liniennamen. | 7 · 1,5 T |
| 193 | OSM-Standardraster | `OSMTileOverlay.swift` | `PublitMap.kt` | fehlt | OSMTileOverlay lädt Standardraster. Die Android-Stile nutzen OpenFreeMap oder Satellit, ohne Wahl des OSM-Rasters. | 4 · 0,75 T |
| 194 | Station und gesetzter Pin | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | Beide können per langem Druck einen Pin mit Weg und Routenaktionen setzen. onOpenStation navigiert direkt zur Tafel statt zur Vorschau mit Route hierher und von hier. | 4 · 0,75 T |
| 195 | Veraltete Live-Daten | `LiveMap.swift` | `StationMapScreen.kt` | teilweise | staleNotice vergleicht mit Intervall plus 90 s. Swift prüft zusätzlich tatsächlich sichtbare Segmente. Android prüft nur liveHidden und hat keine eigene Meldung für Erstfehler. | 4 · 0,5 T |
| 196 | Fahrzeug auf der Karte | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | VehicleTripView öffnet den Fahrtverlauf. Die Compose-Auswahl zeigt nächsten Halt, Zeitquelle und Weiterplanung, ohne vollständigen Verlauf samt allen Halten. | 4 · 1 T |
| 197 | Leihräder und Roller | `StationMapView.swift` | `StationMapScreen.kt` | teilweise | RentalDetailView und die GBFS-Auswahl verlinken zur Anbieter-App. Kotlin nutzt Android- oder Web-URI und Verfügbarkeit, ohne Distanz in der Mietansicht. | 4 · 0,5 T |
| 198 | Anbieter und Kartenfehler | `StationMapView.swift` | `PublitMap.kt` | teilweise | MapLibre nutzt freie Stile. StationMapScreen meldet Stationsfehler, der mapTrips-Aufruf hat keinen separaten Erstfehler wie liveError. Apple MapKit steht nicht zur Verfügung. | 4 · 0,5 T |

## 8. Tab „Planen“ (Plan)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 202 | Von, Nach und Tausch | `PlanModel.swift`, `PlanView.swift` | `PlanViewModel.kt`, `PlanScreen.kt`, `PublitApp.kt` | teilweise | Wie PlanModel.swap verlangt swapped ein Ziel und tauscht Radien und Zwischenhalte inklusive Aufenthaltszeit. withEndpoint behält die Gegenseite, außer beim identischen Halt. PlanResetTest prüft Stop/Other und c/a. Fokus prüfen. | 7 · 0,25 T |
| 203 | Zwischenhalte und Aufenthalt | `PlanModel.swift`, `PlanView.swift` | `PlanVia.kt`, `PlanScreen.kt` | teilweise | PlanVia löst Orte bis 1.200 m auf, begrenzt auf zwei Halte und erhält die Wartezeit beim Ersetzen. Move up/down und timedLine vorhanden. Auswahl über Karte in Androids VIA-Zweig fehlt. | 3 · 0,5 T |
| 204 | Schnellziele und Suchhistorie | `PlanView.swift`, `SearchHistoryStore.swift` | `PlanScreen.kt`, `PlanViewModel.kt` | teilweise | Wie RecentSearch.apply behält Recent.applyTo künftige Zeit und letzte Verbindung. Vergangene Ankunft wird zur Abfahrt jetzt. PlanResetTest prüft −86.400 s aus Swift, zukünftigen Termin, letzte Verbindung und alten Verlauf. Zielsuche statt Formular und Quellensymbole bleiben offen. | 3 · 0,5 T |
| 205 | Datum, Uhrzeit und Jetzt | `PlanView.swift` | `PlanWhen.kt` | teilweise | Swift reduziert Now auf das Uhrsymbol und sperrt es innerhalb 90 s. Kotlin hält Text und Symbol sichtbar und prüft time == null. | 7 · 0,5 T |
| 206 | Letzte Verbindung | `LastConnection.swift`, `PlanView.swift` | `LastConnection.kt`, `PlanWhen.kt` | teilweise | Beide nutzen 04:00 als Tagesgrenze, 60 s Toleranz und überspringen Ausfälle bei last. Kotlin filtert in upcoming auch Direktwege. Der Sprung zur letzten Verbindung fehlt. | 3 · 0,5 T |
| 207 | Suche starten und zurücksetzen | `PlanView.swift`, `PlanModel.swift` | `PlanScreen.kt`, `PlanViewModel.kt`, `PublitApp.kt` | teilweise | Wie searchStarted wartet replan bei manueller Eingabe auf die erste Suche und aktualisiert nachträgliche Änderungen. Ohne Ziel verfallen alte Cursor und laufende Anfragen. PlanResetTest übernimmt RouteFromStopTests. Kartenwahl und Zurück am Gerät prüfen. | 7 · 0,25 T |
| 208 | Ergebniskarten unterwegs | `PlanView.swift` | `PlanScreen.kt`, `RouteNotice.kt` | teilweise | Wie TransferRisk zieht RouteNotice die Gehzeit ab, priorisiert verpasste Anschlüsse und zeigt +n mit lesbarem Datum für TalkBack. RouteNoticeTest übernimmt CoreTests und TripOrderTests. Verkehrsschätzung ohne Echtzeit bleibt offen. | 3 · 1 T |
| 209 | Zeitliche Reihenfolge | `PlanModel.swift` | `SmartRouting.kt` | teilweise | timetableOrder nimmt bei Ankunftssuche zuerst endTime, danach startTime. RouteSort.apply ignoriert arriveBy, chronological sortiert stets nach Abfahrt. Weitere Sortierungen sind wählbar. | 3 · 0,5 T |
| 210 | Kalendertage in der Liste | `PlanView.swift` | `PlanScreen.kt` | teilweise | dayMarks prüft den Referenztag in der Abfahrtszone. routeResults vergleicht localDays mit LocalDate.now() des Geräts. Tagesfarbe und Trennzeile sind vorhanden. | 3 · 0,5 T |
| 211 | Alle Routen auf der Karte | `CompareRoutesMapView.swift` | `RoutesMapScreen.kt` | teilweise | Karte, Auswahl per Chip und Show route auf beiden Seiten. iOS setzt isSelected, Androids RouteChip zeigt die Auswahl farblich. Auswahl mit TalkBack prüfen. | 7 · 0,25 T |
| 212 | Zur Empfehlung springen | `PlanView.swift` | `PlanScreen.kt` | fehlt | Swift führt visibleRows und scrollt über jumpToRecommended. Android nutzt rec nur für den Hinweis in RouteCard, ohne Sprung zur nicht sichtbaren Zeile. | 3 · 0,5 T |
| 213 | Server ausgelastet | `TransitousClient.swift`, `PlanModel.swift` | `TransitousClient.kt`, `PlanViewModel.kt` | teilweise | Beide wiederholen 429 einmal nach 2 s und kennen den Busy-Text. iOS schützt dieselbe Suche mit resultsKey. Android löscht routes bereits zu Beginn, selbst wenn kein Cache greift. | 3 · 1 T |
| 214 | Anfragebudget | `PlanBudget.swift` | `PlanBudget.kt` | gleich | enter und leave begrenzen plan, map/trips und one-to-all auf drei parallele Anfragen. 20/min, Puffer 10, Extras reservieren drei und warten höchstens rund 20 s, 429 leert Guthaben. | — |
| 215 | Datum außerhalb des Fahrplans | `TransitousClient.swift` | `TransitousClient.kt` | teilweise | isOutsideTimetable und download prüfen kleingeschrieben auf „outside of loaded timetable“ und übersetzen den Datumshinweis. Sonstige Fehler und kombinierte Optionen separat prüfen. | 3 · 0,25 T |
| 216 | Durch Herunterziehen aktualisieren | `PlanView.swift`, `PlanModel.swift` | `PlanScreen.kt`, `PlanViewModel.kt` | teilweise | iOS refreshable startet silent und behält nachgeladene Seiten. Android trennt LiveOverlay und Vergleich von der Ladeanzeige, PlanForm hat aber keine Geste und keinen stillen Modus. | 3 · 1 T |
| 217 | Umstiegsweg zum Gleis | `StationPlatforms.swift`, `TransferWalk.swift` | `StationPlatforms.kt`, `TransferWalk.kt` | teilweise | PlatformWalk.extraMeters summiert beide Gleiswege mit Sollgleis als Ersatz. Fehlende Zuordnung ergibt null Meter. Cacheablauf, Sperren und Nachladen auf echten Stationen abgleichen. | 3 · 0,5 T |
| 218 | Ähnliche Verbindungen ausdünnen | `SmartRouting.swift` | `SmartRouting.kt` | teilweise | withoutTwins prüft Hauptlinie und Abfahrtszeit, weniger als 60 s Abstand an beiden Enden, Umstiege und Gehzeit, keine Verdrängung durch Ausfall. Kotlin vergleicht ganze Sekunden. | 3 · 0,25 T |
| 219 | Frühere und spätere Seiten | `PlanModel.swift`, `PlanView.swift` | `PlanViewModel.kt`, `PlanScreen.kt` | teilweise | MoreRoutesButton und beide Cursor vorhanden. page verwirft Fehler lautlos und vergleicht routeKey statt uniqueRides. Bei einer neuen Suche bleiben frühere Seiten nicht erhalten. | 3 · 1 T |
| 220 | Planen vor der ersten Suche | `PlanStartSections.swift` | `PlanScreen.kt`, `PlanViewModel.kt` | teilweise | Wie in PlanStartSections startet searchTo bei angehefteten Zielen sofort. Vier Verbindungen sind direkt erreichbar, beim Öffnen gilt jetzt statt der alten Zeit. PlanResetTest prüft den Wechsel. Kontextmenüs und Sichtbarkeit nach Suche bleiben offen. | 3 · 0,5 T |
| 221 | Verkehrsmittel vergleichen | `PlanStartSections.swift` | `PlanScreen.kt` | teilweise | PlanModeTiles und ModeTile öffnen alternative Wege, Transit bleibt fest. Swift markiert die Auswahl für VoiceOver, Kotlin setzt nur Titel und Zeit als contentDescription. | 7 · 0,25 T |
| 222 | Preisschätzung in der Liste | `PlanView.swift`, `Fares.swift` | `PlanScreen.kt`, `Fares.kt` | teilweise | Beide schätzen nur eindeutige Produkte mit einheitlicher Währung. Swift kennzeichnet ≈ und Fare estimate, RouteFacts zeigt lediglich den Betrag. | 3 · 0,25 T |
| 223 | Tagesansicht | `DayOverview.swift`, `PlanView.swift` | `DayOverview.kt`, `PlanScreen.kt` | teilweise | collect begrenzt auf zwölf Seiten. Swift blendet den Einstieg auch bei Umkreissuche aus. Android prüft nur lastConnection, dayRoutes ignoriert den Radius. | 3 · 0,5 T |
| 224 | Schnellfilter | `PlanQuickFilters.swift`, `PlanQuickFilter.swift` | `PlanScreen.kt`, `PlanQuickFilter.kt` | teilweise | Sechs Schalter einschließlich weniger Gehen bis 10 min. Androids OptionChip verwendet ein Textkreuz, Swift meldet isSelected und Remove. | 7 · 0,25 T |
| 225 | Linienfilter | `RouteLineFilter.swift`, `PlanModel.swift` | `RouteLineFilter.kt`, `PlanViewModel.kt` | teilweise | normalized entfernt Trennzeichen und Präfixe. Beide suchen bis drei weitere Seiten für drei Treffer. Kotlin filtert erst nach pruned, Listenabgleich und Linienaliase prüfen. | 3 · 0,5 T |
| 226 | Knopf für Routenoptionen | `RouteOptionsView.swift`, `PlanOptionsTiles.swift` | `PlanScreen.kt` | teilweise | iOS platziert RouteOptionsButton im Formular. routeResults zeigt All modes oder summary erst im zweiten Block bei der Sortierung. In beiden deutschen Bildern ist die Zusammenfassung auf „Al…“ gekürzt. | 3 · 0,25 T |
| 227 | Optionszeile | `PlanOptionsTiles.swift` | `PlanScreen.kt` | teilweise | Swift bündelt RouteOptionsButton, AreaRadiusButton und Filter. Im Android-FlowRow stehen nur Umkreis und Filter, die eigentlichen Optionen sind getrennt. | 7 · 0,25 T |
| 228 | Umkreissuche und Treffpunkt | `AreaPlan.swift`, `PlanModel.swift` | `AreaPlan.kt`, `PlanViewModel.kt` | teilweise | Zwei Suchen, Radien 1/2/5/10 km, maximal zehn Treffer und größerer Radius bei Leere. Android liefert in meeting bei zwei Radien zuerst nur das Ziel. Beide Übergabepunkte prüfen. | 3 · 0,5 T |
| 229 | Go Now mit anderem Start | `GoNowView.swift` | `PlanScreen.kt` | teilweise | pickingStart öffnet die Ortssuche einschließlich Karte. GoNowScreen setzt beim Wählen des Ziels immer Endpoint.Here und hat kein Startfeld. | 3 · 1 T |
| 230 | Park & Ride als Rückfall | `Reach.swift`, `PlanModel.swift` | `ParkAndRide.kt`, `PlanViewModel.kt` | teilweise | walkingFirst bzw. walkingSearch probieren nach 30/45 min Gehen vor dem Zweistundenweg das Auto. nearStations begrenzt die Zufahrt. Randfall manuelle Gehgrenze und Seitennavigation prüfen. | 3 · 0,5 T |
| 231 | Schon an der Haltestelle | `Reach.swift`, `PlanModel.swift` | `StopGrouping.kt`, `PlanViewModel.kt` | fehlt | boardingHere entfernt reine Fußwege nur wenn GPS-Abstand und Weglänge höchstens 50 m sind. Androids Reach prüft lediglich, ob das erste Bein schon eine Fahrt ist. Kein Kürzen der Suche. | 3 · 1 T |
| 232 | Dubletten desselben Fahrzeugs | `TransitModels.swift`, `PlanModel.swift` | `PlanModels.kt`, `PlanViewModel.kt` | teilweise | uniqueRides wählt je Ein- und Ausstieg die früheste Ankunft, dann späteste Abfahrt. Android distinctBy(routeKey) bezieht Fußwege ein und vergleicht keine Ausstiegshalte. | 3 · 1 T |
| 233 | Rückwärtsfahrten ausschließen | `TransitModels.swift`, `TransitousClient.swift` | `PlanModels.kt`, `TransitousClient.kt` | gleich | runsBackwards lässt leere Wege und Distanzen unter 200 m in Ruhe. facing verwirft einen Weg nur wenn beide Enden näher am jeweils falschen Punkt sind. Cursor bleiben erhalten. | — |
| 234 | Schleifen in Schienenverläufen | `TransitModels.swift` | `LegShape.kt` | teilweise | withoutDetours prüft nacheinander zugeordnete Halte, Abstand ab 150 m, Faktor 3,5 und Mehrweg ab 1.000 m. Alternativen werden rekursiv bereinigt. Modusliste und Grenzkoordinaten prüfen. | 3 · 0,25 T |
| 235 | Direkter Fußweg | `TransitFilter.swift`, `PlanModel.swift` | `SmartRouting.kt`, `PlanViewModel.kt` | teilweise | walkIsAChoice nutzt 125 %, zehn Minuten und Tür-zu-Tür-Vergleich. Android überspringt merge bei leerer Fahrtliste und zeigt dann nur walkOnly statt der ersten Karte. | 3 · 0,5 T |
| 236 | Rückfahrt planen | `PlanModel.swift`, `PlanView.swift` | `PlanViewModel.kt`, `PlanScreen.kt` | teilweise | planReturn dreht Enden, Radien und Zwischenhalte und startet bei Ankunft. Kotlin sperrt den Knopf bei isDirect, Swift-Einstieg und Zurücknavigation auch für reine Fußwege prüfen. | 3 · 0,25 T |
| 238 | Zum Flug | `FlightPlan.swift`, `FlightViews.swift` | `FlightPlan.kt`, `FlightViews.kt` | teilweise | Beide prüfen Schengen, Handgepäck und Zugvergleich bis 900 km, FlightSheet bietet die IATA-Suche. Datum in fremder Zeitzone und Vorlesen der Zeitwahl prüfen. | 3 · 0,5 T |
| 242 | Kalenderfreigabe | `CalendarSuggestionViews.swift`, `CalendarSuggestions.swift` | `CalendarViews.kt`, `CalendarSuggestions.kt` | teilweise | Turn on löst die Berechtigungsabfrage aus. Not now speichert die Ablehnung. Android setzt dismissed auch bei verweigertem Zugriff, Verhalten nach Änderung der Systemfreigabe prüfen. | 3 · 0,25 T |
| 243 | Termine auswählen | `CalendarTrips.swift`, `CalendarSuggestions.swift` | `CalendarTrips.kt`, `CalendarSuggestions.kt` | teilweise | 36 h, maximal drei Vorschläge, keine Absagen oder Ganztagstermine. Android liest maximal 200 Einträge und nur EVENT_LOCATION, iOS zusätzlich strukturierte Koordinaten. | 3 · 0,5 T |
| 244 | Terminzeilen | `CalendarSuggestionViews.swift`, `PlaceSearchView.swift` | `CalendarViews.kt`, `PlanScreen.kt`, `PublitApp.kt` | teilweise | AppointmentRow ist in Plan und Zielsuche erreichbar, nearbyBoard verwendet CalendarTrips.next. Ladezustand nach dem Wechsel aus der Zielsuche prüfen. | 7 · 0,25 T |
| 245 | Zum Termin fahren | `CalendarSuggestions.swift`, `PlanModel.swift` | `CalendarSuggestions.kt`, `PlanViewModel.kt`, `PublitApp.kt` | teilweise | Wie AppState.route berücksichtigt timedRoute die früheste Ankunft jetzt +60 s und löscht alte Suchradien. PlanResetTest prüft überholte und zukünftige Termine. Kalenderrechte am Gerät prüfen. | 7 · 0,25 T |
| 246 | Rechtzeitig ankommen | `CalendarTrips.swift`, `CalendarSuggestionViews.swift` | `CalendarTrips.kt`, `CalendarViews.kt` | teilweise | latestOnTime nimmt die späteste nicht abgesagte Fahrt bis Zielzeit +30 s. Beide Banner zeigen Leave by oder No connection. Übergang bei laufender Suche prüfen. | 3 · 0,25 T |
| 247 | Kalenderdaten lokal | `CalendarSuggestions.swift`, `SearchHistoryStore.swift` | `CalendarSuggestions.kt`, `PlanViewModel.kt` | teilweise | Beide lesen Termine lokal und lösen den Ort nach Tipp auf. Die Suchhistorie speichert das gewählte Ziel. Hinweis in §8a von der Speicherung eines kompletten Termins abgrenzen. | 7 · 0,25 T |

## 9. Ortssuche

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 251 | Ortssuche und Trefferquellen | `PlaceSearchModel.swift` | `PlanViewModel.kt` | teilweise | PlanViewModel.query verzögert 300 ms, ruft Transitous auf und protokolliert Fehler nur, alte Treffer bleiben. Swift mischt Vorschläge nach Bereich und verarbeitet geteilte Links. | 3 · 1,5 T |
| 252 | Lokale Treffer gewichten | `PlaceSearchModel.swift`, `PlaceSearchRanking.swift` | `PlanViewModel.kt`, `SearchBias.kt` | teilweise | Beide kennen Abkürzungen und town stops. Kotlin query nutzt anchor auch bei Komma und hat keine needsWiderSearch-Wiederholung ohne Standort. | 3 · 0,5 T |
| 253 | Treffer anzeigen und speichern | `PlaceSearchView.swift` | `PlanScreen.kt` | teilweise | PlaceHitRow kennt Kategorie, Warnung, Speichern und No matches. PlaceSearch nutzt Bus oder Pin und setzt nur eine zuvor gewählte Rolle, kein leerer Ergebniszustand. | 3 · 1 T |
| 254 | Auf der Karte wählen | `ChooseOnMapView.swift`, `GoNowView.swift` | `ChooseOnMap.kt`, `PlanScreen.kt` | teilweise | Plan öffnet ChooseOnMap für Start und Ziel. GoNowScreen setzt chooseOnMap nicht, der Start ist fest. Swift erlaubt Kartenwahl auch für den abweichenden Start. | 3 · 0,5 T |

## 10. Routenoptionen

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 258 | Optionskacheln | `RouteOptionsView.swift` | `PlanScreen.kt`, `OptionTiles.kt` | teilweise | OptionTileGrid für Modi, Extras und Anfahrt, OptionChoiceRow für Grenzen. Kotlin setzt Schalter- und Auswahlrollen. Große Schrift und reduzierte Bewegung prüfen. | 7 · 0,5 T |
| 259 | Verkehrsmittel | `RouteOptionsView.swift` | `PlanScreen.kt`, `OptionTiles.kt` | teilweise | Beide sperren die letzte aktive Gruppe per locked und verwenden routeMode-Kennungen. Ansage des gesperrten Schalters prüfen. | 7 · 0,25 T |
| 260 | Anfahrt zur ersten Station | `RouteOptionsView.swift`, `Reach.swift` | `PlanScreen.kt`, `ParkAndRide.kt` | teilweise | FirstMile mit drei Optionen und Warnung bei Auto, ParkAndRide begrenzt zunächst auf 900 s. Alternative Fahrt nach erfolgloser Zufahrt prüfen. | 3 · 0,25 T |
| 261 | Umstiege begrenzen | `TransitFilter.swift`, `RouteOptionsView.swift` | `SmartRouting.kt`, `PlanScreen.kt` | teilweise | transferChoices bietet jeweils beliebig, direkt, eins oder zwei mit eigener Kennung. Ansage nach erneutem Öffnen prüfen. | 7 · 0,25 T |
| 262 | Gehzeit begrenzen | `TransitFilter.swift`, `RouteOptionsView.swift` | `SmartRouting.kt`, `PlanScreen.kt` | teilweise | walkChoices 5/10/15/20/30 min in OptionChoiceRow. Beide binden maxWalkMinutes. Auswahlstatus und Text bei großer Schrift prüfen. | 7 · 0,25 T |
| 263 | Barrierefrei, Sharing, Fahrrad | `RouteOptionsView.swift`, `TransitousClient.swift` | `PlanScreen.kt`, `TransitousClient.kt` | teilweise | Kacheln für wheelchair, sharing und bikeAlong. Beide senden requireBikeTransport bei eigenem Rad. Kombination mit Rollstuhl und Mietrad prüfen. | 3 · 0,5 T |
| 264 | Ohne Fernzüge | `TransitFilter.swift`, `OwnTicket.swift` | `SmartRouting.kt`, `OwnTickets.kt` | teilweise | regionalOnly entfernt Fernmodi, NIGHT_RAIL und RAIL und prüft nachträglich isLongDistance. Betreiber-Ausnahmen und gemischte Routen prüfen. | 3 · 0,5 T |
| 265 | Ohne Fernbusse | `TransitFilter.swift` | `SmartRouting.kt` | teilweise | noCoaches entfernt COACH im Request und isCoach filtert Antworten. Kennzeichnung von als BUS gelieferten Fernbussen abgleichen. | 3 · 0,25 T |
| 266 | Eigene Zeitkarten | `RouteOptionsView.swift` | `PlanScreen.kt` | teilweise | OwnTicketsView wertet alte und neue Tickets aus, markiert Auswahl semantisch. OwnTicketsScreen liest Pässe und zeigt nur ein Häkchen neben gewählten Karten. | 3 · 0,5 T |
| 267 | Gültigkeit je Fahrzeug | `OwnTicket.swift` | `OwnTickets.kt` | teilweise | covers prüft jeden Abschnitt gegen mindestens eine gewählte Karte, mit StopArea und gesonderten Grenz- und Zusatztarifen. Grenzbahnhöfe einzeln abgleichen. | 3 · 1 T |
| 268 | Modi nach Ticket einschränken | `TransitFilter.swift` | `SmartRouting.kt` | teilweise | transitModesValue entfernt excludedModes und den Sammelmodus RAIL. Android kennt die Leermeldung zu fehlender Ticketdeckung. Zusammenspiel mit Schnellfiltern prüfen. | 3 · 0,25 T |
| 269 | Vergleich mit Straße | `RouteOptionsView.swift`, `TransitFilter.swift` | `PlanScreen.kt`, `SmartRouting.kt` | teilweise | StreetComparison und Other ways existieren. Nur im Zweig ohne modeTiles stehen schneller/langsamer und die Warnung vor fehlender Parkplatzsuche. | 3 · 0,5 T |
| 270 | Zurücksetzen und Übernehmen | `RouteOptionsView.swift` | `PlanScreen.kt` | teilweise | Reset behält compareStreetModes. Swift übernimmt Änderungen bei onDisappear, Android nur per Done. Zurück verwirft den Entwurf. | 3 · 0,25 T |

## 11. Smart Routing

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 274 | Smart Routing schalten | `SmartRoutingViews.swift` | `PlanScreen.kt` | teilweise | SmartRoutingSettings aktiviert Lernen und Warnungen. ChangesCard bleibt sichtbar, Feels like ist an isEnabled gebunden. Aktualisierung der bereits offenen Liste prüfen. | 3 · 0,5 T |
| 275 | Unterlegene Wege entfernen | `SmartRouting.swift` | `SmartRouting.kt` | teilweise | pruned berücksichtigt Zeiten, Umstiege und Gehzeit, danach withoutTwins. Grenzwerte bei starkem Zeitgewinn und ausgefallenen Verbindungen prüfen. | 3 · 0,25 T |
| 276 | Gefühlte Fahrzeit | `SmartRouting.swift` | `SmartRouting.kt` | teilweise | feltMinutes gewichtet Warten mit 1,7, Gehen mit 1,65, Wechsel mit 15 min sowie Ausfallrisiko. Bedienung und Rundung des Reglers prüfen. | 3 · 0,25 T |
| 277 | Zeitpuffer und eigenes Tempo | `SmartRoutingViews.swift`, `WalkingPace.swift`, `CyclingPace.swift` | `PlanScreen.kt`, `WalkingPace.kt`, `CyclingPace.kt` | teilweise | Extra time und Avoid steep walks vorhanden. Android misst mit Health Connect, Swift verwendet HealthKit. Fehlende Berechtigungen und alternative Messung prüfen. | 3 · 0,5 T |
| 278 | Umstiegschance und Durchbindung | `SmartRouting.swift`, `DelayHistory.swift` | `SmartRouting.kt`, `DelayHistory.kt`, `PlanModels.kt`, `RouteBuilder.kt` | teilweise | isThroughRun erkennt interlineWithPreviousLeg und identische Fahrt-IDs wie Swift. make zählt Durchbindungen nicht als Umstieg. ChangeChanceTest und RouteBuilderTest prüfen 100 % und null Wechsel. Ansage offen. | 7 · 0,25 T |
| 279 | Verkehrslage für Busse | `RoadTraffic.swift`, `SmartRoutingViews.swift` | `SmartRouting.kt`, `PlanScreen.kt` | fehlt | iOS berechnet optional beyondHistory aus Apple-Verkehrsdaten. Kotlin chance berücksichtigt keine Straßenlage, SmartRoutingSettings hat dafür keinen Anbieter oder Schalter. | 3 · 4 T |
| 280 | Aus Fahrten lernen | `TripLearning.swift`, `TripLearningSession.swift` | `TripLearning.kt`, `ChangeAlerts.kt` | teilweise | Beide beobachten Umstiege lokal mit 40-m-Halteradius und begrenzen adjusted auf 0,01–0,99. Hintergrundbetrieb und Löschen der Beobachtungen auf Geräten prüfen. | 3 · 0,5 T |
| 281 | Anschlusswarnungen | `ChangeWatch.swift`, `ChangeRiskNotifier.swift` | `TripLearning.kt`, `ChangeAlerts.kt` | teilweise | ChangeWatch prüft Ausfall, 70-%-Grenze und erneute Warnung nach Verschlechterung um 15 Punkte. Zustellung und Öffnen nach Prozessende prüfen. | 3 · 0,5 T |
| 282 | Vorausschauende Alternativen | `Reroute.swift`, `RerouteNotifier.swift` | `Reroute.kt`, `ChangeAlerts.kt`, `GuideSearch.kt`, `TransitousClient.kt` | teilweise | RerouteNotifier.search verwendet PlanBudget.extra pro Halt und erhält Abbrüche sowie Start- und Zielhalt. PlanBudgetTest reserviert interaktive Plätze wie Swift. GuideSearchTest prüft IDs und erschöpftes Budget. Stationswechsel am Gerät prüfen. | 7 · 0,25 T |
| 283 | Umstiegsdetails | `SmartRoutingViews.swift` | `PlanScreen.kt` | teilweise | ChangesCard nennt Sicherheit, Quelle, Reserve und Ersatz ab 60 s später. Swift ergänzt den Einfluss des Verkehrs. Kotlin zeigt dafür keine zusätzliche Zeile. | 3 · 0,5 T |
| 284 | Mindestzeit für Umstiege | `TransferWalk.swift`, `TransitousClient.swift` | `TransferWalk.kt`, `TransitousClient.kt` | gleich | minTransferTime=2. natural kürzt ausschließlich 120-s-Gehwege positiver Länge zwischen Fahrten auf mindestens eine volle Minute, mit 1,2 m/s bei ungültigem Tempo, inklusive Soll- und Ist-Ankunft. | — |
| 285 | Umstiegskarte | `TransferCard.swift`, `TransferRisk.swift` | `PlanScreen.kt` | teilweise | Beide zeigen fehlende Reserve und nicht erreichbare Anschlüsse. Androids TransferCard zeigt die Gleise, aber nicht die expliziten Plattformwechsel und Live-Markierung von Swift. | 3 · 0,5 T |

## 12. Routendetail (Itinerary)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 289 | Übergang zum Detail | `PlanView.swift` | `PlanScreen.kt` | teilweise | Swift verbindet expandSource mit expands. Compose animateRoute animiert die Listenzeile, der opened-Zweig wechselt direkt zum Detail. | 7 · 0,5 T |
| 290 | Losgehen und Ankunft | `ItineraryDetailView.swift` | `PlanScreen.kt`, `StopGrouping.kt` | fehlt | LeaveHero aktualisiert alle 30 s. Android kennt Board here in Reach, ItineraryDetail zeigt nur Uhrzeit und Dauer. Kein gleichwertiger Countdown im Detail. | 3 · 0,5 T |
| 291 | Status im Detail | `ItineraryDetailView.swift` | `PlanScreen.kt`, `SavedTripScreen.kt` | teilweise | StatusBanner und aktualisierte Zeiten für gespeicherte Fahrten. Kotlin zeigt Aktualisierung und Offlinefehler in SavedTripScreen, im Plan nur Ausfälle und erste Meldung pro Fahrt. | 3 · 0,5 T |
| 292 | Routenkarte | `ItineraryDetailView.swift` | `PublitMap.kt`, `RoutesMapScreen.kt` | teilweise | RouteMap nutzt Linienfarbe und MapCamera.Fit über Pfad und Enden. Android zeichnet für Fußwege eine schmalere durchgezogene Linie statt Punkten. Der Bildschirmvergleich zeigt im dunklen Kartenstil wenig Kontrast bei Nebenstraßen. | 7 · 0,5 T |
| 293 | Störungen auf Routenkarte | `DisruptionMap.swift`, `ItineraryDetailView.swift` | `DisruptionMap.kt`, `PublitMap.kt` | teilweise | Wie DisruptionMarks berücksichtigt RouteMap die aktualisierten Abschnitte auch bei gleicher routeKey. DisruptionMapTest prüft einen neuen Ausfall. Farbwirkung am Gerät prüfen. | 7 · 0,25 T |
| 294 | Umstiegsmarkierungen | `RouteChangePoints.swift` | `PublitMap.kt` | teilweise | Swift liefert board und alight nach Abschnitt mit Fokus. RouteMap setzt kleine Punkte ab dem zweiten Einstieg sowie Start und Ziel, ohne getrennte Ausstiegsmarkierung. | 3 · 1 T |
| 295 | Einzelschritt auf Karte | `ItineraryDetailView.swift`, `RouteMapFocus.swift` | `PlanScreen.kt`, `LiveTrip.kt` | fehlt | Swift showLegOnMap und walkLegOnMap fokussieren den Abschnitt. Android hat Show on map im Live-Fußweg, beim Planen weder Taste noch Kartenfokus in StepRow. | 3 · 1,5 T |
| 296 | Auto oder Rad auf ganzer Strecke | `ItineraryDetailView.swift` | `PlanScreen.kt`, `TripActions.kt`, `DataExport.kt` | teilweise | Wie isBikeOrCar ersetzt ItineraryDetail Reiseaktionen durch Open in Maps bei reiner Rad- oder Autofahrt. Modussymbol und Name kommen aus ModeStyle. DirectModeTest nutzt plan_direct_modes. Externe App-Wahl am Gerät prüfen. | 7 · 0,25 T |
| 297 | Zeitleiste gespeicherter Fahrten | `ItineraryDetailView.swift`, `TripLineDiagram.swift` | `PlanScreen.kt`, `LiveTrip.kt` | teilweise | Beide nutzen TripLineDiagram mit Zeitfortschritt. Swift öffnet bei Fahren oder Warten den Fahrzeuglauf. Im Detail mit lineDestination bleibt die Android-Aktion leer. | 3 · 0,5 T |
| 298 | Stadtpräfix im Detail | `CityPrefix.swift`, `ItineraryDetailView.swift` | `CityPrefix.kt`, `PlanScreen.kt` | teilweise | CityPrefix vorhanden. TransitLeg schreibt bei Board at und Get off at den unveränderten Namen, ohne gemeinsamen Präfix zu entfernen. | 3 · 0,25 T |
| 299 | Schritte einer geplanten Fahrt | `ItineraryDetailView.swift` | `PlanScreen.kt`, `RouteSteps.kt` | teilweise | Durchgehende Schiene, Einstieg, Ausstieg, Zeit und Gleis vorhanden. Android TransitLeg zeigt nur die Anzahl der Zwischenhalte. Aufklappen, Fahrzeuglauf und weitere Meldungen fehlen. | 3 · 1,5 T |
| 300 | Auslastungsanzeige | `CrowdingRow.swift` | `CrowdingLine.kt` | teilweise | Auf beiden Seiten erscheint die Belegung nach Abschnitt mit Quellenhinweis, bei fehlendem Wert keine Zahl. Farben, Symbole und Ansage prüfen. | 7 · 0,25 T |
| 301 | NS-Prognose | `Crowding.swift`, `CrowdingRow.swift` | `Crowding.kt`, `CrowdingLine.kt` | teilweise | dayProvider und info liefern Fahrzeug, Wagen beim Einstieg und lengthChanges. Beide nennen NS forecast. Sonderfälle bei Zugteilungen prüfen. | 3 · 0,25 T |
| 302 | Schweizer Prognose | `Crowding.swift`, `CrowdingRow.swift` | `Crowding.kt`, `CrowdingLine.kt` | teilweise | isSwissTrain verlangt den Schweizer Feed. Beide zeigen opentransportdata.swiss und Klasse 2. Zuordnung im Grenzverkehr prüfen. | 3 · 0,25 T |
| 303 | Norwegen live | `Crowding.swift`, `CrowdingRow.swift` | `Crowding.kt`, `CrowdingLine.kt` | teilweise | Entur.journey extrahiert Kennung und Tag. Beide fragen in isLiveWindow nach, mit ET-Client-Name und Live-Quelle. Verhalten bei unvollständigen Halten prüfen. | 3 · 0,5 T |
| 304 | Auslastung zwischenspeichern | `Crowding.swift` | `Crowding.kt` | teilweise | Beide nutzen checked mit sechs Stunden für Tagesdateien und Zuordnung per tripIdDay. Fehler beim Ersetzen einer Datei und Grenzfälle der Betriebszeit prüfen. | 3 · 0,25 T |
| 305 | Einzelner Aussteigealarm | `ItineraryDetailView.swift` | `PlanScreen.kt`, `TripNotifications.kt` | teilweise | Swift toggle löscht einen gesetzten Alarm. Androids GetOffCard zeigt Reminder set, ruft beim erneuten Tippen aber wieder scheduleGetOff auf. | 3 · 0,25 T |
| 306 | Reihenfolge der Detailabschnitte | `ItineraryDetailView.swift` | `PlanScreen.kt` | teilweise | Karte, Umstiegshilfe, Schritte und Tickets folgen einander, bar steht außerhalb der LazyColumn. Abdeckung kommt vor dem Kopf, der abschließende Hinweis fehlt. | 7 · 0,25 T |
| 307 | Netze, Fahrpreise und Bezugsquellen | `TripActions.swift` | `TripActions.kt`, `PlanScreen.kt` | teilweise | TripTicketSections trennt Netze, Shops und unbekannte Betreiber. ConnectionTickets endet bei leeren links. FareCard zeigt Produkte separat. | 3 · 1 T |
| 308 | Ticket zum einzelnen Fahrtabschnitt | `TripActions.swift`, `ItineraryDetailView.swift` | `PlanScreen.kt`, `TripActions.kt` | fehlt | RideTicketButton öffnet genau den passenden Shop oder die Suche. Android TransitLeg bietet nur Routenänderungen, ConnectionTickets gilt für die gesamte Fahrt. | 3 · 0,5 T |
| 309 | Abdeckung und Smart Routing | `ItineraryDetailView.swift` | `PlanScreen.kt` | teilweise | Beide nutzen CoverageGuide.notices und Informationen zu Umstiegen. Swift unterdrückt die Abdeckung bei Rad und Auto, Kotlin ruft sie für jede Route auf. | 3 · 0,25 T |
| 310 | Aktionsleiste | `TripActions.swift` | `TripActions.kt`, `PlanScreen.kt` | teilweise | TripActionBar bietet Speichern, Kalender, Teilen, Erinnerung und Start bzw. Ende. Android hat keine entsprechende Reduktion der Starttaste bei großer Schrift. Sperrgründe in TripStatus vorhanden. | 7 · 0,5 T |
| 311 | Haftungshinweis | `ItineraryDetailView.swift` | `PlanScreen.kt` | fehlt | Swift schließt mit noGuaranteeNote ab. Kotlin endet nach FareCard und bar, der experimentelle Preishinweis deckt die allgemeine Aussage nicht ab. | 7 · 0,25 T |
| 312 | Zusammengesetzte Route aktualisieren (#437) | `RouteBuilder.swift`, `TripRefreshCoordinator.swift` | `RouteBuilder.kt`, `PlanModels.kt`, `TripActions.kt`, `TransitousClient.kt`, `SectionPlan.kt` | teilweise | Wie sameRide in Swift prüft refreshed alle Ausschnitte aus builtFrom, erneuert nur passende IDs und behält die Gesamt-ID. RouteBuilderTest prüft 2, 4 und 10 min Verspätung, andere Linien und Altbestand. Auf Gerät mit Feedwechsel prüfen. | 7 · 0,25 T |
| 313 | Laufende Fahrt bei Sperre | `LiveTripActivity.swift` | `TripNotifications.kt` | teilweise | iOS verwaltet staleDate, Hintergrundfrist und Ende drei Minuten nach Ankunft. Android aktualisiert die laufende Meldung ereignisbasiert und räumt nach fünf Minuten auf. Sperre und Energiesparen am Gerät prüfen. | 6 · 0,5 T |
| 314 | Halte statt Zeit | `LiveTripActivity.swift`, `TripActivityAttributes.swift` | `TripNotifications.kt` | teilweise | liveLeg und Phase.RIDING begrenzen Halte und Fahrzeuginfo auf die Fahrt. LiveTripTextTest mit plan_roma. iOS-only: LiveTripActivity.content greift am Schluss für lineName und legTime auf firstTransitLeg zurück. Wear-Anzeige prüfen. | 6 · 0,25 T |
| 315 | Robuste Live-Zuordnung | `LiveSources.swift`, `TransitousClient.swift` | `LiveSources.kt`, `TransitousClient.kt` | teilweise | LiveMatch.towards vergleicht Richtungen bei gleicher Linie. Beide haben Zeitlimits und Teilantworten. Fehlende Richtungen, Zeitüberschreitungen und Teildaten gemeinsam prüfen. | 3 · 0,5 T |
| 316 | Noch erreichbare verspätete Züge | `LateTrains.swift`, `PlanModel.swift` | `LateTrains.kt`, `PlanViewModel.kt` | teilweise | 30 min Rückblick mit PlanBudget.Extra. addLateTrains kann auch eine leere Liste ergänzen. Kotlin übernimmt Treffer nur bei found.isNotEmpty und dedupliziert über routeKey. | 3 · 0,5 T |
| 317 | Frühere Zubringer mit Wartezeit | `LongerWait.swift`, `PlanModel.swift` | `LongerWait.kt`, `PlanViewModel.kt` | teilweise | Vier Zusatzsuchen, je zwei Wege, 30 min Rückblick und 20 min Wartezeit. iOS kürzt bei boardingHere und prüft rideKey. Android ergänzt nach routeKey. | 3 · 0,5 T |
| 318 | Mit früherer Abfahrt Anschluss retten | `CatchEarlier.swift`, `PlanModel.swift` | `CatchEarlier.kt`, `PlanViewModel.kt` | teilweise | Unter 50 % Risikoerfolg, ab 70 % sicher, 120 s Puffer. Swift ergänzt mit addEarlierWays auch die Liste. Kotlin sucht auf Öffnen des Details, nicht als Listenergänzung. | 3 · 0,5 T |
| 319 | Anders weiterfahren | `LegChangeView.swift`, `ItineraryDetailView.swift` | `RouteChange.kt`, `PlanScreen.kt`, `ShareLinks.kt`, `RouteBuilder.kt`, `PublitApp.kt` | teilweise | SharedRoute übergibt wie Swift p0 bis p5, RouteBuilder.assemble prüft Schnitt und Quelle. RouteBuilderTest deckt ungültige Verweise und Fußwege ab. Bearbeitungsrechte canChange noch abgleichen. | 3 · 0,5 T |
| 320 | Gleiche Route zeitlich verschieben | `RouteShift.swift`, `ItineraryDetailView.swift` | `RouteShift.kt`, `PlanScreen.kt`, `SavedTripScreen.kt` | teilweise | Beide suchen Abschnitt für Abschnitt nach gleicher Linie. Swift prüft builtFrom oder gespeichert, Kotlin in Plan nur das Präfix der synthetischen ID. Wechsel zwischen Plan und Gespeichert prüfen. | 3 · 0,5 T |
| 321 | Nächsten Kurs nehmen | `RouteBuilder.swift`, `ItineraryDetailView.swift` | `RouteBuilder.kt`, `RouteChange.kt`, `PlanScreen.kt` | teilweise | SkipRide startet eine Minute später. LegSwipe und Chip sind vorhanden, anders als im alten Portierungsvermerk. Gestenrichtung bei RTL und Rückkehr nach Fehlermeldung prüfen. | 7 · 0,5 T |
| 322 | Umsteigepunkt ändern | `ChangePointView.swift` | `RouteChange.kt`, `RouteBuilder.kt` | teilweise | exitStops ergänzt den gesamten Fahrzeuglauf. Android erlaubt auch chooseOnMap, übernimmt bei freier Suche jedoch nur Ort und Koordinate. Halte-ID und Beschränkung bei gespeicherter Route prüfen. | 3 · 0,5 T |
| 323 | Abschnittsplaner | `SectionPlanView.swift`, `SectionPlanModel.swift` | `SectionPlanScreen.kt`, `SectionPlanModel.kt` | teilweise | Beide übernehmen Zwischenhalte und Zielzeit, erlauben sechs Orte, prefetchIndependent lädt unabhängige Abschnitte. Androids Query übergibt Koordinaten ohne die PlanStops-Kennungen. | 3 · 1 T |
| 324 | Abschnitt an einem Halt teilen | `SectionPlanModel.swift` | `SectionPlanModel.kt` | teilweise | split setzt Aufenthalt null, löst die Fixierung und kopiert Modus und Optionen. Kotlin speichert nur Endpoint.At mit Koordinate, Swift auch parentId oder stopId. | 3 · 0,5 T |
| 325 | Späteste Ankunft je Ort | `SectionPlanModel.swift`, `SectionPlanStopViews.swift` | `SectionPlanModel.kt`, `SectionPlanScreen.kt` | teilweise | setArriveBy und lateness lösen Rückwärtssuche und Korrektur aus. Android verschiebt eine vor der Reise gewählte Uhrzeit teils auf den nächsten Tag. Tageswechsel prüfen. | 3 · 0,5 T |
| 326 | Unplausible Direktwege | `TransitousClient.swift` | `TransitousClient.kt` | gleich | plausibleStreetRoute akzeptiert bis einschließlich 1.000 m jede Zeit, darüber mindestens Luftlinie geteilt durch 45, 15 bzw. 4 m/s für Auto, Rad bzw. andere Modi. Filtert in streetRoutes. | — |
| 327 | Übernachtung | `SectionPlanModel.swift`, `SectionPlanStopViews.swift` | `SectionPlan.kt`, `SectionPlanScreen.kt` | teilweise | nextMorning wählt 09:00 am nächsten Kalendertag, Tagesköpfe und explizite Abfahrt sind vorhanden. Sommerzeitwechsel und Rückweg mit Übernachtung prüfen. | 3 · 0,5 T |
| 328 | Optionen je Abschnitt | `SectionPlanSectionViews.swift`, `SectionPlanModel.swift` | `SectionPlanScreen.kt`, `SectionPlan.kt` | teilweise | OptionsMenu umfasst Fernzüge, Fernbus, Wechsel, barrierefrei und Fahrrad. Beide kennzeichnen aktive Optionen. Kombination mit globalen Vorgaben prüfen. | 3 · 0,5 T |
| 329 | Verbindung fixieren | `SectionPlanModel.swift`, `SectionPlanSectionViews.swift` | `SectionPlanModel.kt`, `SectionPlanScreen.kt` | teilweise | setPinned hält die Auswahl. Plan again löst die Bindung bei verpasstem Anschluss. Ticketabschnitte sind gesondert behandelt. Vorherigen Ort ändern und neu laden prüfen. | 3 · 0,5 T |
| 330 | Zeit am Umstieg | `SectionPlanModel.swift`, `SectionPlanStopViews.swift` | `SectionPlan.kt`, `SectionPlanScreen.kt` | teilweise | minimumChange addiert bei zwei angrenzenden Fahrten 180 s und ab mehr als 50 m den Gehweg mit 1 m/s. Darstellung bei festem Aufenthalt und Konflikt prüfen. | 3 · 0,25 T |
| 331 | Preis der Abschnitte | `SectionPlanModel.swift`, `SectionPlanView.swift` | `SectionPlan.kt`, `SectionPlanScreen.kt` | teilweise | price und sum zählen nur Fahrten, fehlender Betrag oder gemischte Währung ergeben keinen Preis. Beide nennen die Schätzung semantisch. Kotlin konvertiert die Summe zurück zu Double. | 3 · 0,25 T |
| 332 | Einfügen und Umkehren | `SectionPlanModel.swift` | `SectionPlanModel.kt`, `SectionPlanScreen.kt` | teilweise | insertStop und reverse übernehmen Reihenfolge und Abschnittsoptionen, Zeitbindungen werden beim Umkehren gelöscht. Mit fixierter Teilfahrt und Ticket prüfen. | 3 · 0,5 T |
| 333 | Abschnittsentwürfe | `SectionPlanDrafts.swift`, `SectionPlanModel.swift` | `SectionPlan.kt`, `SectionPlanModel.kt` | teilweise | section-plans.json hält fünf aktuelle Entwürfe. restore entfernt abgelaufene Zeiten. Wiederherstellung von Haltekennungen und Fehler bei tmp.renameTo prüfen. | 3 · 0,5 T |

## 13. Gespeicherte Fahrt, Fahrt starten, Live-Fahrt (Guide)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 338 | Gespeicherte Fahrt öffnen | `SavedTripView.swift` | `SavedTripScreen.kt` | teilweise | runningWhenOpened und openedOnDetails trennen Details/Guide. Trip not found und Fehlertext vorhanden, laufende Aktualisierung siehe 358. | 7 · 0,25 T |
| 341 | Fußweg starten | `TripStore.swift` | `TripStore.kt`, `TripActions.kt` | teilweise | TripStore.saved vergleicht nur nichtleere IDs, sonst matchKey. LiveBarTest nutzt plan_direct_modes vom Folgetag. Startbeschriftung siehe TripActions.kt. | 7 · 0,25 T |
| 342 | Aktive Fahrt wechseln | `TripSession.swift` | `TripActions.kt` | teilweise | TripSession.start räumt previousFor vor dem Neustart auf. LiveBarTest prüft A → B, Stop und Entfernen von A. OS-Alarme auf Gerät prüfen. | 7 · 0,25 T |
| 343 | Sperrbildschirm und Alarme | `TripSession.swift` | `TripNotifications.kt` | teilweise | LiveTripActivity.start arbeitet mit Achtstundenfenster. showLive setzt sofort eine laufende Meldung. Get-off je Fahrt vorhanden, Berechtigungen prüfen. | 6 · 0,5 T |
| 344 | Beenden | `TripSession.swift` | `TripActions.kt` | teilweise | stop unterscheidet den Besitzer der laufenden Meldung und schützt gemeinsam genutzte Ausstiegsschlüssel. LiveBarTest prüft stale stop und Erhalt der gespeicherten Fahrt. BLE offen. | 7 · 0,25 T |
| 347 | Automatische Erkennung aktivieren | `AutoRideDetector.swift` | `SettingsScreen.kt` | fehlt | Keine iOS-Besuchsereignisse oder historische CoreMotion-Daten über das Android-Framework. Android-Alternative nur als eigener Opt-in konzipieren. | 6 · 2 T |
| 348 | Fahrten erkennen | `RideDetection.swift` | `Aboard.kt` | fehlt | Swift rideStart mit 90 s und 4 min Stand. Aboard sucht nach manueller Aktion ohne Aktivitätsverlauf. Alternative ohne Google-Dienste prüfen. | 6 · 4 T |
| 349 | Vorschlag und Zielwahl | `DetectedRideView.swift` | `AboardScreen.kt` | fehlt | AboardScreen führt manuell zur Zielwahl. Automatisches Angebot mit Sperrzeit und Ablauf fehlt. | 6 · 2 T |
| 352 | Aktive Fahrt und Ausblenden | `TripStore.swift` | `TripStore.kt`, `PublitApp.kt` | teilweise | State.current ist die einzige Auswahl für Store und Compose. Manuell gestartet auch fünf Tage vorher, sonst 30 min, bis +5 min. LiveBarTest prüft Überlappung, Verbergen und Neustart. Gesten auf Gerät prüfen. | 7 · 0,25 T |
| 355 | Kacheln, Panel und durchgehende Linie | `LiveTripView.swift` | `ui/LiveTrip.kt`, `TripGuide.kt` | teilweise | TripTile, TilePager, BottomSheetScaffold und TripLineDiagram entsprechen der Etappenwahl und dem Panel. Leere Fahrten zeigen einen Ausweg, abgebrochene Animationen geben die Steuerung frei. TripTilesTest prüft Gruppierung und leere Fahrt. In der kompakten Kachel endet das Ziel bei „Forschungszentr…“, im Panel ist es ganz zu lesen. Lange Namen und schnelle Gesten prüfen. | 7 · 0,5 T |
| 356 | Datenalter und Neuladen | `LiveFreshnessLine.swift` | `ui/LiveTrip.kt` | teilweise | LiveGlance auf beiden Seiten mit 60/150 s und manuellem Laden. Kotlin vergleicht ganze Sekunden, Swift Zeitintervalle. Textvergrößerung am Gerät prüfen. | 7 · 0,25 T |
| 357 | Bewertung | `ReviewPrompt.swift` | `ReviewPrompt.kt` | teilweise | Beide zählen drei Ankünfte bis +5 min und warten 120 Tage, Android öffnet Store über Intent. Storezustände prüfen. | 7 · 0,25 T |
| 358 | Guide aktualisieren | `LiveFreshnessLine.swift` | `SavedTripScreen.kt`, `TripNotifications.kt` | teilweise | Wie Energy.interval und LiveTripRefresher berücksichtigt OpenTripRefresh 25 s Frische und wechselt von 30 auf 60 s bei Sparmodus oder schwerer thermischer Last. LiveTripTextTest prüft beide Grenzen. Reaktivierung unter Energiesparen am Gerät prüfen. | 7 · 0,25 T |
| 359 | Kameraführung | `LiveTripView.swift` | `ui/LiveTrip.kt`, `GuideCamera.kt`, `PublitMap.kt` | teilweise | GuideCamera folgt nur beim aktuellen Gehen. Schwenken hält die Karte auch in der Vorschau an. „Auf Karte zeigen“ hebt das auf, Übersicht verwendet die aktuelle Etappe. Umwege per PlanBudget.extra in Swift-Rasterzellen, bei Fehler Direktdistanz. GuideCameraTest prüft Home–Harras, Kompass, Schwenken, Übersicht und Raster. Auf Gerät abgehen. | 7 · 0,25 T |
| 360 | Position im Tunnel | `RideEstimate.swift` | `RideLead.kt`, `RideEstimate.kt`, `RideMotion.kt`, `GetOffAlerts.kt`, `RideBasisLine.kt`, `ui/LiveTrip.kt` | teilweise | Wie RideEstimate unterscheidet RideBasisLine GPS, gezählte Halte, Live- und Fahrplanzeit. RideMotion verwendet den Beschleunigungssensor nur bei aktiver Standortüberwachung. RideEstimateTest prüft 21 Swift-Fälle. Tunnel, Sperrbildschirm und Zeitalarm am Gerät prüfen. | 7 · 0,25 T |
| 361 | Ausgang auf der Karte | `StationExits.swift` | `StationExits.kt`, `WalkGuide.kt`, `ui/LiveTrip.kt` | teilweise | Wie exitDoor in Swift übergibt WalkRoute die gewählte Tür mit Koordinate an GuideMap. StationExitsTest prüft A vor D sowie Übereinstimmung von Karte und Hinweis. Lesbarkeit im Bahnhof prüfen. | 7 · 0,25 T |
| 362 | Wagen und Ausgang im Guide | `ExitAdviceViews.swift` | `ExitAdvice.kt`, `GuideStageDetails.kt`, `GuideDetails.kt` | teilweise | Wie ExitAdviceRow nutzen WaitStageDetails und RideStageDetails dieselben Ausgänge und Korrekturen wie die Routendetails. GuideDetailsTest prüft Bahnhofsabgänge. Stationswahl vor Ort prüfen. | 7 · 0,25 T |
| 363 | Fußweg und Richtung | `WalkGuide.swift` | `WalkGuide.kt`, `ui/LiveTrip.kt`, `GuideDetails.kt` | teilweise | Wie Reach.isAtStop zeigt WalkStage bei höchstens 50 m und bekanntem Standort Board here statt Restgehzeit. GuideDetailsTest prüft 0, 50, 51 und NaN. Distanz unter GPS-Schwankungen prüfen. | 7 · 0,25 T |
| 364 | Warten und Einsteigen | `LiveTripView.swift` | `ui/LiveTrip.kt`, `GuideStageDetails.kt`, `GuideDetails.kt` | teilweise | Swift LiveTripView zeigt ExitAdviceRow, rideSummary und GetOffButton. WaitStageDetails enthält dieselben Aktionen. BoardingSteps gehört in Swift zu den Details. GuideDetailsTest prüft Erinnerung und 5-s-Grenze. Berechtigung am Gerät prüfen. | 7 · 0,25 T |
| 365 | Fahrzeug und Halte | `LiveTripView.swift` | `ui/LiveTrip.kt`, `GuideStageDetails.kt`, `GuideDetails.kt` | teilweise | RideStageDetails öffnet wie Swift den Fahrzeuglauf mit markiertem Ausstieg. GuideDetailsTest prüft Live-Korrektur und Schleifenhalt. Rücknavigation am Gerät prüfen. | 7 · 0,25 T |
| 366 | Ankunft | `LiveTripView.swift` | `ui/LiveTrip.kt` | teilweise | arriveSection bzw. ArriveStage und automatisches isFinished. Zielnähe und Zurücknavigation am Gerät prüfen. | 7 · 0,25 T |
| 367 | Umstiegshilfe | `StationViews.swift` | `ui/LiveTrip.kt`, `ChangeGuideCard.kt`, `ChangeGuide.kt` | teilweise | ChangeGuideCard zeigt Weg, Ebenen und Bahnsteige. ChangeGuideTest prüft plan, plan_muc und plan_park_ride. Nur iOS prüfen: Swift blendet den Hinweis bei Durchbindung nicht explizit aus. MapLibre und TalkBack auf Gerät prüfen. | 7 · 0,25 T |
| 368 | Nächster Halt gesperrt | `LiveTripActivity.swift` | `TripNotifications.kt` | teilweise | showLive verwendet GetOffAlerts.rideNote und optionale Resthalte. Sperrbildschirm und Uhr auf Gerät prüfen. | 6 · 0,5 T |
| 369 | Fortschritt und Halte auf der Karte | `TripTrace.swift` | `ui/LiveTrip.kt`, `TripTrace.kt` | teilweise | TripTrace.split trennt gefahrene und verbleibende Linie bis 300 m Abstand. GuideMap zeigt Halteringe und keine zweite Position bei Fahrzeug-GPS. TripTraceTest prüft die fünf Swift-Fälle. In der dunklen Demo bleiben Halteringe, Fortschritt und Standort unterscheidbar. Bei reduzierter Helligkeit prüfen. | 7 · 0,25 T |
| 370 | Sprachausgabe | `GuideVoice.swift` | `GuideVoice.kt`, `ui/LiveTrip.kt` | teilweise | GuideVoice nutzt transienten Audiofokus mit Absenkung und leert anstehende Ansagen beim Stopp. GuideCueSpeakerTest prüft Abbruch und TalkBack-Wechsel. Audiofokus und Bluetooth am Gerät prüfen. | 7 · 0,25 T |
| 371 | TalkBack und Hinweise | `CityGuide.swift` | `TripGuide.kt`, `ui/LiveTrip.kt` | teilweise | Wie CityGuide priorisiert cue Gleiswechsel vor Abbiegen und spricht kurze Hinweise nur einmal. RoundKey meldet den gewählten Zustand. GuideCueDelayTest prüft U6 Gleis 52, 15 und 30 m. TalkBack und dynamische Umschaltung auf Gerät prüfen. | 7 · 0,25 T |
| 372 | Abweichungen und Risiko | `LiveTripView.swift` | `SavedTripScreen.kt`, `GuideSearch.kt`, `ui/LiveTrip.kt` | teilweise | Wie searchFrom startet GuideSearch bei Risiko am Umstieg zur Ankunftszeit, bei Abweichung am Standort. Der Suchschlüssel trennt die Anschlüsse. GuideSearchTest prüft fehlendes GPS, Zielhalt und den Abbruch bei erschöpftem Budget. Standortwechsel am Gerät prüfen. | 7 · 0,25 T |
| 373 | Falsches Fahrzeug und verpasster Halt | `RideWatch.swift` | `RideWatch.kt` | teilweise | handle wertet Fixe aus, RideCheckCard bietet Bestätigung und Weiterplanung. Benachrichtigung unter Displaysperre und Doppelhinweise prüfen. | 6 · 0,5 T |
| 374 | Anderer Kurs | `RunSwitchWatch.swift` | `RunSwitchWatch.kt`, `RunSwitch.kt` | teilweise | Wie otherRun bewahrt RunSwitch.follow vorige Abschnitte und verschiebt Fußwege. RunSwitchTest prüft U1–4, erneuert nur benötigte Teile. Sensorwechsel im Fahrzeug prüfen. | 7 · 0,25 T |
| 375 | Verspätet im Fahrzeug | `TripGuide.swift` | `TripGuide.kt`, `ui/LiveTrip.kt` | teilweise | Wie stillAboard gilt das 30-min-Fenster. LiveTrip verwirft veraltete oder ungenaue Fixes vor der Prüfung. RideEstimateTest und RidePositionTest prüfen die Grenzen. Im verspäteten Fahrzeug nachprüfen. | 7 · 0,25 T |
| 376 | Sitze noch drin | `TripGuide.swift` | `TripGuide.kt` | teilweise | holdable, holdOver und AboardHold, 80 m und 30 min. StillOnBoardCard und Löschen der Wahl bei Ankunft auf Gerät prüfen. | 7 · 0,25 T |
| 377 | Andere Verbindung wählen | `LiveTripView.swift`, `CityGuide.swift` | `SavedTripScreen.kt`, `GuideSearch.kt`, `ui/LiveTrip.kt`, `TripGuide.kt` | teilweise | Wie AlternativeRow vergleicht AlternativeChoice die Ankunft und prüft beim Wechsel erneut. „Earlier connections“ (#486) sucht ab 20 min vor der Umstiegszeit bzw. jetzt, über PlanBudget.extra. GuideSearchTest übernimmt Build48Tests mit S1–S5, Ausfall und Fußweg. Lange Texte und Wechsel am Gerät prüfen. | 7 · 0,25 T |
| 378 | Schnellerer Weg | `CityGuide.swift` | `TripGuide.kt`, `GuideSearch.kt`, `ui/LiveTrip.kt`, `SavedTripScreen.kt` | teilweise | Wie FasterWay prüft worthLooking die 180 s. GuideSearch.routes läuft für beide Zusatzsuchen mit Optionen in PlanBudget.extra. FasterWayTest prüft Zeitgrenzen, GuideSearchTest die Reihenfolge. Auf Gerät mit Bewegung prüfen. | 7 · 0,25 T |
| 379 | Guide-Aktionen | `LiveTripView.swift` | `ui/LiveTrip.kt`, `TicketsScreen.kt` | teilweise | Wie LiveTripView bietet die Kopfzeile Minimieren, Ticketzugriff, Routendetails und Ende. Auch aus geteilten Fahrten öffnet sich der Fahrzeuglauf. TripTicketsTest und OnBoardPlanTest prüfen Schnellzugriff und getrenntes Beenden. TalkBack im Menü prüfen. | 7 · 0,25 T |

## 14. Tab „Tickets“

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 384 | Ticketgruppen | `PassWalletView.swift`, `TicketPass.swift` | `TicketsScreen.kt`, `TicketPass.kt` | teilweise | PassGroup.grouped sortiert in beiden nach Gültigkeit und Datum. Auf iOS sind die Gruppentitel als Überschriften markiert, in PassWalletScreen nur als Text. | 7 · 0,5 T |
| 385 | Leere Wallet | `PassWalletView.swift` | `TicketsScreen.kt` | teilweise | EmptyState, Add ticket und SoonBanner auf beiden Seiten. Bei ausschließlich alten Kontotickets prüft Android tickets.isNotEmpty, iOS currentTickets. | 5 · 0,5 T |
| 386 | Ticketkarte und Code | `PassCardView.swift` | `TicketsScreen.kt`, `TicketRecognizer.kt` | teilweise | CodeImage.Unavailable ersetzt den endlosen Ladezustand von PassCode. TicketCodeImageTest prüft EAN-13 ohne Original und leeren QR. Original und TalkBack auf Gerät prüfen. | 7 · 0,25 T |
| 387 | Code im Vollbild | `PassDetailView.swift` | `TicketsScreen.kt` | teilweise | FullScreenCodeView und fullCode zeigen Weiß bei maximaler Helligkeit. Android setzt das ganze Detail auch ohne Code auf volle Helligkeit und bietet nur Tippen oder Zurück zum Schließen. | 7 · 0,5 T |
| 388 | Archivieren und zurückholen | `PassWalletView.swift` | `TicketsScreen.kt` | teilweise | PassArchiveButton und PassCardItem wechseln nach isArchived zwischen archive und unarchive. Android fehlt die separate benannte Bedienungshilfen-Aktion am Listeneintrag. | 7 · 0,5 T |
| 389 | Archiv und Suche | `PassArchiveView.swift` | `TicketsScreen.kt` | teilweise | Beide filtern mit PassArchive.matches und bestätigen das Löschen. Android rendert bei null Treffern eine leere LazyColumn ohne „No matches.“ oder Monatsgruppen. | 5 · 0,5 T |
| 390 | Wallet aktualisieren | `WalletPassUpdates.swift`, `WalletPassRefresher.swift` | `WalletPassUpdates.kt` | teilweise | Beide prüfen nach 6 h bzw. manuell nach 60 s und behalten bei 304 den Pass. Der iOS-Delegate erlaubt eingeschränkte HTTPS-Umleitungen, Android sperrt alle. | 5 · 0,5 T |
| 393 | Importauswahl | `PassImportView.swift` | `TicketsScreen.kt` | teilweise | TicketArt und Lesefortschritt auf beiden Seiten. iOS wechselt von fraction(0.6) zu large, PassImportScreen füllt den Bildschirm und zeigt Fehler inline. | 7 · 0,5 T |
| 394 | Importquellen | `PassImportView.swift` | `TicketsScreen.kt`, `TicketVision.kt` | teilweise | Fotos und Dokumente sind auswählbar. iOS bietet den DocumentScanner an, canScanPaper ist false. Android prüft die 25 MB erst nach readBytes. | 5 · 2 T |
| 395 | Wallet-Datei | `WalletPassImport.swift` | `WalletPassImport.kt` | teilweise | Beide lesen pass.json und erhalten ISO-8859-1-Nutzdaten als Bytes. Vollständigkeit der importierten Felder und Fehlermeldungen für defekte Archive noch offen. | 5 · 0,5 T |
| 396 | PDF-Seite wählen | `TicketRecognizer.swift`, `PassImportView.swift` | `TicketRecognizer.kt`, `TicketsScreen.kt` | teilweise | uniqueTicket akzeptiert genau einen Treffer bis zwölf Seiten. Bei mehreren gibt es PagePicker bzw. eine LazyRow. Android benennt die Vorschaubilder für TalkBack nicht separat. | 7 · 0,5 T |
| 397 | Lokale Erkennung | `TicketTextParser.swift`, `TicketRecognizer.swift` | `TicketTextParser.kt`, `TicketRecognizer.kt` | teilweise | Beide filtern excludedDateWords und kennen KlimaTicket und Sparschiene. Vision und Android-OCR benötigen einen Vergleich mit denselben Dokumenten. | 5 · 1 T |
| 398 | PDF-Text und Bild kombinieren | `TicketRecognizer.swift` | `TicketRecognizer.kt` | fehlt | iOS führt über mergedLines ab drei eingebetteten Zeilen beide Quellen zusammen. Android scannt die gerenderte Seite ausschließlich per OCR. | 5 · 2 T |
| 401 | Ticket bearbeiten | `PassEditorView.swift` | `TicketsScreen.kt` | teilweise | Beide prüfen Ende vor Beginn und zeigen eine Vorschau. Android parst Datumsfreitext, ein unlesbarer Wert kann als null gespeichert werden. Den Farbfeldern fehlen Namen. | 5 · 0,5 T |
| 402 | Code wählen und entfernen | `PassEditorView.swift` | `TicketsScreen.kt` | teilweise | Beide warnen vor wechselnden Codes. codeSection erlaubt den einzelnen entfernten Code erneut auszuwählen, Android zeigt die Auswahl erst ab zwei Codes. | 5 · 0,5 T |
| 403 | Betreiberlogo | `LogoPickerView.swift` | `TicketsScreen.kt`, `OperatorLogos.kt` | teilweise | Beide bieten Wikimedia-Vorschläge und Entfernen. Android ruft lookup im Editor auf und bietet keinen PhotosPicker für ein eigenes Logo. | 5 · 0,5 T |
| 404 | Felder zuweisen | `TicketFieldMapper.swift` | `TicketsScreen.kt` | teilweise | iOS macht Textstücke auf der zoombaren Originalseite antippbar. PassEditorScreen zeigt höchstens 40 Textzeilen mit Menü ohne Position. | 5 · 2 T |
| 407 | Aktualisierungsstand | `PassDetailView.swift` | `TicketsScreen.kt` | teilweise | Bei webService zeigen beide „Updates automatically“ oder „Updated %@“. Android formatiert mit DateUtils ab Minuten, iOS mit named relative. Sprachvergleich offen. | 7 · 0,25 T |
| 408 | Um Ticket herum planen | `TicketRoutePlanView.swift`, `PassDetailView.swift` | `TicketsScreen.kt`, `TicketPlan.kt` | teilweise | iOS verlangt beide Enden und eine nicht archivierte Karte und öffnet die Abschnittsplanung. Android bietet getrennte An- oder Weiterreise schon bei einem Ende an. | 3 · 1 T |
| 409 | Original und Ticketaktionen | `PassDetailView.swift` | `TicketsScreen.kt` | teilweise | OriginalView, Bearbeiten und Löschen mit Rückfrage sind vorhanden. Bei entferntem Ticket geht Android zurück, iOS zeigt „Ticket deleted“. WalletButton ist plattformspezifisch. | 5 · 0,5 T |
| 412 | Tickets unterwegs | `TicketPass.swift`, `TripPassesView.swift` | `PassStore.kt`, `TicketsScreen.kt`, `ui/LiveTrip.kt` | teilweise | Wie offered ergänzt forTrip undatierte ungebundene und wiederverwendbare Karten nach gültigen Tickets. TripTicketsTest prüft Auswahl und Reihenfolge, QuickTicketButton öffnet Code, Details oder Import. Langdruck und Scan am Gerät prüfen. | 7 · 0,25 T |
| 415 | Shop-Priorität | `TicketLinks.swift` | `TicketLinks.kt` | teilweise | iOS prüft userLinked, Verbund und nationalRail. Android link nutzt eine kleinere knownShops-Liste erst nach der Website und kennt keine benutzerdefinierte Verknüpfung. | 5 · 2 T |
| 418 | Buchungsbereich für Testbetrieb | `CheckoutView.swift` | `AccountScreens.kt` | fehlt | TicketShopSection ist vom Kontokauf getrennt. ConnectionTickets kennt die Kontoangebote und Betreiberlinks, keinen separaten Test-Shop. | 5 · 0,5 T |
| 419 | Shop-Freigabe im Testbuild | `TicketShop.swift` | `AccountStore.kt` | fehlt | baseURL hängt an isTestBuild und configuredURL. Android ruft die Kontoschnittstelle auf, ohne entsprechenden Test-Shop-Schalter. | 5 · 0,5 T |
| 420 | Preis pro Fahrt | `CheckoutView.swift`, `CheckoutModel.swift` | `AccountScreens.kt` | fehlt | loadOffers ordnet Angebote per leg zu und markiert nicht abgedeckte Fahrten. Die Android-Kontoangebote ersetzen diese Teilstreckenansicht nicht. | 5 · 1 T |
| 421 | Anzahl Erwachsene | `CheckoutView.swift` | `AccountScreens.kt` | fehlt | Der Stepper 1–9 lädt über loadOffers neu. Android kennt nur die lokale Mengenwahl für Konto-Produkte. | 5 · 0,5 T |
| 422 | Reisende und Zustimmung | `CheckoutModel.swift` | `AccountScreens.kt` | fehlt | canPay prüft customer und termsAccepted und speichert Kontaktdaten lokal. Android nutzt beim Kontokauf nur holderName und holderBorn für persönliche Produkte. | 5 · 1 T |
| 423 | Shop-Rückkehr und Pässe | `CheckoutModel.swift` | `AccountStore.kt` | fehlt | paymentReturned und finish ordnen die Shop-Buchung zu und schreiben PDF oder Pass. Android /v1/orders aktualisiert Kontotickets, ohne den Shop-Rückweg. | 5 · 2 T |
| 424 | Teilbuchung und erneut versuchen | `CheckoutModel.swift`, `CheckoutView.swift` | `AccountScreens.kt` | fehlt | iOS unterscheidet failedLegs und pendingLegs mit erneutem finish. Android hat Kaufstatus für das Konto, keinen Shop-Teilabschluss. iOS-Fehler: saved steigt auch nach fehlgeschlagenem try? store.add. | 5 · 1 T |
| 425 | DB und Flix vorausfüllen | `ShopSearch.swift`, `TicketLinks.swift` | `TicketLinks.kt` | teilweise | Beide bauen dbURL und flixURL über zwei FlixCities-IDs. iOS schließt anhand TicketShopDirectory lokale Shops aus, Android nur über knownShops. | 5 · 0,5 T |
| 426 | Partnerprogramme | `TicketLinks.swift` | `TicketLinks.kt` | teilweise | Beide besitzen PartnerLinks.wrap. Nur iOS lädt und puffert v1/partners, die eingebauten Android-Vorlagen sind leer. | 5 · 0,5 T |
| 427 | Shop-Dienst | `TicketShop.swift` | `AccountStore.kt` | fehlt | iOS verwendet v1/offers, v1/checkout und complete. Android nutzt die Konto-API. Externe /v1/links-Serverlogik liegt außerhalb dieses Repos. | 5 · 1 T |
| 430 | Optionales Beta-Konto | `AccountViews.swift` | `AccountScreens.kt` | teilweise | BetaBadge und AccountBetaNotice erklären in beiden die optionale Anmeldung. Darstellung mit TalkBack und großer Schrift offen. | 7 · 0,25 T |
| 431 | Web-Anmeldung | `AccountStore.swift`, `AccountViews.swift` | `AccountStore.kt`, `AccountScreens.kt` | teilweise | Beide tauschen den Einmalcode über /v1/auth/oidc/exchange ein. Android öffnet den Browser, iOS eine private Systemsitzung. Abbruch und Rückkehr am Gerät prüfen. | 5 · 0,5 T |
| 432 | Kontoseite | `AccountViews.swift` | `AccountScreens.kt` | teilweise | Beide bestätigen Abmelden und Löschen. iOS listet hier aktuelle und bis zu 30 frühere Tickets, Android zeigt diese im Ticket-Tab. | 5 · 0,5 T |
| 433 | Orte und Routen synchronisieren | `AccountStore.swift`, `PublitAccount.swift` | `AccountStore.kt`, `PublitAccount.kt` | teilweise | syncNow lädt in beiden vor dem Upload, AccountSyncMapper behandelt Änderungen und Löschungen. Gleichzeitige Änderungen und Offline-Rückkehr mit zwei Geräten offen. | 5 · 1 T |
| 434 | Kontoticket kaufen | `AccountViews.swift`, `AccountStore.swift` | `AccountScreens.kt`, `AccountStore.kt` | teilweise | Beide prüfen coverage und öffnen Stripe. iOS-Fehler: products.count < offers.count blockiert mehrere Angebote desselben Produkts. Android zählt verschiedene productId. Zahlungsrückkehr ungetestet. | 5 · 0,5 T |
| 435 | Kontoticket vorzeigen | `AccountViews.swift` | `AccountScreens.kt` | teilweise | TimelineView und delay(10_000) erneuern den Live-Code. Beide bieten Gerätewechsel und zeigen Erstattung. Android lässt bei fehlendem Ticket nur die Kopfzeile stehen. Gerätewechsel prüfen. | 5 · 0,5 T |
| 436 | Kontotickets im Tab | `PassWalletView.swift`, `AccountViews.swift` | `TicketsScreen.kt`, `AccountScreens.kt` | teilweise | Android zeigt auch Past tickets. iOS-Fehler in list: „No current tickets“ bei leeren Passgruppen trotz gültigem Kontoticket. Android unterdrückt das, wertet aber alte Kontotickets für den Leerzustand mit. | 5 · 0,5 T |
| 439 | Frühere Tickets und App-Zuordnung | `TicketsView.swift`, `PassStore.swift` | `PassStore.kt`, `TicketLinks.kt` | fehlt | iOS hat importLegacy und LinkedTicketAppsView hinter der alten Funktion. Android speichert Pässe, ohne Altmigration oder Zuordnung je Betreiber. | 5 · 1 T |

## 15. Tab „Gespeichert“ (Saved)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 443 | Zuhause und Arbeit | `FavoritesView.swift` | `SavedScreen.kt` | teilweise | KeyRow und PlaceKeyRow öffnen die Route, langes Drücken bietet Ändern und Entfernen. iOS hat zusätzlich lastConnectionButton und Wischen. | 5 · 0,5 T |
| 444 | Eigene Kurzbefehle | `FavoritesView.swift` | `SavedScreen.kt` | teilweise | Beide erlauben Symbolwahl und Entfernen. Android nutzt moveActions im Menü ohne letzte Verbindung, iOS onMove und lastConnectionButton. | 5 · 0,5 T |
| 445 | Gespeicherte Verbindungen | `FavoritesView.swift`, `FavoritesStore.swift` | `SavedScreen.kt`, `FavoritesStore.kt` | teilweise | SavedConnectionRow lädt die nächste Abfahrt samt Linie und PlanStops. Die Android-Zeile zeigt nur die beiden Namen und den Rückweg im Menü. Für die Vorschau PlanBudget berücksichtigen. | 5 · 1 T |
| 446 | Richtungsgebundene Linie | `FavoritesView.swift`, `FavoritesStore.swift` | `SavedScreen.kt`, `FavoritesStore.kt` | teilweise | Beide verwenden directionId und matches. Die zwei nicht ausgefallenen Abfahrten sieht man auf Android erst nach Öffnen, nicht in der gespeicherten Zeile. | 5 · 0,5 T |
| 447 | Anstehende Fahrten | `FavoritesView.swift`, `SavedTripView.swift` | `SavedScreen.kt`, `SavedTripScreen.kt`, `TripActions.kt` | teilweise | SavedScreen nutzt TripSession.forget und showTimelines. Reach.savedLeaveText und RouteListTest prüfen den Countdown. SavedTripDeviceTest hat die Alarmzuordnung unter Android 15 im GitHub-Emulator geprüft. Tatsächliche Zustellung unter Doze offen. | 7 · 0,25 T |
| 448 | Orte und Adressidentität | `SavedPlace.swift`, `FavoritesView.swift` | `FavoritesStore.kt`, `SavedScreen.kt` | teilweise | sameSpotRadius und SAME_SPOT_RADIUS sind 30 m. Home/Work sind im Menü verfügbar, die Aktion für die letzte Verbindung fehlt. | 5 · 0,5 T |
| 449 | Statistik | `FavoritesView.swift`, `TravelStats.swift` | `SavedScreen.kt`, `TravelStats.kt` | teilweise | PastTripsScreen und PastTripsView zeigen Statistik und Verlauf. Beide äußeren Sichtbarkeitsprüfungen vergessen travelLog als einzige verbliebene Daten. iOS bietet zusätzlich planAgain für die Folgewoche. | 5 · 0,5 T |
| 450 | Jahresrückblick | `YearReview.swift`, `YearReviewView.swift` | `YearReview.kt`, `YearReviewScreen.kt` | teilweise | Beide ab drei Fahrten, im Januar bevorzugt das Vorjahr. sharePicture erzeugt ein PNG statt ShareLink. Bewegung reduzieren, Teilen und Ansagen am Gerät prüfen. | 7 · 0,5 T |
| 451 | Verlorene Zeit | `LostTime.swift` | `LostTime.kt` | teilweise | entry vergleicht plannedArrival mit dem Fahrtende. Entgegen dem Text reicht in beiden Implementierungen eine beliebige Echtzeitfahrt, hasRealtime bzw. none. Ausgefallene letzte Fahrt wird ausgeschlossen. Kartenansagen offen. | 5 · 0,5 T |
| 452 | Gespeicherte Station | `FavoritesView.swift` | `SavedScreen.kt` | teilweise | Beide SavedStopRow wählen aus zwölf Abfahrten die ersten zwei ohne Ausfall. Android fehlt CoverageMark und die gemeinsame Ansage der Zeiten. | 5 · 0,5 T |
| 453 | Leeres Gespeichert | `FavoritesView.swift` | `SavedScreen.kt` | teilweise | Bei vier leeren Sammlungen erscheint „Nothing else saved yet“. Android verwendet eine eigene Column ohne Hinweis auf Verbindungen aus Plan, iOS EmptyState. | 7 · 0,25 T |
| 454 | Pendelstrecke anlegen | `CommuteViews.swift`, `FavoritesView.swift` | `CommuteSheet.kt`, `SavedScreen.kt` | teilweise | Beide bieten Einrichtung zwischen Home und Work und Rückweg mit Vorschau. Android beginnt immer montags und gibt die abgekürzten Wochentage ohne volle Wochentagsnamen aus. | 7 · 0,5 T |
| 455 | Pendelstreckenliste | `FavoritesView.swift` | `SavedScreen.kt` | teilweise | Beide CommuteRow bevorzugen die gewählte Linie und bis zu drei Abfahrten. Android fragt mit Koordinaten, iOS ergänzt PlanStops mit Stations-IDs. Rückweg/Entfernen auf Android per Menü. | 5 · 0,5 T |
| 456 | Als Pendelstrecke speichern | `PlanView.swift`, `ItineraryDetailView.swift` | `PlanScreen.kt` | teilweise | commuteAction und commuteFor öffnen das Formular aus der Routendetailansicht. Die Zeitvorbelegung ist vorhanden, Stations-IDs und Zugänglichkeit des Speichern-Dialogs prüfen. | 5 · 0,5 T |
| 457 | Pendelstrecken lernen | `CommuteLearning.swift` | `Commute.kt` | teilweise | suggest und densest nutzen 42 Tage, vier verschiedene Tage, 60 min und 500 m. Bei negativen halben Rasterwerten unterscheiden sich rounded und roundToInt. | 5 · 0,5 T |
| 458 | Unterstützungshinweis | `SupportNudge.swift` | `SupportNudge.kt` | teilweise | Schwelle zehn Ankünfte, Ausblenden 180 Tage. Android öffnet die Webseite und hat keine Abfrage aktiver Store-Unterstützer. | 7 · 0,5 T |
| 459 | Eigene Reihenfolge | `FavoritesView.swift`, `FavoritesStore.swift` | `SavedScreen.kt`, `FavoritesStore.kt` | teilweise | Beide speichern Reihenfolgen getrennt, auf Android über moveActions um einen Platz. Direktes Ziehen wie onMove fehlt. | 5 · 1 T |
| 461 | Standort auf eingebetteten Karten | `TripView.swift` | `TripScreen.kt` | teilweise | TripMap zeichnet YouAreHere mit Blickrichtung und hat Vollbildkontrollen. TripScreen liefert MapHero die Streckenlinie, Haltepunkte und das Fahrzeug, keinen entsprechenden Standortkegel. | 4 · 1 T |

## 16. Einstellungen

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 465 | Einstellungssuche | `SettingsCategory.swift`, `SettingsView.swift` | `SettingsScreen.kt` | teilweise | SettingsCategory.search und leere Trefferliste in beiden. Android fasst die Stationseinstellungen unter Map zusammen und hat weniger Kategorien. | 7 · 0,5 T |
| 469 | Startseite der Einstellungen | `SettingsView.swift` | `SettingsScreen.kt`, `ui/Community.kt` | teilweise | CommunityCard, Tour, Problembericht und AccountSettingsRow sind verdrahtet. Android zeigt die Community-Aktionen untereinander, iOS CommunityTile nebeneinander. | 7 · 0,5 T |
| 470 | Startziel und Tickets-Tab | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | ticketsTab standardmäßig aktiv. BevelSegmented bietet nur Nearby und Plan, der Picker für eine gespeicherte Station fehlt. | 5 · 0,5 T |
| 471 | Reisehinweise und Zeitleiste | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Get-off alert steuert auch Fehlfahrt und Halteanzeige über usesLocation bzw. timeOnly. Android fasst den Hinweis mit Standorttext zusammen und ergänzt WatchLinkSettings. Ansage prüfen. | 7 · 0,5 T |
| 473 | Automatische Erkennung und Schätzung | `SettingsView.swift`, `RideDetectionSettings.swift` | `SettingsScreen.kt` | teilweise | iOS stellt estimateUnderground und RideDetectionSettingsSection bereit. Android bietet im gleichen Bereich GetOffAlert, RideWatch und Halteanzeige. Einstellungen für Schätzung und automatische Erkennung fehlen. | 7 · 2 T |
| 475 | Straßenverkehr bei Bussen | `SmartRoutingViews.swift` | `SettingsScreen.kt` | teilweise | SmartRoutingSettings und CalendarSettingsSection sind eingebunden. Für die iOS-Option zum Busverkehr fehlt auf Android der Schalter. | 3 · 1 T |
| 476 | Karte und Navigation | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Beide bieten Nearby-Karte und Ziel-App. Android führt unter MAP keine vergleichbare Auswahl für Kartenanbieter, POI und Fahrzeugbilder. | 7 · 1 T |
| 477 | Stationsoptionen | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Hidden stops, Hidden lines und Gewichtung liegen auf Android unter MAP. Es fehlen insbesondere stationPhotos und der zugehörige Datensparhinweis. | 4 · 1 T |
| 479 | Reiseoptionen und Kalender | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Beide verknüpfen Kalender und Lesehilfe mit den Reiseoptionen. Android nutzt ConnectionGuide als Dialog. Kalenderberechtigung und Rückkehr aus den Systemeinstellungen prüfen. | 7 · 0,5 T |
| 480 | Offline-Einstellungen öffnen | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | offline bzw. OFFLINE führt zur eigenen Ansicht. Suche und Navigation sind verdrahtet, Rückkehr mit erhaltenem Suchfokus noch offen. | 7 · 0,25 T |
| 481 | Kartenebenen in der Übersicht | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | iOS bindet mapOverviewLines und mapOverviewVehicles ein. Android hat in der Kategorie MAP keine entsprechenden Fernansichtsschalter. | 7 · 0,5 T |
| 482 | Gleise und Umstieg | `SettingsView.swift` | `SettingsScreen.kt`, `StopScreen.kt`, `ChangeGuideCard.kt` | teilweise | Wie in SettingsView sind Gleiskarte, Tafel je Gleis und Umstiegshilfe separat wählbar. PlatformGroupingTest und ChangeGuideTest prüfen Auswahl und Inhalt. Neuladen nach Wechsel am Gerät prüfen. | 7 · 0,25 T |
| 483 | Anbieter der Ortssuche | `SettingsView.swift` | `SettingsScreen.kt` | fehlt | Der Picker searchProvider mit optionalem Schlüssel hat keine Kategorie in SettingsCategory auf Android. Alternative Ortssuche ohne Google-Dienste prüfen. | 3 · 2 T |
| 484 | Tickets ohne Tab und Uhr | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Wenn der Tab aus ist, öffnet Android Tickets über General. WatchLinkSettings steuert Fahrten, keine dem watchTickets-Schalter entsprechende Ticketauswahl. | 6 · 1 T |
| 485 | Störungsmeldungen | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | lineAlerts und Disruptions on saved lines sind schaltbar. Android fragt ab API 33 POST_NOTIFICATIONS an und zeigt zusätzliche Alarmoptionen. Verhalten bei Ablehnung prüfen. | 7 · 0,5 T |
| 486 | Datenoptionen | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | extraLiveSources und Export sind vorhanden, die Quellenliste ist aufklappbar. Der iOS-Schalter exitNumbers und OwnTimetablesView fehlen. | 7 · 0,5 T |
| 487 | Diagnose | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Teilen, Problem melden und Löschen sind vorhanden. Android zählt per CrashLog.peek nur null oder einen Absturz, keine Hänger und Anfragefehler. | 7 · 1 T |
| 488 | Über Publit | `SettingsView.swift` | `SettingsScreen.kt` | teilweise | Beide zeigen App-Symbol, Motto, Links und korrigierten AGPL-Hinweis. Auf iOS fasst accessibilityElement den Kopf als Einheit zusammen. | 7 · 0,25 T |
| 491 | Wunschliste laden | `Wishes.swift` | `data/Community.kt` | teilweise | WishesClient.list sendet sort und voter an publit.eu/api/wishes. iOS verlangt id und title beim Dekodieren, Android verwendet bei fehlenden Werten 0 bzw. Leertext. | 7 · 0,5 T |
| 492 | Wunsch einreichen | `WishesView.swift` | `ui/Community.kt` | teilweise | Beide ab sechs Zeichen mit optionaler E-Mail und deaktivierter Autokorrektur. iOS wechselt nach Erfolg auf Neueste, Android lädt die bestehende Sortierung. | 7 · 0,25 T |
| 493 | Abstimmen und sortieren | `WishesView.swift` | `ui/Community.kt` | teilweise | BevelSegmented, toggleVote, Status und Wiederholen sind vorhanden. Im Android-WishesScreen fehlt das iOS-refreshable zum Herunterziehen. | 7 · 0,5 T |
| 494 | Abstimmungs-ID | `Wishes.swift` | `data/Community.kt` | teilweise | storedVoter erzeugt 24 Zeichen und akzeptiert 16–64 aus dem ASCII-Alphabet. Beide speichern unter publit.wishes.voter. Link und Bedienungshilfen am Gerät offen. | 7 · 0,25 T |
| 497 | Unterstützungsseite | `SupportView.swift` | `ui/Community.kt` | teilweise | Herz, Titel und der Satz zum Zweck sind in beiden enthalten. Android zeichnet das Herz dekorativ, Sprachausgabe und große Schrift prüfen. | 7 · 0,25 T |
| 498 | Monatliche Unterstützung | `SupportView.swift`, `Support.swift` | `SupportBilling.kt`, `ui/Community.kt` | teilweise | iOS zeigt monatliche Store-Produkte mit 300 Cent als Vorschlag. SupportBilling.webOnly führt zum Weblink ohne In-App-Abostufen. | 7 · 1 T |
| 499 | Einmalige Unterstützung | `SupportView.swift`, `Support.swift` | `SupportBilling.kt`, `data/Community.kt` | teilweise | Die Beträge sind als oneTimeCents definiert, doch Android liefert bei webOnly keine kaufbaren Angebote in der App. | 7 · 1 T |
| 500 | Dank und Aboverwaltung | `SupportView.swift` | `SupportBilling.kt`, `ui/Community.kt` | fehlt | iOS bindet activeMonthly und manageSubscriptionsSheet ein. Im Android-Webmodus bleiben activeMonthly und thanked leer. | 7 · 1 T |
| 501 | Käufe wiederherstellen | `SupportView.swift`, `SupportStore.swift` | `SupportBilling.kt`, `ui/Community.kt` | teilweise | Die Datenschutzseite ist erreichbar. AppStore.sync und Apple-Nutzungsbedingungen sind plattformspezifisch. Der Webmodus hat keinen Wiederherstellungsablauf. | 7 · 0,5 T |
| 502 | Unterstützungsprodukte | `Support.swift`, `SupportStore.swift` | `data/Community.kt`, `SupportBilling.kt` | teilweise | Präfix, monatliche Beträge und Trinkgelder sind identisch definiert. Android verarbeitet keine Store-Transaktionen wie SupportStore.start. | 7 · 1 T |
| 506 | Eigener Fahrplan per URL oder ZIP | `OwnTimetablesView.swift`, `OwnTimetableStore.swift` | `SettingsScreen.kt`, `OfflineAreaStore.kt` | fehlt | OwnTimetableStore.address erzwingt HTTPS, die Ansicht bietet Dateiauswahl. Android kennt nur das vorgegebene Länderangebot über CATALOG_URL. | 5 · 1 T |
| 507 | Größen- und Fehlerprüfung | `GTFSImport.swift`, `OwnTimetableStore.swift` | `OfflineAreaStore.kt` | fehlt | LimitedDownload und GTFSImport begrenzen ZIP auf 50 und Einzeldateien auf 300 MiB. Android OfflineDownload prüft nur vorkompilierte Landesdateien. | 5 · 1 T |
| 508 | Lokales GTFS einlesen | `GTFSImport.swift`, `GTFSCSV.swift` | `OfflinePack.kt` | fehlt | iOS liest stops, routes, trips, stop_times und Dienstausnahmen. OfflinePack öffnet ein vorbereitetes Binärformat ohne CSV-Import. | 5 · 3 T |
| 509 | Eigene Fahrpläne verwalten | `OwnTimetablesView.swift` | `OfflineTimetablesScreen.kt` | fehlt | iOS zeigt stopCount, routeCount, tripCount, Herkunft und Leerzustand für eigene Quellen. Android AreaCard verwaltet nur Länderpakete. | 5 · 1 T |
| 510 | Eigene Abfahrten anzeigen | `OwnTimetableStore.swift`, `OwnTimetablesView.swift` | `OfflineAnswers.kt` | fehlt | iOS sucht eigene fahrplanmäßige Abfahrten im Radius und kennzeichnet sie. Android beantwortet Anfragen aus Länderpaketen ohne Beimischung eigener Daten. | 4 · 2 T |
| 514 | Länderliste | `OfflineAreaStore.swift`, `OfflineTimetablesView.swift` | `OfflineAreaStore.kt`, `OfflineTimetablesScreen.kt` | teilweise | Beide sortieren nach Abfahrten in der Umgebung und dann nach Namen. OfflineTimetablesScreen bietet bei Fehler erneut Laden. Grenzregion und große Schrift prüfen. | 7 · 0,5 T |
| 515 | Offline-Vorschlag in Plan | `OfflineCard.swift`, `OfflineSuggestion.swift` | `OfflineCard.kt`, `OfflineSuggestion.kt` | teilweise | Beide merken das Schließen pro Land und zeigen Fortschritt. Android wartet höchstens drei Sekunden auf die erste Position, iOS reagiert auf Änderungen des Standortstatus. | 3 · 0,5 T |
| 516 | Download sicher installieren | `OfflineAreaStore.swift`, `OfflineLibrary.swift` | `OfflineAreaStore.kt`, `OfflineLibrary.kt` | teilweise | Beide prüfen Länge und SHA-256 vor install und prüfen Abbruch. Android benennt die Datei um. iOS-Risiko: removeItem vor moveItem kann beim Fehler die bisherige Datei verlieren. Abbruch beim Ersetzen prüfen. | 7 · 0,5 T |
| 517 | Pakete verwalten | `OfflineTimetablesView.swift` | `OfflineTimetablesScreen.kt` | teilweise | Beide zeigen Ablauf, Quellen und Update. Android nutzt eine Löschtaste und begrenzt die Quellen auf sechs Zeilen. Lange Lizenzangaben prüfen. | 7 · 0,5 T |
| 518 | Automatische Aktualisierung | `OfflineAreaStore.swift` | `OfflineAreaStore.kt` | teilweise | updateIfDue prüft jeweils mehr als sechs Tage. iOS untersagt teure und eingeschränkte Netzwerke am Request, Android prüft isActiveNetworkMetered vor dem Abruf, ohne erneute Prüfung beim Netzwechsel. | 7 · 0,5 T |
| 519 | Ablage ohne Backup | `OfflineLibrary.swift` | `OfflineAreaStore.kt` | teilweise | isExcludedFromBackup und noBackupFilesDir halten Länderdateien aus Sicherungen heraus. Den Backup-Ausschluss und Katalogabruf auf Geräten prüfen. | 7 · 0,25 T |

## 17. Benachrichtigungen (alle lokal, kein Push-Server)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 525 | Losgehen-Erinnerung | `LeaveReminder.swift` | `TripNotifications.kt` | teilweise | scheduleLeave und followLeave verwenden den mitwandernden Alarm mit 30-s-Grenze. Swift fügt für Fahrten über acht Stunden Vorlauf einen Hinweis zum Öffnen hinzu. Doze testen. | 6 · 0,5 T |
| 526 | Ausstieg nach Halt oder Zeit | `GetOffWatch.swift` | `GetOffWatch.kt` | teilweise | Beide isDue prüfen ein oder zwei Halte sowie 400 m nach dem vorletzten Halt. Den separaten Sensorpfad ohne GPS gibt es nur in Swift, siehe 360. | 6 · 0,5 T |
| 527 | Falsches Fahrzeug und verpasster Halt | `RideWatch.swift` | `RideWatch.kt` | teilweise | Beide verarbeiten Standortdaten der Live-Fahrt und merken bestätigte oder bereits gemeldete Fälle. Zustellung und Rückkehr zur richtigen Fahrt bei gesperrtem Telefon prüfen. | 6 · 0,5 T |
| 529 | Ausstieg im Hintergrund | `GetOffAlerts.swift` | `GetOffAlerts.kt` | teilweise | Swift nutzt follow für GPS und Schätzungen. GetOffService verarbeitet GPS und Netz im Vordergrunddienst, Uhrzeitalarm als Rückfall. Empfang ohne Fix siehe 360. | 6 · 0,5 T |
| 530 | Mitteilung über erkannte Fahrt | `AutoRideDetector.swift` | `RideWatch.kt` | fehlt | AutoRideDetector.check sucht eine neue Fahrt nach Bewegung. RideWatch überwacht nur eine gestartete Fahrt. Automatischer Vorschlag fehlt, siehe 347–349. | 6 · 2 T |
| 531 | Anschluss gefährdet | `ChangeWatch.swift` | `TripLearning.kt` | teilweise | ChangeWatch.due bewertet Ausfall oder unter 70 % mit Verschlechterung, lostSeconds ab 60 s oder onFoot. Zusammenwirken mit Umplanung und Alarmzustellung offen. | 6 · 0,5 T |
| 532 | Gleiswechsel und Ausfall | `TripChangeAlert.swift` | `ChangeAlerts.kt`, `TripChanges.kt` | teilweise | TripChangeAlert.follow vergleicht nach erfolgreicher Übernahme alter und neuer Fahrt über TripChanges.between. TripChangesTest prüft U6 51 → 52, Ausfallvorrang, Duplikate und Abfahrt. Zustellung im Standby offen. | 7 · 0,25 T |
| 533 | Bessere Verbindung | `Reroute.swift` | `Reroute.kt` | teilweise | reason und shouldOffer priorisieren Ausfall und Anschluss vor fünf Minuten Verspätung. Zehn Minuten Wiederholsperre, fünfzehn nach Ablehnung. Zustellung im Hintergrund prüfen. | 6 · 0,5 T |
| 534 | Pendleralarm | `CommuteMonitor.swift` | `CommuteAlerts.kt` | teilweise | check plant mit leaveLead und meldet Verspätung oder Ausfall. Android hängt am Alarm von LineAlerts. Ruhemodus und Verschieben geplanter Meldungen am Gerät prüfen. | 6 · 0,5 T |
| 535 | Störung auf gemerkter Linie | `LineAlertMonitor.swift` | `LineAlerts.kt` | teilweise | Beide check-Funktionen sperren 15 min gegen Doppelabrufe. Android nutzt ungenaue Alarme und einen lokalen Verlauf für Fingerabdrücke. Neustart prüfen. | 6 · 0,5 T |
| 536 | Fortlaufende Meldung | `LiveTripActivity.swift` | `TripNotifications.kt` | teilweise | start und update entsprechen showLive. Android verwendet eine einzelne laufende Navigationsmeldung plus Wear-Übertragung. Mehrere parallele Aktivitäten und Ablauf siehe 546. | 6 · 0,5 T |
| 537 | Zeitpunkt der Berechtigungsfrage | `LeaveReminder.swift` | `TripActions.kt` | teilweise | Swift fragt beim Planen der Erinnerung. withNotifications umfasst auch den Fahrtstart. Hinzu kommen kontextbezogene Anfragen für Pendel- und Linienalarme auf Android 13+. | 6 · 0,5 T |

## 18. Widgets, Live Activity und CarPlay (`Widgets/`, `Sources/CarPlay/`)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 541 | Hintergründe und getönte Widgets | `ShortcutsWidget.swift` | `NearbyWidget.kt` | teilweise | Swift nutzt Palette.surface und WidgetIconPlate. Glance nutzt dynamische Farbressourcen mit publit_ground. Kontrast unter Launcher-Farben am Gerät prüfen. | 7 · 0,5 T |
| 542 | Widget für eine Station | `DeparturesWidget.swift` | `DeparturesWidget.kt` | teilweise | Beide bieten Stoppsuche, leere Liste, gespeicherte Daten und Sprung zur Tafel. Swift lädt bis 30 Einträge und erstellt eine Timeline, Android bis zwölf Uhrzeiten pro Abruf. | 6 · 1 T |
| 543 | Widget mit Schnellzielen | `ShortcutsWidget.swift` | `ShortcutsWidget.kt` | teilweise | Beide begrenzen auf vier Ziele. tiles nimmt Rollen und gespeicherte Kurzbefehle automatisch. Widget-spezifische Suche und freie Auswahl fehlen. | 6 · 1 T |
| 544 | Route als Systemsteuerung | `RouteControl.swift` | `LauncherShortcuts.kt` | fehlt | ControlWidgetButton führt OpenShortcutIntent aus. Android erzeugt Launcher-Verknüpfungen, besitzt aber keine konfigurierbare Schnelleinstellung für eine Route. | 6 · 1 T |
| 545 | Standort im Nearby-Widget | `OneShotLocator.swift` | `NearbyWidget.kt`, `WidgetPosition.kt` | teilweise | Wie OneShotLocator sofort unter 120 s, sonst nach höchstens 8 s Rückfall unter 30 min ohne Entfernung. WidgetPositionTest prüft 119/120/1799/1800 und Cache-Zeit. Hintergrundrechte und Launcher offen. | 6 · 0,5 T |
| 546 | Aktive Fahrt am Sperrbildschirm | `PublitWidgets.swift` | `TripNotifications.kt` | teilweise | TripLiveActivity und showLive zeigen Etappe, Countdown oder Halte, Gleis und Ticketzugriff. Android 16 nutzt ProgressStyle, ältere Versionen normale Meldungen. Dynamic Island selbst ist Apple-exklusiv. Gerätesicht und Ablauf prüfen. | 6 · 0,75 T |
| 547 | CarPlay | `CarPlayBoard.swift` | `MainActivity.kt` | auf Android nicht möglich | CarPlayBoard liefert reine Leselisten für die CarPlay-Szene. Android kann diese Apple-Schnittstelle nicht hosten. Im Manifest gibt es auch keine Android-Auto-App. | — |

## 19. Siri / Kurzbefehle (`PublitIntents`)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 553 | Route zu einem Ort per Kurzbefehl | `PublitIntents.swift` | `LauncherShortcuts.kt` | teilweise | GoToPlaceIntent akzeptiert einen gesuchten Ort. Android veröffentlicht feste Ziele über ShortcutsWidget.tiles, freie Ziele nur über Plan-Links. | 6 · 0,75 T |
| 554 | Haltestellen im Umkreis als Ergebnis | `PublitIntents.swift` | `LauncherShortcuts.kt` | fehlt | StopsNearbyIntent liefert bei wählbarem Standort und Radius eine Liste von StopEntity. Die Launcher-Verknüpfungen liefern keine Ergebnisliste. | 6 · 1 T |
| 555 | Nächste Abfahrten per Sprache | `PublitIntents.swift` | `NearbyWidget.kt` | fehlt | DeparturesNearbyIntent sucht eine Station im 800-m-Radius und spricht. NearbyWidget zeigt Stationen an, liefert keine Dialogantwort. | 6 · 1 T |
| 556 | Tafel einer Station vorlesen | `PublitIntents.swift` | `DeparturesWidget.kt` | fehlt | NextDeparturesIntent.sentence gibt Zeiten und Ausfälle als Antwort zurück. Android zeigt die gewählte Tafel nur im Widget oder in der App. | 6 · 0,75 T |
| 557 | Nach Hause oder zur Arbeit | `PublitIntents.swift` | `PublitApp.kt` | teilweise | GoHomeIntent und GoToWorkIntent entsprechen go: mit Planstart oder Wechsel zu Saved. Android erzeugt Launcher-Ziele nur bei vorhandener Rolle. Sprachaktivierung offen. | 6 · 0,5 T |
| 558 | Standardticket per Kurzbefehl | `PublitIntents.swift` | `LauncherShortcuts.kt` | fehlt | ShowTicketIntent öffnet das Ticket. LauncherShortcuts.update erzeugt nur Routenziele, kein Ticketziel. | 6 · 0,5 T |
| 559 | Siri-Beispielsätze | `PublitIntents.swift` | `LauncherShortcuts.kt` | auf Android nicht möglich | PublitShortcuts registriert Apple-spezifische AppShortcuts mit Phrasen. Android kann diese Siri-Registrierung nicht übernehmen. Funktionale Alternativen siehe 553–558. | — |

## 20. Share-Extension und Deep Links

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 563 | Kartenlink teilen | `ShareViewController.swift` | `SharedPlace.kt` | teilweise | MapLink.parse und SharedPlace.resolve verarbeiten öffentliche Karten- und Kurzlinks. Swift zeigt einen Fehler mit Schließen, Compose einen kurz sichtbaren Toast. Fehleransage prüfen. | 6 · 0,5 T |
| 564 | Deep Links | `DeepLink.swift` | `MainActivity.kt` | teilweise | Route, Stop, Alternativen und Plan werden weitergereicht. shared unterscheidet trip nicht von tickets und behandelt ticket nicht wie DeepLink.ticket. Ziele für Ticketlinks fehlen. | 6 · 0,75 T |
| 565 | Geteilte Route | `SharedRouteView.swift` | `PublitApp.kt`, `ShareLinks.kt`, `RouteBuilder.kt`, `PlanViewModel.kt` | teilweise | SharedRouteScreen übernimmt mit RouteBuilder.assemble Linkteile, Schritte und Preise. „Search this route“ startet wie searchAgain frühestens jetzt, bei späterer Abfahrt zum geteilten Zeitpunkt. StabilityTest und PlanResetTest prüfen die beiden Wege. Externe Links am Gerät prüfen. | 7 · 0,25 T |
| 566 | Dateien aus anderen Apps | `PublitApp.swift` | `MainActivity.kt` | teilweise | Swift präsentiert sharedTicketFile und den Fahrplanimport. Android verarbeitet beim externen Öffnen in walletPass nur pkpass. PDF, Bild und GTFS-ZIP fehlen als Dateiziele. | 5 · 1 T |

## 21. Apple Watch (`Watch/`, Details in [watch.md](watch.md))

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 570 | Komplikationen | `PublitComplications.swift` | `PublitComplication.kt` | teilweise | NextDepartureProvider hat Stations- und Linienwahl. PublitComplicationService zeigt Countdown zur laufenden Fahrt oder App-Einstieg. Die wählbare Abfahrt fehlt. | 6 · 2 T |
| 574 | Startseite der Uhr | `WatchHomeView.swift` | `WearActivity.kt` | teilweise | WatchHomeView verlinkt Tickets, Fahrt, Plan, Nearby und Saved. WearActivity bietet Live-Chip, Verbindung zum Handy, Nearby und Aktualisieren. Ticket-, Plan-, Archiv- und Update-Einstiege fehlen. | 6 · 1,5 T |
| 575 | Automatisch zur Fahrt | `PublitWatchApp.swift` | `WearActivity.kt` | teilweise | openTripUnderWay und onResume öffnen vor der Ankunft die aktuelle Fahrt. Wear prüft autoOpened. Erneute Öffnung nach Zurück, BLE-Wiederverbindung und Benachrichtigung testen. | 6 · 0,5 T |
| 576 | Wallet auf der Uhr | `WatchTicketsView.swift` | `WearActivity.kt` | fehlt | WatchTicketText und WatchCodeView ordnen und zeigen Tickets. Die Wear-Liste hat keine Ticketquelle oder Codeansicht. | 6 · 3 T |
| 577 | Fahrt auf der Uhr | `WatchTripView.swift` | `LiveTripActivity.kt` | teilweise | Swift stellt je Etappe eine Seite mit Start-, Ende-, Speicher- und Ticketaktionen bereit. Wear zeigt Countdown, VehicleRow, Progress, StageRow und Karte ohne diese Aktionen. | 6 · 2 T |
| 578 | Ganze Fahrzeugfahrt auf der Uhr | `WatchVehicleTripView.swift` | `LiveTripActivity.kt` | fehlt | WatchVehicleTripView zeichnet alle Halte. Wear zeigt nur die übertragenen Etappen. TripFollower aktualisiert Zeiten, bietet aber keine Halteansicht. | 6 · 1,5 T |
| 579 | Etappenkarte auf der Uhr | `WatchTripMapView.swift` | `LiveMapActivity.kt` | teilweise | Beide zeichnen Linien, Fußwege, eigene Position und Haltepunkte. frame wählt aktuelle Etappe oder gesamte Fahrt, ohne frei wählbare Etappe und Haltenamen. | 6 · 1 T |
| 580 | Planen auf der Uhr | `WatchPlanView.swift` | `WearActivity.kt` | fehlt | WatchEndpoint, search und more erlauben eine unabhängige Suche. WearActivity.fetch lädt Abfahrten, keine Von-Nach-Verbindungen. | 6 · 4 T |
| 581 | Nearby auf der Uhr | `WatchNearbyView.swift` | `WearActivity.kt` | teilweise | Beide zeigen Standort-, Lade- und Fehlerzustände und gruppierte Abfahrten. Die Wear-Zeile Departure hat keine Klickaktion auf die Fahrzeugfahrt. | 6 · 1 T |
| 582 | Gespeichertes auf der Uhr | `WatchSavedView.swift` | `WearActivity.kt` | fehlt | WatchSavedView greift auf Fahrten, Stopps und Orte des Snapshots zu. Wear hat nur die laufende Fahrt und selbst geladene Abfahrten. | 6 · 2 T |
| 583 | Fahrt aus einer Uhrenabfahrt | `WatchDepartureTripView.swift` | `WearActivity.kt` | fehlt | ride bestimmt den Einstieg bei wiederholten Halten über die Zeit. In Wear gibt es keinen Übergang aus Departure oder der Komplikation in diese Detailansicht. | 6 · 1 T |
| 584 | Abgleich mit der Uhr | `WatchSyncHub.swift` | `WatchLink.kt` | teilweise | WatchSyncHub sendet WatchSnapshot und verarbeitet Speicher- und Startanfragen. WatchLink.send überträgt die laufende Fahrt per BLE ohne Bibliothek, Codes und Rückkanal für Änderungen. | 6 · 3 T |
| 586 | Gespeicherte Stationen auf der Startseite | `WatchHomeView.swift` | `WearActivity.kt` | fehlt | Swift führt über homeStops für bis zu vier Favoriten zur Tafel. WearActivity.group verwendet nur die aktuellen Umkreisdaten. | 6 · 0,75 T |

## 22. iPad / breites Layout (`Wide/WideLayout`)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 590 | Breite Karte | `WideLayout.swift` | `PublitApp.kt` | fehlt | Swift isWide und MapScene ab 680, Compose Scaffold bleibt einspaltig. | 7 · 3 T |
| 592 | Breite Details | `PublitApp.swift` | `PublitApp.kt` | fehlt | WideSplitScreen mit Platzhalter für Tickets/Saved. Ein NavController pro Tab ohne Nebenspalte. | 7 · 2 T |
| 593 | Panelränder | `WideLayout.swift` | `PublitApp.kt` | fehlt | Swift panelSafeArea am Panel, Android nur Scaffold-Inset ohne separates Panel. | 7 · 0,5 T |

## 23. Datenquellen, Abdeckung, Offline

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 597 | Router wählen | `TransitousClient.swift` | `TransitousClient.kt`, `PublitApplication.kt` | teilweise | iOS liest PublitRouterURL mit HTTPS-Prüfung. Android nutzt außerhalb DEMO_API den Standard api.transitous.org ohne entsprechenden Build-Schalter. | 3 · 1 T |
| 598 | Zusatzquellen | `LiveSources.swift`, `LiveSourceAdapters.swift` | `LiveSources.kt`, `LiveSourceAdapters.kt` | teilweise | applyInStages und applyStopTimesInStages splitten die Tafel nach 300 ms. Adapter u. a. für SL, TfL und Carris sind vorhanden. Randfälle aller Betreiber mit Aufzeichnungen abgleichen. | 4 · 2 T |
| 599 | Fehlende Gleise ergänzen | `LiveSources.swift`, `LiveSourceAdapters.swift` | `LiveSources.kt`, `LiveSourceAdapters.kt` | teilweise | LiveRide.needsTrack aktiviert fillsTracks bei EFA trotz Live-Zeit. Beide fügen track und plannedTrack hinzu. Unterschiedliche Schreibweisen leerer Gleise und Datenfusion an Beispielen prüfen. | 4 · 0,5 T |
| 600 | Abdeckung | `Coverage.swift` | `Coverage.kt` | teilweise | Beide laden atlas.txt nach 20 h und prüfen isContradicted ab acht lokalen Linien. Aktualisierung über alle Karten und Wear OS offen. | 6 · 0,5 T |
| 601 | Veraltete Offline-Antworten | `TransitousClient.swift` | `TransitousClient.kt`, `NearbyViewModel.kt` | teilweise | Wie offlineCopy begrenzt canServeOffline auf 24 h bzw. 7 Tage, NearbyQuery prüft Filter und <150 m frisch bzw. <400 m offline. RequestDeadlineTest prüft Grenzen, 429 und 500. Wechsel online/offline auf Gerät prüfen. | 7 · 0,25 T |
| 602 | Rechnen mit Länderpaketen | `OfflineAnswers.swift`, `TransitousClient.swift` | `OfflineAnswers.kt`, `OfflineLibrary.kt` | teilweise | Beide schließen via und Rollstuhl aus und verkürzen OfflinePatience nach langsamer Antwort von 10 auf 3 s. Android kann bei 5xx zuerst alte Speicherdaten liefern, siehe 601. Weitere Offline-Fälle im Vergleich offen. | 3 · 1 T |
| 603 | Stationsausgänge | `StationExits.swift` | `StationExits.kt` | teilweise | Beide versuchen fromTile vor Overpass und speichern Ergebnisse. Android load prüft keinen der iOS-Einstellung enabled entsprechenden Schalter. | 7 · 0,5 T |
| 604 | Auslastungsquellen | `Crowding.swift` | `Crowding.kt` | teilweise | NS und Schweiz laden Tagesdateien, Entur nutzt isLiveWindow. Android trimmt den NS-Namen vor dem Vergleich, iOS nur Großschreibung. Zuordnung je Abschnitt mit Beispielen prüfen. | 4 · 0,5 T |
| 605 | Fahrpreis und Vertrieb | `Fares.swift`, `TicketLinks.swift` | `Fares.kt`, `TicketLinks.kt` | teilweise | Beide verwerfen uneinheitliche Währungen. Android summiert mit Double statt Decimal und bietet weniger Fallbacks bei TicketLinks, siehe 415 und 426. | 3 · 1 T |
| 606 | Linienfarben | `ModeStyle.swift`, `LineColors.swift` | `ModeStyle.kt`, `LineColors.kt` | teilweise | resolve nutzt 4,5 für Text, railTier trennt u. a. Intercity 1D3F8F und regional 17707F. Zuordnung lokaler Netze und Badge-Ränder im Bild prüfen. | 7 · 0,5 T |
| 607 | Gleis oder Steig | `ModeStyle.swift` | `ModeStyle.kt` | teilweise | PlatformWord.isRail prüft RAIL, SUBURBAN, SUBWAY, METRO und LONG_DISTANCE. swap arbeitet vor dem Einsetzen der Namen. Umstellung aller Ansagen und Uhren-Texte noch offen. | 7 · 0,5 T |
| 608 | Kontrast der Linien | `LineColors.swift` | `LineColors.kt` | teilweise | strokeHex prüft 2,3 auf 1C1C1E bzw. 1,8 auf Weiß und mischt in 20 Schritten. Android RGB.parse akzeptiert per toLongOrNull auch negative sechsstellige Eingaben, Swift UInt32 nicht. | 7 · 0,25 T |

## 24. Datenschutz, Diagnose, Datenexport

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 612 | Gerätediagnose | `HangLog.swift`, `CrashReports.swift` | `CrashLog.kt` | teilweise | iOS tick und checkPreviousSession erfassen Hänger und Abbrüche. Android speichert über den UncaughtExceptionHandler den letzten Absturz, keine vergleichbaren Ablaufzähler. | 7 · 1 T |
| 613 | GitHub-Downloads | `OfflineAreaStore.swift` | `OfflineAreaStore.kt` | teilweise | Beide laden den Katalog separat und die Gebietsdatei per fetch. Keine Suchkoordinaten im Katalogaufruf. Prüfung bei Wechsel auf Mobilfunk siehe 518. | 7 · 0,25 T |
| 614 | Datenschutz der Ausgänge | `StationExits.swift`, `SettingsView.swift` | `StationExits.kt`, `SettingsScreen.kt` | teilweise | tileKey sendet das Viertelgrad-Raster, danach ggf. Stationsposition. iOS hat stationExitNumbers, Android bietet unter Data nur extraLiveSources als Live-Schalter. | 7 · 0,5 T |
| 615 | Kurzlinks | `ShareSheet.swift` | `ShareLinks.kt` | teilweise | ShortLinks.route sendet link, lang, tz und ggf. arrival. Beide erwarten HTTP 201 und gültige Kurz-URL, sonst langen Link nach höchstens etwa drei Sekunden. Rückkehr aus dem Teilen-Menü prüfen. | 7 · 0,25 T |
| 616 | Korrektur des Zugteils | `ExitAdvice.swift`, `Wishes.swift` | `ExitAdvice.kt`, `TrainPart.kt` | teilweise | correct rundet die Stationskoordinaten auf drei Nachkommastellen. Android schickt den Bericht aus dem UI-Scope, iOS in Task.detached. Schließen während des Sendens prüfen. | 7 · 0,25 T |
| 617 | Datenschutz bei Wünschen | `Wishes.swift`, `WishesView.swift` | `data/Community.kt`, `ui/Community.kt` | teilweise | suggest sendet Wunsch, Sprache, voter und optionalen E-Mail-Inhalt. Beide senden bei leerem Feld einen Leerstring. Android ohne Apple-Deklaration, Aufbewahrung serverseitig hier nicht prüfbar. | 7 · 0,25 T |
| 618 | Kalenderdaten | `CalendarSuggestions.swift` | `CalendarSuggestions.kt` | teilweise | Beide binden das Lesen an Opt-in und Berechtigung. EventKit liefert zusätzlich strukturierte Koordinaten, CalendarContract.Instances nur EVENT_LOCATION als Text. Geokodierung nach Auswahl prüfen. | 3 · 0,5 T |
| 619 | iCloud-Schlüsselwertspeicher | `ICloudSync.swift` | `AccountStore.kt` | auf Android nicht möglich | ICloudSync verlangt die signierte Apple-Berechtigung. Android AccountStore.syncNow nutzt stattdessen das freiwillige Publit-Konto, ohne Zugriff auf diesen Apple-Speicher. | — |
| 620 | JSON-Export | `DataExport.swift` | `DataExport.kt` | teilweise | iOS json nutzt benannte Schlüssel und Dateien. Android share nimmt JSON aus allen passenden Einstellungen und Dateien unter filesDir. Datenumfang, insbesondere Fahrtenbuch und Ticketmetadaten, pro Feld vergleichen. | 7 · 1 T |
| 621 | Apple Privacy Manifest | `PrivacyInfo.xcprivacy` | `AndroidManifest.xml` | auf Android nicht möglich | Die Apple-Deklaration der App und Widgets ist kein Android-Paketformat. Android deklariert Berechtigungen im Manifest und verwendet eigene Backup-Regeln. | — |

## 25. Gemeinsame UI-Bausteine (`Views/Components`)

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 625 | Gemeinsame Komponenten | `Design.swift` | `SharedComponents.kt` | teilweise | InkButton, SoftButton und MapHero wiederverwendbar. Kein gemeinsamer Ersatz für alle Notice- und Kartenzeilen. | 7 · 2 T |
| 627 | Interaktion und Animation | `Motion.swift` | `SharedComponents.kt` | teilweise | ConfirmIcon und pressFeel vorhanden, kein gemeinsamer expandSource-Übergang, BottomSheet statt TripPanel.rubberBand. | 7 · 2 T |
| 629 | Listen und Zustände | `LineBadge.swift` | `Components.kt` | teilweise | LineBadge und DepartureRow vorhanden, zusammengesetzte Labels und Großschrift pro Verbraucher prüfen. | 7 · 1 T |

## 26. Nur für Entwicklung/Tests

| Z. | Funktion | iOS | Android | Status | Codebeleg und Prüfgrenze | Stufe · Aufwand |
|---:|---|---|---|---|---|---|
| 633 | Entwicklermodus | `DesignSamples.swift` | `PublitApplication.kt` | teilweise | PUBLIT_UI_SAMPLE gegenüber DEMO_API und audit.py mit München-Fixtures. Keine vollständige Sammlung aller iOS-Szenen. | 7 · 1 T |

## Anhang zum View-Inventar

Die Gruppen im Anhang von FUNKTIONEN.md verweisen auf die zugehörigen Prüfzeilen oben. Wiederverwendete Views zählen nicht erneut als Funktion. Die jeweils erste View identifiziert die Gruppe.

| Anhang Z. | View-Gruppe | Funktionszeile |
|---:|---|---:|
| A641 | `PublitNoticeCard` | 135 |
| A642 | `Spotlight` | 73 |
| A643 | `StopMap` | 154 |
| A644 | `StationPlanView` | 155 |
| A645 | `StopPhotosSection` | 157 |
| A646 | `CatchEarlierRow` | 318 |
| A647 | `LegChangeView` | 319 |
| A648 | `ShiftRouteSection` | 320 |
| A649 | `ChangePointView` | 322 |
| A650 | `CompareRoutesMapView` | 211 |
| A651 | `PlanQuickFilterChips` | 224 |
| A652 | `PlanStartSections` | 220 |
| A653 | `PlanModeTiles` | 221 |
| A654 | `DayOverviewView` | 223 |
| A655 | `PlanOptionsRow` | 227 |
| A656 | `OptionTile` | 258 |
| A657 | `SectionPlanView` | 323 |
| A658 | `SectionStopRow` | 332 |
| A659 | `SectionRow` | 328 |
| A660 | `ChangeGuideCard` | 367 |
| A661 | `DirectionLabel` | 121 |
| A662 | `ValidityBadge` | 386 |
| A663 | `PDFPageChoice` | 396 |
| A664 | `PassArchiveButton` | 389 |
| A665 | `TicketAttachmentView` | 439 |
| A666 | `TicketSection` | 439 |
| A667 | `UnknownTicketShopRow` | 308 |
| A668 | `NextChangeCard` | 355 |
| A669 | `RideGlanceCard` | 355 |
| A670 | `TilePager` | 355 |
| A671 | `TripLineDiagram` | 355 |
| A672 | `LiveFreshnessLine` | 356 |
| A673 | `TripActionBar` | 310 |
| A674 | `TripTicketSections` | 307 |
| A675 | `TicketShopSection` | 418 |
| A676 | `NearbyMap` | 117 |
| A677 | `VehicleIconStrip` | 192 |
| A678 | `OSMAttribution` | 193 |
| A679 | `TripPanel` | 355 |
| A680 | `CoverageMapNote` | 136 |
| A681 | `NoticeBackground` | 135 |
| A682 | `ConnectionSymbols` | 208 |
| A683 | `RouteSummary` | 291 |
| A684 | `LineRefRow` | 164 |
| A685 | `PlatformChangeLabel` | 364 |
| A686 | `PlaceLabel` | 251 |
| A687 | `ChooseOnMapView` | 254 |
| A688 | `CenterPin` | 254 |
| A689 | `TurnCard` | 369 |
| A690 | `AboardView` | 132 |
| A691 | `OnBoardPlanView` | 174 |
| A692 | `RideCheckRow` | 373 |
| A693 | `RunSwitchRow` | 374 |
| A694 | `VehicleTrackingView` | 171 |
| A695 | `NearbyStopSearch` | 138 |
| A696 | `PlaceHitRow` | 253 |
| A697 | `HeadingDot` | 369 |
| A698 | `ExitMark` | 361 |
| A699 | `ExitAdviceRow` | 362 |
| A700 | `MapHeroSpace` | 117 |
| A701 | `JourneyRail` | 202 |
| A702 | `ViaPassageRow` | 203 |
| A703 | `CalendarPlanSection` | 244 |
| A704 | `ServiceAlertRow` | 133 |
| A705 | `SettingsButton` | 137 |
| A706 | `SupportView` | 497 |
| A707 | `RouteStrip` | 208 |
| A708 | `AreaRadiusButton` | 228 |
| A709 | `WatchWhatsNewRow` | 574 |
| A710 | `CommunityCard` | 78 |
| A711 | `StoryHeader` | 80 |
| A712 | `YearReviewView` | 450 |
| A713 | `TravelHeatGrid` | 449 |
| A714 | `ReleaseStoryView` | 83 |
| A715 | `RouteTagLine` | 283 |
| A716 | `StopTimeRow` | 165 |
| A717 | `WalkThereRow` | 149 |
| A718 | `WideMapCanvas` | 590 |
| A719 | `RouteChangeMarks` | 295 |
| A720 | `WatchLiveTile` | 575 |
| A721 | `WatchDepartureRow` | 581 |
| A722 | `WatchRouteRow` | 580 |
| A723 | `WatchMessage` | 581 |
| A724 | `WatchSavedTripRow` | 582 |
| A725 | `WatchTicketRow` | 576 |
| A726 | `WatchTripOverview` | 577 |
| A727 | `WatchVehicleTripView` | 578 |
| A728 | `DeparturesWidgetView` | 542 |
| A729 | `LineChip` | 546 |
| A730 | `FlightBanner` | 238 |
| A731 | `CommuteSheet` | 455 |
| A732 | `SavedLineRow` | 445 |
| A733 | `ShortcutsWidgetView` | 545 |
| A734 | `NextDepartureView` | 570 |
| A735 | `WatchDepartureTripView` | 583 |
| A736 | `TicketRoutePlanView` | 408 |
| A737 | `DesignSampleView` | 633 |
| A738 | `AccountView` | 432 |
| A739 | `OfflineTimetablesView` | 514 |
| A740 | `OfflineCardSection` | 515 |
| A741 | `OwnTimetablesView` | 506 |
