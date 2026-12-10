// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.tickets

import io.github.elija7580.publit.core.L10n
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * A booking's calendar file (`.ics`), read on this phone (CalendarTicketImport on iOS). The event's start and end become the ticket's
 * validity exactly as the file gives them; the summary, place and description are read by the ticket text rules. Nothing else is filled in.
 */
object CalendarTicketImport {
    data class Event(
        val summary: String? = null,
        val location: String? = null,
        val description: String? = null,
        val start: Instant? = null,
        val end: Instant? = null,
        /** A date without a time of day (`VALUE=DATE`). */
        val allDay: Boolean = false,
        /** The IANA zone of the times (`TZID`), "UTC" for times ending in `Z`, null for floating times. */
        val zone: String? = null,
    )

    class NoEvent : Exception(L10n.t("This calendar file has no event to read."))

    /** The ticket of the file's first event. */
    fun read(ics: ByteArray, phoneZone: ZoneId = ZoneId.systemDefault()): TicketPass {
        val event = events(ics.decodeToString(), phoneZone).firstOrNull() ?: throw NoEvent()
        val zone = event.zone?.let { runCatching { ZoneId.of(it) }.getOrNull() } ?: phoneZone
        val lines = listOfNotNull(event.summary, event.location) + (event.description?.lines() ?: emptyList())
        val draft = TicketTextParser.parse(lines, zone = zone)
        if (draft.title == null) draft.title = event.summary
        event.start?.let { draft.validFrom = it }
        // An all-day event ends the next day at 00:00 (exclusive): valid until the end of the day before.
        event.end?.let { draft.validUntil = if (event.allDay) it.minusSeconds(1) else it }
        return TicketPass.of(draft, null).copy(source = TicketPass.Source.CALENDAR, timeZone = event.zone?.takeIf { it != "UTC" })
    }

    /** Every `VEVENT`, folded lines joined and text values unescaped. */
    fun events(text: String, phoneZone: ZoneId = ZoneId.systemDefault()): List<Event> {
        val out = mutableListOf<Event>()
        var current: Event? = null
        for (line in unfolded(text)) {
            val (name, params, value) = split(line)
            if (name == "BEGIN" && value.equals("VEVENT", true)) { current = Event(); continue }
            val c = current ?: continue
            current = when (name) {
                "END" -> { if (value.equals("VEVENT", true)) { out += c; null } else c }
                "SUMMARY" -> c.copy(summary = unescape(value).ifEmpty { null })
                "LOCATION" -> c.copy(location = unescape(value).ifEmpty { null })
                "DESCRIPTION" -> c.copy(description = unescape(value).ifEmpty { null })
                "DTSTART" -> date(value, params, phoneZone)?.let { c.copy(start = it.first, allDay = it.second, zone = it.third) } ?: c
                "DTEND" -> date(value, params, phoneZone)?.let { c.copy(end = it.first, zone = c.zone ?: it.third) } ?: c
                else -> c
            }
        }
        return out
    }

    /** Lines with RFC 5545 folding undone. */
    fun unfolded(text: String): List<String> {
        val out = mutableListOf<String>()
        for (raw in text.replace("\r\n", "\n").replace('\r', '\n').split('\n')) {
            if ((raw.startsWith(" ") || raw.startsWith("\t")) && out.isNotEmpty()) out[out.size - 1] = out.last() + raw.substring(1)
            else if (raw.isNotEmpty()) out += raw
        }
        return out
    }

    /** `NAME;PARAM=x:value` → name, parameters, value. A colon inside a quoted parameter is not the separator. */
    fun split(line: String): Triple<String, Map<String, String>, String> {
        var quoted = false
        var colon = -1
        for ((i, c) in line.withIndex()) {
            if (c == '"') quoted = !quoted else if (c == ':' && !quoted) { colon = i; break }
        }
        if (colon < 0) return Triple(line.uppercase(), emptyMap(), "")
        val head = line.substring(0, colon).split(';')
        val params = head.drop(1).mapNotNull { part ->
            val pair = part.split('=', limit = 2)
            if (pair.size == 2) pair[0].uppercase() to pair[1].trim('"') else null
        }.toMap()
        return Triple(head.first().uppercase(), params, line.substring(colon + 1))
    }

    fun unescape(value: String): String {
        val sb = StringBuilder()
        var escaping = false
        for (c in value) {
            when {
                escaping -> { sb.append(if (c == 'n' || c == 'N') '\n' else c); escaping = false }
                c == '\\' -> escaping = true
                else -> sb.append(c)
            }
        }
        return sb.toString().trim()
    }

    private val dayFormat = DateTimeFormatter.ofPattern("yyyyMMdd")
    private val timeFormat = DateTimeFormatter.ofPattern("yyyyMMdd'T'HHmmss")

    /** UTC (`…Z`), with `TZID` (that zone), floating (this phone's clock), or a day (`VALUE=DATE`). An unknown TZID is no zone. */
    fun date(value: String, params: Map<String, String>, phoneZone: ZoneId): Triple<Instant, Boolean, String?>? {
        val v = value.trim()
        val zone = params["TZID"]?.let { runCatching { ZoneId.of(it) }.getOrNull() }
        return runCatching {
            when {
                params["VALUE"].equals("DATE", true) || (v.length == 8 && 'T' !in v) ->
                    Triple(LocalDate.parse(v.take(8), dayFormat).atStartOfDay(zone ?: phoneZone).toInstant(), true, zone?.id)
                v.endsWith("Z") -> Triple(LocalDateTime.parse(v.dropLast(1), timeFormat).toInstant(ZoneOffset.UTC), false, "UTC")
                else -> Triple(LocalDateTime.parse(v.take(15), timeFormat).atZone(zone ?: phoneZone).toInstant(), false, zone?.id)
            }
        }.getOrNull()
    }
}
