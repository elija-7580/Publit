// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.tickets.TicketPass.Category.*
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.time.Instant

/** The undated wallet cases from TicketPassTests.swift and the live trip sample from PublitUITests.swift. */
class TripTicketsTest {
    @get:Rule val folder = TemporaryFolder()
    private val now = Instant.ofEpochSecond(1_800_000_000)

    @Test fun undatedWalletTicketsRemainAvailableDuringLiveTrip() {
        val store = PassStore(folder.root)
        val climate = store.add(TicketPass(title = "KlimaTicket Ö", category = SUBSCRIPTION))
        val other = store.add(TicketPass(title = "Klimaticket Österreich", category = OTHER))
        for (trip in listOf("live-trip", null)) {
            assertEquals(listOf(climate.id, other.id), store.forTrip(trip, now).map { it.id })
        }
        for (pass in listOf(climate, other)) {
            val saved = store.pass(pass.id)!!
            assertEquals(TicketPass.Validity.Unknown, saved.validity(now))
            assertNull(saved.validFrom)
            assertNull(saved.validUntil)
        }
    }

    @Test fun undatedFallbackRespectsArchiveTripOwnershipAndKnownDates() {
        val store = PassStore(folder.root)
        val undated = store.add(TicketPass(title = "Undated", category = PERIOD))
        val own = store.add(TicketPass(title = "Own", category = SINGLE, tripId = "t1"))
        val valid = store.add(TicketPass(title = "Valid", category = PERIOD, validUntil = now.plusSeconds(3600)))
        store.add(TicketPass(title = "Other trip", category = SINGLE, tripId = "t2"))
        store.add(TicketPass(title = "Future", category = PERIOD, validFrom = now.plusSeconds(3600)))
        store.add(TicketPass(title = "Expired", category = PERIOD, validUntil = now.minusSeconds(60)))
        store.add(TicketPass(title = "Archived", category = SUBSCRIPTION, archivedAt = now))
        assertEquals(listOf(own.id, valid.id, undated.id), store.forTrip("t1", now).map { it.id })
        assertEquals(listOf(valid.id, undated.id), store.forTrip(null, now).map { it.id })
        assertEquals(3, store.forTrip("t1", now).map { it.id }.toSet().size)
    }

    @Test fun liveTripOpensSavedUndatedTicketInsteadOfImport() {
        val store = PassStore(folder.root)
        val climate = store.add(TicketPass(id = "demo-undated-climate", title = "DEMO KlimaTicket — no dates", category = SUBSCRIPTION))
        assertEquals(climate, PassStore.choice(store.forTrip("live-trip", now), preferred = null))
        val qr = store.add(TicketPass(barcode = TicketPass.Barcode(TicketPass.Barcode.Format.QR, message = "test")))
        val list = store.forTrip("live-trip", now)
        assertEquals(qr, PassStore.choice(list, preferred = "deleted"))
        assertEquals(climate, PassStore.choice(list, preferred = climate.id))
        assertNull(PassStore.choice(emptyList(), preferred = climate.id))
    }
}
