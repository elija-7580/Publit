// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.data.AgencyNoticeListDto
import io.github.elija7580.publit.data.AgencyNoticesDto
import io.github.elija7580.publit.data.GeneralEventsDto
import io.github.elija7580.publit.data.NoticePeriod
import io.github.elija7580.publit.data.NoticeTrip
import io.github.elija7580.publit.data.RideNote
import io.github.elija7580.publit.data.RideWords
import io.github.elija7580.publit.data.TransitGraphMapping
import io.github.elija7580.publit.data.apiJson
import kotlinx.serialization.builtins.ListSerializer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

/**
 * The map's notices as the app reads them (iOS TransitNoticesTests): a station's notices by agency, an agency's whole list,
 * the general events around a point, and the trips and periods of an AI reading. Absence stays absence: a stale source is
 * kept (it says it could not check), a group with nothing to say is left out, an unread date is no date.
 */
class TransitNoticesTest {
    private val stationJson = """
    [{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"ZET d.o.o.","sourceName":"zet.hr",
      "lastSuccessAt":"2026-12-10T07:00:00Z","isStale":false,"timeZone":"Europe/Zagreb","credit":"Notices: zet.hr",
      "readNotices":[{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"ZET d.o.o.","kind":"notice",
        "effect":"extra-service","scope":"listed","modes":[],"header":"Extra trams for the market","quotes":["Line 5 runs extra"],
        "periods":[{"startUtc":"2026-12-12T07:00:00Z","endUtc":"2026-12-12T19:00:00Z","allDay":false}],
        "openFrom":[{"startUtc":"2026-12-20T23:00:00Z","allDay":true}],"timeZone":"Europe/Zagreb",
        "lines":["5"],"stops":[],"trains":[],"ai":true,"readByAi":true,"textHidden":false,"level":"line",
        "noticeUrl":"https://zet.hr/n/9","noticeDate":"2026-12-09","noticeId":"42",
        "trips":[{"lineName":"5","headsign":"Dubrava","mode":"Tram","hereStopName":"Trg","hereDepartureUtc":"2026-12-12T09:05:00Z",
                  "hereTimeGiven":true,"timeZone":"Europe/Zagreb","moreDays":2},
                 {"lineName":"5","headsign":"Prečko","mode":"Tram","hereStopName":"Trg","hereTimeGiven":false,
                  "timeZone":"Europe/Zagreb","moreDays":0}]}],
      "textHidden":false,"hiddenNoticeCount":0,
      "items":[{"header":"Works on Savska","description":"Short","fullText":"Trams 4 and 9 run via Vodnikova.",
                "url":"https://zet.hr/works","publishedAt":"2026-12-08T23:00:00Z","notTiedToOneAgency":false,
                "readEffects":["detour","detour"],"level":"agency","origin":"website","ai":false,"noticeId":null},
               {"header":"Works on Savska","description":"Short","publishedAt":"2026-12-08T23:00:00Z","ai":false},
               {"header":"  ","description":"","ai":false}]},
     {"operatorGlobalId":"gt-ag-hzpp","operatorName":"HŽPP","sourceName":"hzpp.hr","isStale":true,"items":[],"readNotices":[]},
     {"operatorGlobalId":"gt-ag-empty","operatorName":"Quiet","sourceName":"quiet.hr","isStale":false,"items":[],"readNotices":[]}]
    """

    @Test
    fun stationNoticesKeepTheAgencysWordsTheAiReadingsAndStaleSources() {
        val wire = apiJson.decodeFromString(ListSerializer(AgencyNoticesDto.serializer()), stationJson)
        val groups = TransitGraphMapping.stopNotices(wire)
        // The quiet source has nothing to say and is left out; the stale one stays.
        assertEquals(listOf("gt-ag-zet", "gt-ag-hzpp"), groups.map { it.operatorGlobalId })

        val zet = groups[0]
        assertEquals("zet.hr", zet.sourceName)
        assertEquals("Notices: zet.hr", zet.credit)
        // The same notice twice (title alone, then with its text) is one, with the longer text; a notice with no words goes.
        val notice = zet.notices.single()
        assertEquals(RideNote.NOTICE, notice.kind)
        assertFalse(notice.ai)
        assertEquals("Works on Savska", notice.title)
        assertEquals("Trams 4 and 9 run via Vodnikova.", notice.text)
        assertEquals("https://zet.hr/works", notice.url)
        assertEquals("agency", notice.level)
        // 23:00 UTC on the 8th is 00:00 on the 9th in Zagreb: the printed day is the 9th.
        assertEquals("2026-12-09", notice.date)
        assertEquals("Read by AI as: Detour", RideWords.readEffects(notice.effects))

        val reading = zet.readings.single()
        assertTrue(reading.ai)
        assertEquals(RideNote.READING, reading.kind)
        assertEquals("Extra trams for the market", reading.title)
        assertEquals("line", reading.level)
        assertEquals("gt-ag-zet", reading.operatorGlobalId)
        assertEquals("Europe/Zagreb", reading.timeZone)
        assertEquals(2, reading.periods.size)
        assertNotNull(reading.periods[0].end)
        assertNull("a period the notice gives no end for stays open", reading.periods[1].end)
        assertTrue(reading.periods[1].allDay)
        assertEquals(2, reading.trips.size)
        assertTrue(reading.trips[0].timeGiven)
        assertEquals(Instant.parse("2026-12-12T09:05:00Z"), reading.trips[0].departure)
        assertEquals(2, reading.trips[0].moreDays)
        assertFalse(reading.trips[1].timeGiven)
        assertNull("no time is filled in where the notice gives none", reading.trips[1].departure)

        val stale = groups[1]
        assertTrue(stale.isStale)
        assertTrue(stale.notices.isEmpty())
        assertEquals("Couldn't check this agency's notices lately.", RideWords.staleGroup(false))
    }

