// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.tickets.TicketPass
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigDecimal
import java.time.Instant
import java.time.ZoneId

/** The ticket sync (owner, 2026-12-10): the three-way plan and the mapping, without a server (SherlaneTicketSyncTests on iOS). */
class TicketSyncTest {
    private val a = "0f8fad5b-d9cb-469f-a165-70867728950e"
    private val b = "7c9e6679-7425-40de-944b-e07fc1f90ae7"
    private fun local(id: String, waits: Boolean = false) = TicketSyncPlan.Local(id, waits)
    private fun remote(key: String, client: String? = null, status: Int = ImportedStatus.ACTIVE) = TicketSyncPlan.Remote(key, client, status)

    @Test fun aTicketOnlyHereIsCreatedOnTheAccount() {
        val (plan, _) = TicketSyncPlan.plan(listOf(local(a)), emptyList(), TicketSyncState())
        assertEquals(listOf(a), plan.create)
        assertTrue(plan.adopt.isEmpty() && plan.deleteLocal.isEmpty() && plan.deleteRemote.isEmpty())
    }

    @Test fun aTicketOnlyOnTheAccountIsFetched() {
        val (plan, _) = TicketSyncPlan.plan(emptyList(), listOf(remote("5")), TicketSyncState())
        assertEquals(listOf("5"), plan.adopt)
    }

    @Test fun aTicketNamingThisPassIsLinkedNotCopied() {
        val (plan, state) = TicketSyncPlan.plan(listOf(local(a)), listOf(remote("5", a.uppercase())), TicketSyncState())
        assertEquals(listOf(a), plan.kept)
        assertTrue(plan.create.isEmpty() && plan.adopt.isEmpty())
        assertEquals("5", state.links[a])
    }

    @Test fun aTicketDeletedHereIsCancelledOnTheAccount() {
        val state = TicketSyncState(links = emptyMap(), base = setOf("5"))
        val (plan, _) = TicketSyncPlan.plan(emptyList(), listOf(remote("5")), state)
        assertEquals(listOf("5"), plan.deleteRemote)
        assertTrue(plan.adopt.isEmpty())
    }

    @Test fun aTicketCancelledOnTheAccountIsDeletedHere() {
        val state = TicketSyncState(links = mapOf(a to "5"), base = setOf("5"))
        val (plan, _) = TicketSyncPlan.plan(listOf(local(a)), listOf(remote("5", a, ImportedStatus.CANCELLED)), state)
        assertEquals(listOf(a), plan.deleteLocal)
        val (gone, _) = TicketSyncPlan.plan(listOf(local(a)), emptyList(), state)
        assertEquals(listOf(a), gone.deleteLocal)
    }

    @Test fun aDroppedTicketNeverComesBack() {
        val state = TicketSyncState(dropped = setOf("5", "9"))
        val (plan, next) = TicketSyncPlan.plan(emptyList(), listOf(remote("5", status = ImportedStatus.USED)), state)
        assertTrue(plan.adopt.isEmpty() && plan.deleteRemote.isEmpty())
        // A dropped ticket the account no longer has is forgotten.
        assertEquals(setOf("5"), next.dropped)
    }

    @Test fun aTicketWaitingForItsReadingWaits() {
        val (plan, _) = TicketSyncPlan.plan(listOf(local(a, waits = true), local(b)), emptyList(), TicketSyncState())
        assertEquals(listOf(b), plan.create)
    }

    @Test fun signedOutNothingIsPlannedFromAnEmptyState() {
        // Signed out, the sync does not run; the state is empty again after sign-out, and an empty account changes nothing here.
        val (plan, state) = TicketSyncPlan.plan(emptyList(), emptyList(), TicketSyncState())
        assertEquals(TicketSyncPlan.Plan(), plan)
        assertEquals(TicketSyncState(), state)
    }

    @Test fun theBaseIsEveryLinkedTicket() {
        val rebased = TicketSyncPlan.rebased(TicketSyncState(links = mapOf(a to "5"), base = setOf("9"), trips = mapOf("5" to "3", "9" to "4")))
        assertEquals(setOf("5"), rebased.base)
        assertEquals(mapOf("5" to "3"), rebased.trips)
    }

    @Test fun usedGoesBothWays() {
        assertEquals(TicketSyncPlan.StatusMove.MARK_USED_ON_ACCOUNT, TicketSyncPlan.statusMove(true, ImportedStatus.ACTIVE))
        assertEquals(TicketSyncPlan.StatusMove.MARK_USED_HERE, TicketSyncPlan.statusMove(false, ImportedStatus.USED))
        assertEquals(TicketSyncPlan.StatusMove.NONE, TicketSyncPlan.statusMove(true, ImportedStatus.USED))
        assertEquals(TicketSyncPlan.StatusMove.NONE, TicketSyncPlan.statusMove(false, ImportedStatus.EXPIRED))
    }

    @Test fun theTripMovesFromTheSideThatChanged() {
        assertEquals(TicketSyncPlan.TripMove.None, TicketSyncPlan.tripMove("3", "3", null))
        assertEquals(TicketSyncPlan.TripMove.Push("4", null), TicketSyncPlan.tripMove("4", "3", "3"))
        assertEquals(TicketSyncPlan.TripMove.Push(null, "3"), TicketSyncPlan.tripMove(null, "3", "3"))
        assertEquals(TicketSyncPlan.TripMove.Pull("4"), TicketSyncPlan.tripMove("3", "4", "3"))
        assertEquals(TicketSyncPlan.TripMove.Pull(null), TicketSyncPlan.tripMove("3", null, "3"))
    }

