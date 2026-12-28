// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

/**
 * The interactive "What's new" after a bigger update (ReleaseStory on iOS): an intro, one page per feature with a
 * small demo and "Try it", then what else is new and the fixes. Versions without a story keep the plain note from
 * [ReleaseNotes]. All texts are catalog keys (English source, translated through tools/strings.py); wording that only
 * fits Android ("Health Connect", the long-press shortcuts) lives in tools/strings-android.json.
 *
 * iOS counts its stories by build number. Android's versionCode is the CI run number on test builds and
 * major·1,000,000 + minor·1,000 + patch on releases, so a story here belongs to a version ("1.2" covers 1.2.0, 1.2.1 …)
 * and is shown once per device.
 */
data class ReleaseStory(
    /** "1.2": shown in "What's new in 1.2" and matched against the app's versionName. */
    val version: String,
    /** The chip on the intro ("The big update"). */
    val badge: String,
    val headline: String,
    val thanks: String,
    /** Bugs fixed in this version (the list shows the ones people noticed most). */
    val fixCount: Int,
    val cards: List<Card>,
    val fixes: List<String>,
    /** Smaller new things without their own page, listed above the fixes. */
    val alsoNew: List<String> = emptyList(),
) {
    /** Who asked for a card: shown as its chip. */
    enum class Credit { COMMUNITY, TESTERS, NEW }

    /** Where "Try it" leads. */
    enum class Target { NEARBY, PLAN }

    /** The small demo on a card. Sample names stay as they are; they are not translated. */
    sealed interface Demo {
        /** Long-distance trains move along their lines across borders. */
        data class Europe(val trains: List<String>) : Demo
        /** The live trip's stage card: the platform that counts now and how fresh the times are. */
        data class LiveGlance(val line: String, val platform: String, val stop: String) : Demo
        /** The train's three parts; the hint moves, "Not right?" picks another part. */
        data object Boarding : Demo
        /** Your own cycling speed makes the bike ride shorter. */
        data object CyclingSpeed : Demo
        /** The live trip as tiles (ride, change, next ride) that swipe on by themselves; minutes count down. */
        data object LiveTiles : Demo
        /** Route options as a grid of tiles that light up and can be tapped. */
        data object RouteTiles : Demo
        /** A drawn city map: metro and tram lines, every bus fading in, a mode bar, an area without data. */
        data object CityBuses : Demo
        /**
         * Stops in between appear one after the other, each section with its own ride. [overnight] marks the stop
         * (index) you stay the night at, [arriveBy] the time to be at the last stop.
         */
        data class Sections(val stops: List<String>, val rides: List<String>, val overnight: Int? = null, val arriveBy: String? = null) : Demo
        /** Line badges, each drawing its line in the same colour. */
        data object LineColours : Demo
        /** A saved commute: "Leave in" counts down, then a delay comes in and the time to leave moves with it. */
        data object Commute : Demo
        /** A ride ahead is cancelled and a better way from the next stop appears. */
        data object Reroute : Demo
        /** Your own numbers count up and the months grow as bars. */
        data object Statistics : Demo
        /** The vehicles around you; the one you sit in is picked and "Where to now?" follows. */
        data object OnBoard : Demo
        /** A country downloads, airplane mode goes on and a route still comes in from the phone. */
        data object Offline : Demo
        /** A flight comes in, the time to be at the airport follows and the latest connection lights up. */
        data object Flight : Demo
    }

    data class Card(
        val id: String,
        /** The SF Symbol name of the iOS card; the Android screen shows the matching Material icon. */
        val symbol: String,
        val credit: Credit,
        val title: String,
        val text: String,
        val demo: Demo,
        val target: Target?,
    )

    /** Everything new: the pages and the smaller things listed with the fixes. */
    val newCount: Int get() = cards.size + alsoNew.size

    /** Pages that came from requests (chip "You asked" or "Testers asked"). */
    val requestedCount: Int get() = cards.count { it.credit != Credit.NEW }

    /** Every text key the story shows, for the translation check. */
    val texts: List<String> get() = listOf(badge, headline, thanks) + cards.flatMap { listOf(it.title, it.text) } + fixes + alsoNew

    /** What to show at this start, and which story to store as seen. */
    data class Start(val show: ReleaseStory?, val recordSeen: String?)

    companion object {
        /** The version of the last story shown (or skipped by a fresh install) on this device. */
        const val SEEN_KEY = "whatsNewStory"

        /** The story for [versionName] ("1.2.0", "1.2.3-screenshots" → the "1.2" story), if there is one. */
        fun forVersion(versionName: String, stories: List<ReleaseStory> = all): ReleaseStory? {
            val parts = versionName.substringBefore('-').split('.')
            if (parts.size < 2) return null
            val majorMinor = parts[0] + "." + parts[1]
            return stories.firstOrNull { it.version == majorMinor }
        }

        /**
         * A fresh install (the onboarding was shown) shows nothing and stores this version's story as seen, so a
         * later 1.2.x update does not show it either. After an update (the versionCode rose above the stored one,
         * or none is stored) the story of the new version is shown once; otherwise nothing, and the release notes
         * sheet decides as before.
         */
        fun onStart(
            versionName: String,
            versionCode: Long,
            seenVersionCode: Long?,
            seenStory: String?,
            freshInstall: Boolean,
            stories: List<ReleaseStory> = all,
        ): Start {
            val story = forVersion(versionName, stories)
            if (freshInstall) return Start(null, story?.version ?: seenStory)
            val updated = seenVersionCode == null || versionCode > seenVersionCode
            val show = story?.takeIf { updated && it.version != seenStory }
            return Start(show, seenStory)
        }

        /** Newest first. */
        val all: List<ReleaseStory> = listOf(
            ReleaseStory(
                // The iOS 1.3 story (Publit ReleaseStory.swift): the same five cards, fixes and "Also new" with the same
                // keys, except the iOS-only line (CarPlay, iCloud). The stable release is 1.3 (Elijá, 06.12.2026). Rebuilt
                // on 20.12.2026 with only features 1.2 did not have (Elijá: "really only the new features"), and on
                // 27.12.2026 with offline timetables first and "To my flight" (Elijá: resubmit with the offline mode).
                version = "1.3",
                badge = "The stable update",
                headline = "Ready, even offline.",
                thanks = "Timetables for 36 countries on your phone, commutes that warn you early and a better way when plans change. Most of it came from your feedback. Thank you.",
                fixCount = 33,
                cards = listOf(
                    Card("offline", "wifi.slash", Credit.NEW, "Routes without a network.",
                        "Download a country once: routes, departures and stop search then work in 36 countries, even in airplane mode.",
                        Demo.Offline, Target.PLAN),
                    Card("commute", "calendar", Credit.COMMUNITY, "Your commute, watched.",
                        "Make any route a commute, by when you leave or arrive and on your line: Publit tells you when to go and warns you early about delays.",
                        Demo.Commute, null),
                    Card("flight", "airplane", Credit.COMMUNITY, "On time for your flight.",
                        "Going to the airport? Enter your flight, and Publit tells you when to leave to be there in good time.",
                        Demo.Flight, Target.PLAN),
                    Card("reroute", "arrow.triangle.branch", Credit.COMMUNITY, "A better way, in time.",
                        "If a ride is cancelled or a change won't work, the live trip offers a better way from the stops ahead.",
                        Demo.Reroute, null),
                    Card("statistics", "chart.bar.xaxis", Credit.COMMUNITY, "Your own statistics.",
                        "Trips, kilometres, the time delays cost you and your year in review, only on your phone.",
                        Demo.Statistics, null),
                ),
                fixes = listOf(
                    "Platforms, cancellations and live times stay right, also on the watch.",
                    "Routes no longer load forever now and then.",
                    "Late trains: the live trip stays with you on board.",
                    "Vienna's metro lines show their own colours again.",
                    "Line colours on the map match the badges again.",
                    "A saved trip without rides no longer closes the app.",
                ),
                alsoNew = listOf(
                    "Station plans with platforms, lifts and stairs, floor by floor.",
                    "Changes include the walk to the platform of your next train.",
                    "Caught an earlier train? Pick it during the trip.",
                    "Already on board? Tap the tram next to “Where to now?”.",
                    "Publit now also speaks Chinese, Japanese, Korean, Arabic and Thai.",
                    "A get-off alert on any ride, from the departures.",
                ),
            ),
            ReleaseStory(
                // The iOS 1.2 story (Publit ReleaseStory.swift), with what Android has: "Picked up nearby" and the
                // three Plan tiles do not exist here yet, Health Connect instead of Apple Health, the launcher
                // shortcuts instead of Shortcuts and Siri, and fixes that were Android's own.
                version = "1.2",
                badge = "The big update",
                headline = "Europe, at a glance.",
                thanks = "The rail network on one map, your trip at a glance and dates you can't mix up. Much of it came from your feedback. Thank you.",
                fixCount = 6,
                cards = listOf(
                    Card("europe-map", "globe.europe.africa", Credit.NEW, "All of Europe on one map.",
                        "Zoom out to see the rail network and long-distance trains live across borders. The layers button on the map turns lines or vehicles off.",
                        Demo.Europe(listOf("RJX 162 · Wien → Zürich", "ICE 29 · München → Wien", "FR 9541 · Milano → Paris")),
                        Target.NEARBY),
                    Card("live-glance", "tram.fill", Credit.TESTERS, "Your trip at a glance.",
                        "The live trip shows your platform, and a line tells you how fresh the times are.",
                        Demo.LiveGlance(line = "RJX 162", platform = "4", stop = "Salzburg Hbf"), null),
                    Card("boarding", "train.side.front.car", Credit.NEW, "Board in the right spot.",
                        "At a change, Publit says where to board. Not right? Tap to correct it.",
                        Demo.Boarding, Target.PLAN),
                    Card("cycling-speed", "bicycle", Credit.COMMUNITY, "Your own cycling speed.",
                        "Bike routes plan at your pace, taken from Health Connect if you like.",
                        Demo.CyclingSpeed, null),
                ),
                fixes = listOf(
                    "Live times update every 30 seconds while you ride.",
                    "You can see when live times are out of date.",
                    "Routes that have already left are marked.",
                    "\"Arrive by\" no longer swaps where you board and get off.",
                    "The same connection is listed only once.",
                    "Shared route links from publit.eu open the connection.",
                ),
                alsoNew = listOf(
                    "Long-press Publit for Home, Work and your saved places.",
                    "On a live trip, Publit warns when you seem to be on the wrong vehicle or ride past your stop.",
                    "A guided tour through the app: Settings → Community.",
                    "Routes on another day show their date and the weekday's colour.",
                ),
            ),
        )
    }
}
