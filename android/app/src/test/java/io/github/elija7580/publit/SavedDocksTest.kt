// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.DockCards
import io.github.elija7580.publit.data.DockFeatureDto
import io.github.elija7580.publit.data.DockHistoryDto
import io.github.elija7580.publit.data.DockHourDto
import io.github.elija7580.publit.data.DockHourFactDto
import io.github.elija7580.publit.data.DockKeys
import io.github.elija7580.publit.data.DockLiveDto
import io.github.elija7580.publit.data.DockLowStreakDto
import io.github.elija7580.publit.data.DockPropertiesDto
import io.github.elija7580.publit.data.DocksGeoJsonDto
import io.github.elija7580.publit.data.SavedDock
import io.github.elija7580.publit.data.apiJson
import kotlinx.serialization.builtins.ListSerializer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.util.Locale

/** Saved docks on Nearby (10.12.2026): the answers, the bars, the one fact line and a dock that is gone. */
class SavedDocksTest {
    @Before fun words() {
        L10n.install(mapOf(
            "%lld bikes" to mapOf("one" to "%d bike", "other" to "%d bikes"),
            "%lld scooters" to mapOf("one" to "%d scooter", "other" to "%d scooters"),
        ), Locale.ENGLISH) { if (it == 1L) "one" else "other" }
    }

    @After fun reset() = L10n.install(emptyMap(), Locale.ROOT) { "other" }

    private val liveJson = """[
        {"key":"dock:gt-nextbike-zg:123","id":12,"name":"Trg Bana Jelačića","formFactor":"bicycle","availableVehicles":12,
         "capacity":20,"lastUpdatedUtc":"2026-12-10T07:41:00Z","status":"Ok","lat":45.813,"lon":15.977},
        {"key":"dock:gt-nextbike-zg:999","id":null,"name":null,"formFactor":null,"availableVehicles":null,"capacity":null,
         "lastUpdatedUtc":null,"status":"Gone","lat":null,"lon":null}]"""

    private val historyJson = """{ "stationId": 12, "name": "Trg Bana Jelačića", "formFactor": "bicycle", "timeZone": "Europe/Zagreb",
        "lookbackDays": 28, "daysRecorded": 19, "status": "Ok",
        "hours": [ { "dayKind": "Weekday", "localHour": 8, "usualLow": 4, "usualHigh": 9, "emptyDays": 2, "days": 19 } ],
        "emptyRuns": [ { "startLocalDate": "2026-11-15", "startLocalHour": 2, "hours": 2 } ],
        "hourFacts": [ { "dayKind": "Weekday", "localHour": 8, "lowDays": 6, "fullDays": 0, "days": 19 } ],
        "lowStreaks": [ { "localHour": 8, "days": 6, "lastLocalDate": "2026-11-21" } ] }"""

    private fun history(status: String = "Ok", zone: String? = "Europe/Zagreb", hours: List<DockHourDto> = emptyList(),
                        facts: List<DockHourFactDto> = emptyList(), streaks: List<DockLowStreakDto> = emptyList(), formFactor: String = "bicycle") =
        DockHistoryDto(stationId = 12, name = "Dock", formFactor = formFactor, timeZone = zone, lookbackDays = 28, daysRecorded = 19,
            status = status, hours = hours, hourFacts = facts, lowStreaks = streaks)

    // Wednesday 10.12.2026, 13:30 UTC = 14:30 in Zagreb.
    private val wednesday = Instant.parse("2026-12-10T13:30:00Z")
    // Saturday 12.12.2026, 23:30 UTC = 00:30 on Sunday in Zagreb (near local midnight).
    private val saturdayNight = Instant.parse("2026-12-12T23:30:00Z")

    @Test fun decodesTheLiveAnswerOkAndGone() {
        val answers = apiJson.decodeFromString(ListSerializer(DockLiveDto.serializer()), liveJson)
        assertEquals(2, answers.size)
        val ok = DockCards.liveFor(answers, "dock:gt-nextbike-zg:123")!!
        assertEquals(12, ok.id)
        assertEquals(12, ok.availableVehicles)
        assertEquals(20, ok.capacity)
        assertEquals("Ok", ok.status)
        assertFalse(DockCards.isGone(ok))
        assertTrue(DockCards.isGone(DockCards.liveFor(answers, "dock:gt-nextbike-zg:999")))
    }