    @Test fun pricesNeedAnAmountAndACurrency() {
        assertEquals(BigDecimal("19.90") to "EUR", TicketMapping.price("€ 19,90"))
        assertEquals(BigDecimal("1234.50") to "CZK", TicketMapping.price("1.234,50 Kč"))
        assertEquals(BigDecimal("12") to "CHF", TicketMapping.price("CHF 12"))
        assertNull(TicketMapping.price("19,90"))
        assertNull(TicketMapping.price("free"))
    }

    @Test fun printedDaysGoAsDaysAndTimesAsWallClocks() {
        val zagreb = ZoneId.of("Europe/Zagreb")
        val day = TicketMapping.validity(Instant.parse("2026-12-11T23:00:00Z"), Instant.parse("2026-12-12T22:59:00Z"), zagreb)
        assertEquals(Triple("2026-12-12T00:00:00", "2026-12-12T00:00:00", false), day)
        val timed = TicketMapping.validity(Instant.parse("2026-12-12T09:05:00Z"), null, zagreb)
        assertEquals(Triple("2026-12-12T10:05:00", null, true), timed)
    }

    @Test fun theCreateRequestCarriesTheCodeWithoutAFile() {
        val p = TicketPass(id = a, title = "Day pass", origin = "Zagreb", destination = "Split", price = "€ 5",
            barcode = TicketPass.Barcode(TicketPass.Barcode.Format.QR, message = "ABC"))
        val r = TicketMapping.createRequest(p, ZoneId.of("Europe/Zagreb"), null, TicketPass.Source.PHOTO)
        assertEquals(a, r.clientId)
        assertEquals("ABC", r.rawPayload)
        assertEquals(0, r.payloadFormat)
        // Without its file the account keeps it as typed in.
        assertEquals(TicketPass.Source.MANUAL.serverValue, r.source)
        assertEquals(5.0, r.price)
        assertEquals("EUR", r.currency)
        val withFile = TicketMapping.createRequest(p, ZoneId.of("Europe/Zagreb"), "blob", TicketPass.Source.PHOTO)
        assertNull(withFile.rawPayload)
        assertEquals(TicketPass.Source.PHOTO.serverValue, withFile.source)
    }

    @Test fun anAccountTicketBecomesATicketHere() {
        val t = AccountTicketDto(id = 5, clientId = a, operatorNameSnapshot = "HŽPP", source = 2, status = ImportedStatus.USED, ticketName = "Zagreb – Split",
            validFrom = "2026-12-12T00:00:00Z", validTo = "2026-12-11T23:00:00Z", timeZoneId = "Europe/Zagreb", validityHasTime = false,
            rawPayload = "XYZ", payloadFormat = 0, payloadSymbology = 1, updatedAt = "2026-12-12T10:00:00Z")
        val p = TicketMapping.passFrom(t, a, Instant.parse("2026-12-12T12:00:00Z"))
        assertEquals("Zagreb – Split", p.title)
        assertEquals(TicketPass.Barcode.Format.AZTEC, p.barcode?.format)
        assertEquals("XYZ", p.barcode?.message)
        assertEquals("Europe/Zagreb", p.timeZone)
        assertEquals(TicketPass.Source.PDF, p.source)
        assertEquals(Instant.parse("2026-12-12T10:00:00Z"), p.usedAt)
        // The last printed day runs to its end.
        assertEquals(Instant.parse("2026-12-12T22:59:59Z"), p.validUntil)
    }

    @Test fun aReadingFillsOnlyWhatItFound() {
        val p = TicketPass(title = "Old", origin = "Here")
        val read = TicketMapping.apply(TextReading(ticketName = "New", destinationName = "There", validFrom = "2026-12-12T10:00:00",
            timeZoneId = "Europe/Zagreb", validityHasTime = true), p)
        assertEquals("New", read.title)
        assertEquals("Here", read.origin)
        assertEquals("There", read.destination)
        assertEquals(Instant.parse("2026-12-12T09:00:00Z"), read.validFrom)
        assertEquals("Europe/Zagreb", read.timeZone)
    }

    @Test fun anUploadNamesTheCodeOfItsPage() {
        val u = TicketUploadAnswer(blobKey = "file", codes = listOf(TicketUploadAnswer.UploadCode("p1", 1), TicketUploadAnswer.UploadCode("p2", 2)),
            reading = "Waiting")
        assertEquals("p2", u.keyForPage(1))
        assertEquals("file", u.keyForPage(5))
        assertEquals("file", u.keyForPage(null))
        assertTrue(u.isWaiting)
        assertFalse(TicketUploadAnswer().isWaiting)
    }

    @Test fun theMultipartBodyCarriesItsFields() {
        val body = TicketImport.multipartBody("B", "a\"b.pdf", "application/pdf", byteArrayOf(1), mapOf("reading" to "async")).decodeToString()
        assertTrue(body.startsWith("--B\r\nContent-Disposition: form-data; name=\"reading\"\r\n\r\nasync\r\n--B\r\n"))
        assertTrue("filename=\"a_b.pdf\"" in body)
    }
}