    @Test
    fun anAddedTripWithoutATimeSaysSo() {
        val given = NoticeTrip("5", "Dubrava", "Trg", Instant.EPOCH, true, "Europe/Zagreb", 2)
        assertEquals("Added trip: 5 → Dubrava, 10:05 at Trg (and on 2 more days)", RideWords.noticeTrip(given, "10:05"))
        val missing = NoticeTrip("5")
        assertEquals("Added trip: 5, time not given", RideWords.noticeTrip(missing, null))
        assertNull(RideWords.tripTime(missing))
        // A time is never shown for a trip whose notice gives none, even if one is passed.
        assertEquals("Added trip: 5, time not given", RideWords.noticeTrip(missing, "10:05"))
    }

    @Test
    fun aPeriodNamesAZoneOtherThanThePhonesAndAnOpenOneSaysFrom() {
        val zagreb = ZoneId.of("Europe/Zagreb")
        val lisbon = ZoneId.of("Europe/Lisbon")
        // 12 Dec 2026 07:00 UTC = 08:00 in Zagreb (CET, GMT+1).
        val open = NoticePeriod(Instant.parse("2026-12-12T07:00:00Z"))
        val away = RideWords.periodText(open, "Europe/Zagreb", lisbon)
        assertTrue(away, away.endsWith("(GMT+1)"))
        assertTrue(away, away.startsWith("In force from "))
        assertFalse(RideWords.periodText(open, "Europe/Zagreb", zagreb).contains("GMT"))
        // No zone: the phone's is used and its offset is named, never a silent guess.
        assertTrue(RideWords.periodText(open, null, zagreb).endsWith("(GMT+1)"))
        // A whole day ends exclusive at the next midnight: one day is that day alone.
        val dayStart = Instant.parse("2026-12-11T23:00:00Z")
        val oneDay = NoticePeriod(dayStart, dayStart.plusSeconds(86_400), allDay = true)
        assertEquals(Fmt.dayLabel(dayStart, "Europe/Zagreb"), RideWords.periodText(oneDay, "Europe/Zagreb", zagreb))
    }

    @Test
    fun agencyListSaysWhetherItsNoticesAreReadAtAll() {
        val none = apiJson.decodeFromString(AgencyNoticeListDto.serializer(),
            """{"operatorGlobalId":"gt-ag-x","operatorName":"X","officialName":"X Ltd","hasSource":false,"truncated":false,"groups":[]}""")
        val list = TransitGraphMapping.agencyNoticeList(none, "gt-ag-x")
        assertFalse(list.hasSource)
        assertTrue(list.groups.isEmpty())
        assertEquals("X Ltd", list.officialName)

        val full = apiJson.decodeFromString(AgencyNoticeListDto.serializer(),
            """{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","hasSource":true,"truncated":true,"groups":$stationJson}""")
        val all = TransitGraphMapping.agencyNoticeList(full, "gt-ag-zet")
        assertTrue(all.hasSource && all.truncated)
        assertEquals(2, all.groups.size)
    }

    @Test
    fun generalEventsAreWarningsNamingTheirKindAndTheAiMark() {
        val dto = apiJson.decodeFromString(GeneralEventsDto.serializer(), """
        {"events":[
          {"warning":{"level":"general","origin":"general","ai":true,"noticeId":7,"noticeUrl":"https://hak.hr/e/7","category":"Road",
                      "sentence":"Road closed on DC56 at Lozovac, until 15 Dec, may cause delays","header":"Roadworks DC56"},
           "latitude":43.8,"longitude":15.9},
          {"warning":{"level":"general","origin":"general","ai":false,"noticeId":8,"noticeUrl":"http://hak.hr/e/8","category":"Weather",
                      "sentence":"Strong wind may cause delays"}},
          {"warning":{"level":"general","origin":"general","ai":false,"noticeId":9,"category":"Other","sentence":"  "}}]}
        """)
        val notes = TransitGraphMapping.generalEventNotes(dto)
        assertEquals(2, notes.size)
        assertEquals(RideNote.WARNING, notes[0].kind)
        assertTrue(notes[0].ai)
        assertEquals("Roadworks DC56", notes[0].title)
        assertEquals("Road closed on DC56 at Lozovac, until 15 Dec, may cause delays", notes[0].text)
        assertEquals("Roads", notes[0].source)
        assertEquals("https://hak.hr/e/7", notes[0].url)
        assertFalse(notes[1].ai)
        assertEquals("Strong wind may cause delays", notes[1].title)
        assertNull("only an https link is kept", notes[1].url)
        assertEquals("Weather", notes[1].source)
    }

    @Test
    fun publishedDaysReadInTheAgencysZoneAndUnreadableOnesAreNull() {
        assertNull(TransitGraphMapping.publishedDay("not a date", "Europe/Zagreb"))
        assertEquals("2026-12-09", TransitGraphMapping.publishedDay("2026-12-09T00:00:00Z", null))
        assertEquals("2026-12-09", TransitGraphMapping.publishedDay("2026-12-08T23:00:00", "Europe/Zagreb"))
    }
}
