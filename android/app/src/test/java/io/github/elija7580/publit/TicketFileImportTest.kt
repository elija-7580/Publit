// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.sherlane.accountFile
import io.github.elija7580.publit.tickets.CalendarTicketImport
import io.github.elija7580.publit.tickets.EmailTicketImport
import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.tickets.WalletPassImport
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneId
import java.util.Base64
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** Ticket files read on the phone (.ics, .eml, .pkpass) and the local ticket store (owner, 2026-12-10; TicketFileParserTests on iOS). */
class TicketFileImportTest {
    private val phone = ZoneId.of("Europe/Berlin")

    // Calendar files

    @Test fun aCalendarEventGivesItsTimesInItsZone() {
        val ics = """
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            SUMMARY:Train Zagreb Glavni kolodvor - Split
            LOCATION:Zagreb Glavni kolodvor
            DESCRIPTION:Booking ABC123\nSeat 42
            DTSTART;TZID=Europe/Zagreb:20261212T074500
            DTEND;TZID=Europe/Zagreb:20261212T140000
            END:VEVENT
            END:VCALENDAR
        """.trimIndent().replace("\n", "\r\n")
        val p = CalendarTicketImport.read(ics.toByteArray(), phone)
        assertEquals(Instant.parse("2026-12-12T06:45:00Z"), p.validFrom)
        assertEquals(Instant.parse("2026-12-12T13:00:00Z"), p.validUntil)
        assertEquals("Europe/Zagreb", p.timeZone)
        assertEquals(TicketPass.Source.CALENDAR, p.source)
        assertTrue(p.title.isNotEmpty())
    }

    @Test fun foldedLinesAndUtcTimes() {
        val events = CalendarTicketImport.events("BEGIN:VEVENT\r\nSUMMARY:Long\r\n  name\r\nDTSTART:20261212T080000Z\r\nEND:VEVENT\r\n", phone)
        assertEquals(1, events.size)
        assertEquals("Long name", events[0].summary)
        assertEquals(Instant.parse("2026-12-12T08:00:00Z"), events[0].start)
        assertEquals("UTC", events[0].zone)
    }

    @Test fun anAllDayEventEndsTheDayBefore() {
        val ics = "BEGIN:VEVENT\nSUMMARY:Day pass\nDTSTART;VALUE=DATE:20261212\nDTEND;VALUE=DATE:20261213\nEND:VEVENT"
        val p = CalendarTicketImport.read(ics.toByteArray(), phone)
        assertEquals(Instant.parse("2026-12-11T23:00:00Z"), p.validFrom)
        assertEquals(Instant.parse("2026-12-12T22:59:59Z"), p.validUntil)
        assertNull(p.timeZone)
    }

    @Test(expected = CalendarTicketImport.NoEvent::class)
    fun aFileWithoutAnEventIsRefused() {
        CalendarTicketImport.read("BEGIN:VCALENDAR\nEND:VCALENDAR".toByteArray(), phone)
    }

    // Emails

    private val pdf = "%PDF-1.4 ticket".toByteArray()

    private fun email(withAttachment: Boolean): ByteArray {
        val attachment = if (withAttachment) """
            --XX
            Content-Type: application/pdf; name="ticket.pdf"
            Content-Disposition: attachment; filename*=UTF-8''karta%20Split.pdf
            Content-Transfer-Encoding: base64

            ${Base64.getEncoder().encodeToString(pdf)}
        """.trimIndent() + "\n" else ""
        return ("""
            From: Shop <shop@example.com>
            Subject: =?UTF-8?B?VmHFoWEga2FydGE=?=
            MIME-Version: 1.0
            Content-Type: multipart/mixed; boundary="XX"

            --XX
            Content-Type: text/plain; charset=utf-8
            Content-Transfer-Encoding: quoted-printable

            Zagreb =E2=80=93 Split
            Price: 19,90 EUR
        """.trimIndent() + "\n" + attachment + "--XX--\n").toByteArray()
    }

    @Test fun anEmailWithATicketAttachedIsReadAsThatFile() {
        val m = EmailTicketImport.parse(email(true))
        assertEquals("Vaša karta", m.subject)
        assertTrue("Zagreb – Split" in m.text)
        val a = m.ticketAttachment
        assertNotNull(a)
        assertEquals(EmailTicketImport.Kind.PDF, a!!.kind)
        assertEquals("karta Split.pdf", a.fileName)
        assertArrayEquals(pdf, a.data)
    }

    @Test fun anEmailWithoutAnAttachmentIsReadFromItsText() {
        val m = EmailTicketImport.parse(email(false))
        assertNull(m.ticketAttachment)
        val p = EmailTicketImport.passFromText(m)
        assertEquals(TicketPass.Source.EMAIL, p.source)
        assertTrue(EmailTicketImport.looksLikeEmail(email(false)))
        assertFalse(EmailTicketImport.looksLikeEmail(pdf))
    }

    @Test fun htmlIsReducedToText() {
        assertEquals("Ticket\nA & B €", EmailTicketImport.htmlText("<style>x{}</style><p>Ticket</p><b>A &amp; B</b> &#8364;"))
    }

    // Wallet passes

    @Test fun aWalletPassGivesItsCode() {
        val zip = ByteArrayOutputStream()
        ZipOutputStream(zip).use { z ->
            z.putNextEntry(ZipEntry("pass.json"))
            z.write("""{"organizationName":"Ferry","description":"Split - Hvar","barcode":{"format":"PKBarcodeFormatQR","message":"QR-1"}}""".toByteArray())
            z.closeEntry()
        }
        val bytes = zip.toByteArray()
        assertTrue(WalletPassImport.isZip(bytes))
        val r = WalletPassImport.read(bytes)
        assertEquals("QR-1", r.pass.barcode?.message)
    }

    // The ticket store

    @Test fun theStoreKeepsTheOriginalUsedAndTheReading() {
        val dir = Files.createTempDirectory("passes").toFile()
        try {
            val store = PassStore(dir)
            val saved = store.add(TicketPass(title = "T", source = TicketPass.Source.CALENDAR, readingKey = "k"))
            store.setOriginal(saved.id, "BEGIN:VCALENDAR".toByteArray(), "ics")
            val withOriginal = store.pass(saved.id)!!
            assertTrue(store.originalFile(withOriginal)!!.isFile)
            // The account gets the original as imported.
            val file = store.accountFile(withOriginal)!!
            assertEquals("ticket.ics", file.name)
            assertEquals("text/calendar", file.mime)

            assertTrue(withOriginal.waitsForReading)
            store.forgetReading(saved.id)
            assertNull(store.pass(saved.id)!!.readingKey)

            val at = Instant.parse("2026-12-12T10:00:00Z")
            store.markUsed(saved.id, at)
            store.markUsed(saved.id, at.plusSeconds(60))
            assertEquals(at, store.pass(saved.id)!!.usedAt)

            // Read again from disk: everything is kept.
            assertEquals(at, PassStore(dir).pass(saved.id)!!.usedAt)

            store.remove(saved.id)
            assertNull(store.pass(saved.id))
            assertFalse(java.io.File(store.documentDirectory, "${saved.id}-original.ics").exists())
        } finally {
            dir.deleteRecursively()
        }
    }
}