    @Test fun aKeyTheAnswerDoesNotNameIsGone() {
        assertTrue(DockCards.isGone(DockCards.liveFor(emptyList(), "dock:gt-x:1")))
    }

    @Test fun decodesTheHistoryAnswer() {
        val h = apiJson.decodeFromString(DockHistoryDto.serializer(), historyJson)
        assertEquals("Ok", h.status)
        assertEquals("Europe/Zagreb", h.timeZone)
        assertEquals(28, h.lookbackDays)
        assertEquals(DockHourDto("Weekday", 8, 4, 9, 2, 19), h.hours.single())
        assertEquals("2026-11-15", h.emptyRuns.single().startLocalDate)
        assertEquals(6, h.hourFacts.single().lowDays)
        assertEquals(DockLowStreakDto(8, 6, "2026-11-21"), h.lowStreaks.single())
    }

    @Test fun liveLineCountsInTheFormFactorsWord() {
        val live = DockLiveDto(key = "k", formFactor = "bicycle", availableVehicles = 12, status = "Ok")
        assertEquals("12 bikes", DockCards.liveLine(live, null))
        assertEquals("1 scooter", DockCards.liveLine(live.copy(formFactor = "scooter_standing", availableVehicles = 1), null))
        assertEquals("No count yet", DockCards.liveLine(live.copy(availableVehicles = null), null))
    }

    @Test fun updatedIsAnEventTimeInTheViewersZone() {
        val live = DockLiveDto(key = "k", lastUpdatedUtc = "2026-12-10T07:41:00Z", status = "Ok")
        assertTrue(DockCards.updatedLine(live, ZoneId.of("Europe/Zagreb"))!!.contains("08:41"))
        assertTrue(DockCards.updatedLine(live, ZoneId.of("Europe/London"))!!.contains("07:41"))
        assertNull(DockCards.updatedLine(live.copy(lastUpdatedUtc = null)))
    }

    @Test fun barsAreTodaysKindOfDayInTheDocksZoneWithNow() {
        val h = history(hours = listOf(
            DockHourDto("Weekday", 8, 4, 8, 0, 19),
            DockHourDto("Weekday", 14, 0, 2, 0, 19),
            DockHourDto("Weekend", 8, 10, 10, 0, 8),
        ))
        val bars = DockCards.bars(h, capacity = 20, now = wednesday)!!
        assertEquals("Weekday", bars.dayKind)
        assertEquals(14, bars.nowHour)
        assertEquals(24, bars.fractions.size)
        assertEquals(0.3f, bars.fractions[8]!!, 0.001f)
        assertEquals(0.05f, bars.fractions[14]!!, 0.001f)
        assertNull(bars.fractions[3])
        assertEquals("Usual on weekdays, last 28 days", DockCards.barsTitle(bars, h))
    }

    @Test fun barsNearMidnightTakeTheDocksDateNotUtcs() {
        val h = history(hours = listOf(DockHourDto("Weekend", 0, 2, 4, 0, 8)))
        val bars = DockCards.bars(h, capacity = null, now = saturdayNight)!!
        assertEquals("Weekend", bars.dayKind)
        assertEquals(0, bars.nowHour)
        // Unknown capacity: the tallest bar is the scale.
        assertEquals(1f, bars.fractions[0]!!, 0.001f)
    }

    @Test fun noBarsWithoutHistoryAndTheNoteSaysWhy() {
        val none = history(hours = listOf(DockHourDto("Weekend", 8, 1, 2, 0, 8)))
        assertNull(DockCards.bars(none, 10, wednesday))
        assertEquals("Not enough history yet", DockCards.note(none, 10, wednesday))
        assertEquals("Not enough history yet", DockCards.note(history(status = "NotEnoughHistory"), 10, wednesday))
        assertEquals("No history is recorded for this dock.", DockCards.note(history(status = "NotRecorded"), 10, wednesday))
        assertEquals("No history: this dock's time zone is unknown.", DockCards.note(history(status = "NoTimeZone", zone = null), 10, wednesday))
        // A zone this phone does not know is never guessed.
        val unknownZone = history(zone = "Mars/Olympus", hours = listOf(DockHourDto("Weekday", 8, 1, 2, 0, 19)))
        assertNull(DockCards.bars(unknownZone, 10, wednesday))
        assertEquals("No history: this dock's time zone is unknown.", DockCards.note(unknownZone, 10, wednesday))
        assertNull(DockCards.note(history(status = "Later"), 10, wednesday))
    }

    @Test fun factIsTheLongestLowStreakFirst() {
        val h = history(
            streaks = listOf(DockLowStreakDto(8, 5, "2026-12-10"), DockLowStreakDto(18, 3, "2026-12-10")),
            facts = listOf(DockHourFactDto("Weekday", 17, 0, 6, 9)),
        )
        assertEquals("Under 2 bikes at 8h on the last 5 days", DockCards.fact(h))
    }

    @Test fun otherwiseTheHourFullOnTheMostDays() {
        val h = history(facts = listOf(
            DockHourFactDto("Weekday", 17, 0, 6, 9),
            DockHourFactDto("Weekday", 18, 0, 6, 9),
            DockHourFactDto("Weekend", 12, 0, 2, 4),
            DockHourFactDto("Weekday", 8, 5, 0, 9),
        ))
        assertEquals("Full at 17h on 6 of 9 weekdays", DockCards.fact(h))
        val weekend = history(facts = listOf(DockHourFactDto("Weekend", 12, 0, 3, 4)))
        assertEquals("Full at 12h on 3 of 4 weekend days", DockCards.fact(weekend))
    }

    @Test fun noFactWithoutHistoryOrWithUnknownCapacity() {
        assertNull(DockCards.fact(history(status = "NotEnoughHistory", streaks = listOf(DockLowStreakDto(8, 5, "2026-12-10")))))
        // Capacity unknown: the server counts no full days, and with no low run there is nothing to say.
        assertNull(DockCards.fact(history(facts = listOf(DockHourFactDto("Weekday", 17, 3, 0, 9)))))
    }

    @Test fun theTappedDocksKeyIsFoundByItsIdAndName() {
        val geo = apiJson.decodeFromString(DocksGeoJsonDto.serializer(), """{"type":"FeatureCollection","features":[
            {"type":"Feature","geometry":{"type":"Point","coordinates":[15.977,45.813]},
             "properties":{"id":12,"stationId":"123","dockKey":"dock:gt-nextbike-zg:123","name":"Trg"}}],"truncated":false}""")
        assertEquals("dock:gt-nextbike-zg:123", DockKeys.match(geo.features, "123", "Trg")?.dockKey)
        assertNull(DockKeys.match(geo.features, "124", "Trg"))
        val twins = listOf(
            DockFeatureDto(DockPropertiesDto(1, "5", "dock:gt-a:5", "Main Square")),
            DockFeatureDto(DockPropertiesDto(2, "5", "dock:gt-b:5", "Station")),
        )
        assertEquals("dock:gt-b:5", DockKeys.match(twins, "5", "station")?.dockKey)
        assertNull(DockKeys.match(twins, "5", "Elsewhere"))
    }

    @Test fun aSavedDockIsFoundAgainOnTheMap() {
        assertEquals("123", DockKeys.stationIdOf("dock:gt-nextbike-zg:123"))
        assertEquals("a:b", DockKeys.stationIdOf("dock:gt-x:a:b"))
        assertNull(DockKeys.stationIdOf("gt-stop-1"))
        val saved = listOf(SavedDock("dock:gt-nextbike-zg:123", "Trg", 45.813, 15.977, "bicycle"))
        assertEquals(saved[0], DockKeys.savedFor(saved, "123", LatLon(45.8131, 15.9771)))
        assertNull(DockKeys.savedFor(saved, "123", LatLon(45.9, 15.977)))
        assertNull(DockKeys.savedFor(saved, "124", LatLon(45.813, 15.977)))
    }
}
